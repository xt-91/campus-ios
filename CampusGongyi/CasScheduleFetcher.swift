import Foundation

/// 课表纯后台导入：CAS 公钥加密 -> tickets -> 教务单点 -> 逐周 getKbRq.action。
/// 与 Android 公益版使用同一套学校接口与缓存结构，不显示网页、不模拟点击。
enum CasScheduleFetcher {
    private static let cas = "https://tyrz.abtu.edu.cn/zhxycas"
    private static let jwcs = "https://jwcs.abtu.edu.cn/"
    private static let casService = jwcs + "cas/teagrkbcx!teagrkbView.action?isCasSingleLogin=1&menuurl=teagrkbcx!"
    private static let ua = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"

    private struct Resp {
        var code: Int = 0
        var body: String = ""
        var location: String = ""
        var setCookie: String = ""
        var url: String = ""
    }

    static func fetch(sid: String, pwd: String, completion: @escaping (Result<Semester, Error>) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let sem = try doFetch(sid: sid.trimmingCharacters(in: .whitespacesAndNewlines), pwd: pwd)
                DispatchQueue.main.async { completion(.success(sem)) }
            } catch {
                DispatchQueue.main.async { completion(.failure(error)) }
            }
        }
    }

    private static func fail(_ msg: String) -> Error {
        return NSError(domain: "CampusSchedule", code: -1, userInfo: [NSLocalizedDescriptionKey: msg])
    }

    private static func doFetch(sid: String, pwd: String) throws -> Semester {
        if sid.isEmpty || pwd.isEmpty { throw fail("学号和密码不能为空") }

        // 1. 取 CAS 公钥
        let pubResp = http("GET", cas + "/common/crypto/public/query", nil, "", false, "")
        guard let pubRoot = parseObject(pubResp.body),
              let pub = pubRoot["data"] as? [String: Any],
              let modulus = pub["cryptoModulus"] as? String, !modulus.isEmpty,
              let cipher = CasCrypto.encrypt(password: pwd,
                                            exponent: (pub["cryptoPublicExponent"] as? String) ?? "65537",
                                            modulus: modulus) else {
            throw fail("获取学校认证公钥失败，请检查网络")
        }

        // 2. CAS 登录换 ticket
        let loginBody = "username=" + enc(sid) + "&password=" + enc(cipher) + "&service=" + enc(casService)
        let loginResp = http("POST", cas + "/v1/tickets", loginBody, "", true,
                             cas + "/login?service=" + enc(casService))
        guard let loginJson = parseObject(loginResp.body) else {
            throw fail("认证返回格式异常：" + snippet(loginResp.body))
        }
        if let meta = loginJson["meta"] as? [String: Any], let success = meta["success"] as? Bool, !success {
            throw fail((meta["message"] as? String) ?? "学号或密码错误")
        }
        guard let ticket = loginJson["ticket"] as? String, !ticket.isEmpty else {
            throw fail("学号或密码错误，或学校认证服务暂不可用")
        }

        // 3. 教务单点：先建立 JSESSIONID，再跟随 meta refresh 完成会话
        var casUrl = casService + "&ticket=" + enc(ticket)
        let first = http("GET", casUrl, nil, "", false, cas + "/")
        guard let jsid = extractSessionId(first.setCookie), !jsid.isEmpty else {
            throw fail("教务单点登录未返回会话，请稍后重试")
        }
        let cookie = "JSESSIONID=" + jsid
        for _ in 0..<8 {
            let rr = http("GET", casUrl, nil, cookie, false, cas + "/")
            if rr.code >= 300 && rr.code < 400, !rr.location.isEmpty {
                casUrl = absUrl(rr.location, base: rr.url)
                continue
            }
            break
        }

        // 4. 读当前学期与当前周次
        let mainResp = http("GET", jwcs + "xsgrkbcx!getXsgrbkList.action", nil, cookie, false,
                            jwcs + "login!welcome.action")
        let html = mainResp.body
        var term = "20261"
        if let t = firstMatch(html, "<option\\s+value=['\"](\\d{4,6})['\"]\\s+selected") { term = t }
        else if let t = firstMatch(html, "<option\\s+value=['\"](\\d{4,6})['\"]") { term = t }
        var currentWeek = 16
        if let w = firstMatch(html, "var\\s+val\\s*=\\s*''\\s*\\|\\|\\s*'(\\d+)'"), let n = Int(w) {
            currentWeek = n
        } else if let w = firstMatch(html, "zc\\s*:\\s*'?(\\d+)'?"), let n = Int(w) {
            currentWeek = n
        }
        if currentWeek < 1 { currentWeek = 1 }

        // 5. 逐周并发拉取课程（最多 4 并发），最多 22 周
        let maxWeeks = max(22, currentWeek)
        let group = DispatchGroup()
        let lock = NSLock()
        var grids: [Int: [[String]]] = [:]
        let queue = DispatchQueue.global(qos: .userInitiated)
        var active = 0
        let sem = DispatchSemaphore(value: 4)

        for w in 1...maxWeeks {
            sem.wait()
            group.enter()
            lock.lock(); active += 1; lock.unlock()
            queue.async {
                let u = jwcs + "xsgrkbcx!getKbRq.action?xnxqdm=" + self.enc(term) + "&zc=\(w)"
                let r = self.http("GET", u, nil, cookie, false,
                                  jwcs + "xsgrkbcx!xskbList.action?xnxqdm=\(term)&zc=\(w)")
                let items = self.parseCourseArray(r.body)
                if let items = items, let grid = self.buildGrid(items) {
                    lock.lock(); grids[w] = grid; lock.unlock()
                }
                lock.lock(); active -= 1; lock.unlock()
                sem.signal()
                group.leave()
            }
        }
        group.wait()

        var weeks: [WeekData] = []
        var total = 0
        for w in 1...maxWeeks {
            if let grid = grids[w] {
                weeks.append(WeekData(week: w, grid: grid))
                for r in 1..<grid.count {
                    total += grid[r].dropFirst().reduce(0) { $0 + ScheduleKit.courseCount($1) }
                }
            }
        }
        if weeks.isEmpty || total == 0 {
            throw fail("已登录教务系统，但未读取到课程数据")
        }

        // 周次锚点取本周一 00:00，随真实日期自然推进
        var comps = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        comps.hour = 0; comps.minute = 0; comps.second = 0
        let monday = Calendar.current.date(from: comps) ?? Date()
        let dow = (Calendar.current.component(.weekday, from: monday) + 5) % 7 // 周一=0
        let anchor = Calendar.current.date(byAdding: .day, value: -dow, to: monday) ?? monday
        let anchorMs = Int64(anchor.timeIntervalSince1970 * 1000)

        return Semester(ok: true, mode: "semester", weeks: weeks, days: ScheduleKit.weekCN,
                        term: term, currentWeek: currentWeek, weekAnchorMs: anchorMs,
                        weekAnchorWeek: currentWeek, source: "direct-api")
    }

    // MARK: - 课程 JSON 解析

    private static func collectObjects(_ value: Any, into out: inout [[String: Any]], depth: Int) {
        if depth > 8 { return }
        if let arr = value as? [Any] {
            for item in arr { collectObjects(item, into: &out, depth: depth + 1) }
        } else if let obj = value as? [String: Any] {
            if obj["kcmc"] != nil && obj["xq"] != nil {
                out.append(obj)
                return
            }
            for v in obj.values { collectObjects(v, into: &out, depth: depth + 1) }
        }
    }

    private static func parseCourseArray(_ text: String) -> [[String: Any]]? {
        let s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return nil }
        var out: [[String: Any]] = []
        if let data = s.data(using: .utf8),
           let val = try? JSONSerialization.jsonObject(with: data) {
            collectObjects(val, into: &out, depth: 0)
        }
        if out.isEmpty {
            // 兼容外层包了一层文本的情况
            let a = (s as NSString).range(of: "[").location
            let b = (s as NSString).range(of: "]", options: .backwards).location
            if a != NSNotFound && b != NSNotFound && b > a {
                let sub = (s as NSString).substring(with: NSRange(location: a, length: b - a + 1))
                if let data = sub.data(using: .utf8),
                   let val = try? JSONSerialization.jsonObject(with: data) {
                    collectObjects(val, into: &out, depth: 0)
                }
            }
        }
        return out.isEmpty ? nil : out
    }

    private static func parseObject(_ text: String) -> [String: Any]? {
        let s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let a = s.firstIndex(of: "{"), let b = s.lastIndex(of: "}") else { return nil }
        let sub = String(s[a...b])
        guard let data = sub.data(using: .utf8) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    private static func buildGrid(_ items: [[String: Any]]) -> [[String]]? {
        var cells: [(Int, Int, String)] = []
        for o in items {
            guard let c = mapCourse(o) else { continue }
            cells.append(c)
        }
        if cells.isEmpty { return nil }
        var grid: [[String]] = []
        grid.append(["节次"] + ScheduleKit.weekCN)
        for row in 0..<5 {
            let first = row * 2 + 1
            var line = ["\(first)-\(first + 1)节"]
            for d in 0..<7 {
                var hits: [String] = []
                for c in cells where c.0 == d && c.1 >= first && c.1 <= first + 1 {
                    if !hits.contains(c.2) { hits.append(c.2) }
                }
                line.append(hits.joined(separator: ScheduleKit.nextCourseSep))
            }
            grid.append(line)
        }
        return grid
    }

    private static func pickField(_ o: [String: Any], _ names: [String]) -> String {
        var map: [(String, String)] = []
        for (k, v) in o {
            map.append((k.lowercased().replacingOccurrences(of: "_", with: ""), String(describing: v)))
        }
        for name in names {
            let target = name.lowercased().replacingOccurrences(of: "_", with: "")
            if let hit = map.first(where: { $0.0 == target }) { return hit.1 }
        }
        for name in names {
            let target = name.lowercased().replacingOccurrences(of: "_", with: "")
            if let hit = map.first(where: { $0.0.contains(target) }) { return hit.1 }
        }
        return ""
    }

    private static func mapCourse(_ o: [String: Any]) -> (Int, Int, String)? {
        let dayRaw = pickField(o, ["xq", "xqj", "xqjmc", "skxqj", "xingqi", "xingqiji", "weekday", "day", "dayofweek", "zcxq", "xqm"])
        let day = dayIndex(dayRaw)
        if day < 0 { return nil }
        let time = pickField(o, ["jcdm", "jcdm2", "jc", "jcs", "skjc", "sksj", "kssj", "sj", "time", "section", "jcmc"])
        let start = parseStart(time)
        if start < 1 { return nil }
        let course = pickField(o, ["kcmc", "kc", "kcm", "coursename", "course", "km", "name"])
        let klass = pickField(o, ["jxbmc", "jxb", "jxbh", "bjm", "bjmc", "teachingclass", "classname", "jxbm", "banji", "szbj"])
        let teacher = pickField(o, ["teaxms", "teadms", "jsxm", "jxjsmc", "js", "teacher", "teachername", "skjs", "jsmc", "skjsmc"])
        let room = pickField(o, ["jxcdmc", "jxcddm", "jxcmc", "classroom", "room", "jxdd", "skdd", "address", "place", "jxcdm", "dd", "jxcd", "skjxcd", "jxmc", "location"])
        var weeks = pickField(o, ["xqzc", "weeks", "weekrange", "skzc", "jxzc", "skzcmc"])
        if weeks.range(of: "^\\d{1,2}$", options: .regularExpression) != nil { weeks = "" }
        var text = course.trimmingCharacters(in: .whitespacesAndNewlines)
        var detail: [String] = []
        for v in [teacher, room, weeks] {
            let t = v.trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty { detail.append(t) }
        }
        if !detail.isEmpty {
            if !text.isEmpty { text += "\n" }
            text += detail.joined(separator: " · ")
        }
        let klassT = klass.trimmingCharacters(in: .whitespacesAndNewlines)
        if !klassT.isEmpty {
            if !text.isEmpty { text += "\n" }
            text += klassT
        }
        if text.isEmpty { return nil }
        return (day, start, text)
    }

    private static func dayIndex(_ v: String) -> Int {
        let s = v.replacingOccurrences(of: "\\s+", with: "", options: .regularExpression)
        if s.range(of: "^[1-7]$", options: .regularExpression) != nil { return (Int(s) ?? 1) - 1 }
        if s == "0" { return 6 }
        let map = "一二三四五六日天"
        for (i, ch) in map.enumerated() where s.contains(ch) { return i }
        if let w = firstMatch(s, "(?:周|星期|礼拜)?([1-7])"), let n = Int(w) { return n - 1 }
        for (i, d) in ScheduleKit.weekCN.enumerated() where s.contains(d) { return i }
        return -1
    }

    private static func parseStart(_ v: String) -> Int {
        if let m = firstMatch(v, "(\\d{1,2})\\s*[-—~至到]\\s*(\\d{1,2})"), let n = Int(m) { return n }
        if let m = firstMatch(v, "\\d{1,2}"), let n = Int(m) { return n }
        return 0
    }

    // MARK: - HTTP

    private final class CaptureDelegate: NSObject, URLSessionTaskDelegate {
        var headers: [String: String] = [:]
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        didReceive response: URLResponse,
                        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
            if let h = response as? HTTPURLResponse {
                for (k, v) in h.allHeaderFields {
                    if let k = k as? String, let v = v as? String { headers[k.lowercased()] = v }
                }
            }
            completionHandler(.allow)
        }
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    private static func http(_ method: String, _ url: String, _ body: String?, _ cookie: String,
                             _ follow: Bool, _ referer: String) -> Resp {
        var cur = url
        var resp = Resp()
        for _ in 0..<(follow ? 8 : 1) {
            guard let u = URL(string: cur) else { break }
            var req = URLRequest(url: u)
            req.httpMethod = method
            req.timeoutInterval = 15
            req.setValue(ua, forHTTPHeaderField: "User-Agent")
            req.setValue("*/*", forHTTPHeaderField: "Accept")
            req.setValue("zh-CN,zh;q=0.9", forHTTPHeaderField: "Accept-Language")
            if !cookie.isEmpty { req.setValue(cookie, forHTTPHeaderField: "Cookie") }
            if !referer.isEmpty { req.setValue(referer, forHTTPHeaderField: "Referer") }
            if method == "POST" {
                req.setValue("application/x-www-form-urlencoded; charset=UTF-8", forHTTPHeaderField: "Content-Type")
                req.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
                req.httpBody = (body ?? "").data(using: .utf8)
            }
            let delegate = CaptureDelegate()
            let session = URLSession(configuration: .default, delegate: delegate, delegateQueue: nil)
            let sem = DispatchSemaphore(value: 0)
            var data: Data?
            let task = session.dataTask(with: req) { d, _, _ in
                data = d
                sem.signal()
            }
            task.resume()
            sem.wait()
            session.invalidateAndCancel()
            resp.code = (task.response as? HTTPURLResponse)?.statusCode ?? 0
            resp.body = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            resp.url = task.response?.url?.absoluteString ?? cur
            resp.location = delegate.headers["location"] ?? ""
            resp.setCookie = delegate.headers["set-cookie"] ?? ""
            if follow, resp.code >= 300 && resp.code < 400, !resp.location.isEmpty {
                cur = absUrl(resp.location, base: resp.url)
                continue
            }
            break
        }
        return resp
    }

    private static func extractSessionId(_ setCookie: String) -> String? {
        return firstMatch(setCookie, "JSESSIONID=([^;\\s]+)")
    }

    private static func absUrl(_ path: String, base: String) -> String {
        let p = path.replacingOccurrences(of: "&amp;", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        if p.hasPrefix("http://") || p.hasPrefix("https://") { return p }
        return URL(string: p, relativeTo: URL(string: base))?.absoluteString ?? p
    }

    private static func enc(_ s: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return (s.replacingOccurrences(of: " ", with: "+"))
            .addingPercentEncoding(withAllowedCharacters: allowed) ?? s
    }

    private static func firstMatch(_ text: String, _ pattern: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return nil }
        let ns = text as NSString
        guard let m = re.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)), m.numberOfRanges >= 2 else { return nil }
        return ns.substring(with: m.range(at: 1))
    }

    private static func snippet(_ s: String) -> String {
        let t = s.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        return String(t.prefix(120))
    }
}
