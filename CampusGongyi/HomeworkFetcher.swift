import Foundation
import WebKit

/// 学习通作业同步：WKWebView 登录共享 Cookie + 复用 Android 公益版同一套学习通接口。
final class HomeworkFetcher {
    static let shared = HomeworkFetcher()
    private let pcUA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36"
    private let appUA = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"

    private struct Resp {
        var body = ""
        var finalURL = ""
    }

    static func isLoggedIn() -> Bool {
        guard let cookies = HTTPCookieStorage.shared.cookies else { return false }
        return cookies.contains { c in
            let n = c.name.lowercased()
            return (n == "_uid" || n == "uid" || n == "userid") && Int(c.value) != nil
        }
    }

    static func syncCookies(from store: WKHTTPCookieStore, completion: (() -> Void)? = nil) {
        store.getAllCookies { cookies in
            for c in cookies {
                HTTPCookieStorage.shared.setCookie(c)
            }
            completion?()
        }
    }

    func fetch(completion: @escaping (Result<[CourseWork], Error>) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                var courses = try self.fetchCourses()
                if courses.isEmpty { throw NSError(domain: "Homework", code: -1,
                    userInfo: [NSLocalizedDescriptionKey: "未读取到课程列表，请先在「关于/作业」中登录学习通"]) }
                var all: [CourseWork] = []
                for c in courses {
                    all.append(contentsOf: self.fetchWorks(for: c))
                    all.append(contentsOf: self.fetchPractices(for: c))
                }
                let deduped = self.dedup(all)
                DispatchQueue.main.async { completion(.success(deduped)) }
            } catch {
                DispatchQueue.main.async { completion(.failure(error)) }
            }
        }
    }

    // MARK: - 课程列表

    private struct Course {
        var courseId = ""
        var classId = ""
        var cpi = ""
        var name = ""
        var teacher = ""
    }

    private func fetchCourses() throws -> [Course] {
        let url = "https://mooc1-api.chaoxing.com/mycourse/backclazzdata?view=json&getTchClazzType=1&mcode="
        let resp = request(url, method: "GET", body: nil, ua: appUA)
        var out: [Course] = []
        var seen = Set<String>()
        if let data = resp.body.data(using: .utf8),
           let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
           let channels = root["channelList"] as? [[String: Any]] {
            for ch in channels {
                guard let content = ch["content"] as? [String: Any],
                      let courseObj = content["course"] as? [String: Any],
                      let items = courseObj["data"] as? [[String: Any]] else { continue }
                let classId = str(content["id"])
                let cpi = str(content["cpi"])
                for co in items {
                    let courseId = str(co["id"])
                    if courseId.isEmpty || classId.isEmpty { continue }
                    let key = courseId + "_" + classId
                    if seen.contains(key) { continue }
                    seen.insert(key)
                    out.append(Course(courseId: courseId, classId: classId, cpi: cpi,
                                      name: str(co["name"]), teacher: str(co["teacherfactor"])))
                }
            }
        }
        // 频道接口偶尔漏课，用课程页 HTML 补充
        let extraResp = request("https://mooc1.chaoxing.com/visit/courselistdata", method: "POST",
                                body: "courseType=1&courseFolderId=0&baseEducation=0&superstarClass=0",
                                ua: pcUA, referer: "https://mooc1.chaoxing.com/visit/courses")
        for m in matches(extraResp.body, "/visit/stucoursemiddle\\?([^\"'\\s>]+)") {
            let q = m.replacingOccurrences(of: "&amp;", with: "&")
            guard let courseId = firstMatch(q, "(?:courseid|courseId)=(\\d+)"),
                  let classId = firstMatch(q, "(?:clazzid|classId)=(\\d+)") else { continue }
            let key = courseId + "_" + classId
            if seen.contains(key) { continue }
            seen.insert(key)
            out.append(Course(courseId: courseId, classId: classId,
                              cpi: firstMatch(q, "(?:cpi|CPI)=(\\d+)") ?? "", name: "", teacher: ""))
        }
        return out
    }

    // MARK: - 课后作业（work/list + getAllWork）

    private func fetchWorks(for course: Course) -> [CourseWork] {
        let midUrl = "https://mooc1.chaoxing.com/visit/stucoursemiddle?courseid=\(course.courseId)" +
                     "&clazzid=\(course.classId)&vc=1&cpi=\(course.cpi)&ismooc2=1&v=2"
        let mid = request(midUrl, method: "GET", body: nil, ua: pcUA)
        let html = mid.body
        if html.count < 40 { return [] }
        let enc = firstMatch(html, "id=[\"']workEnc[\"'][^>]*value=[\"']([a-f0-9]{32})[\"']")
            ?? firstMatch(html, "[?&]enc=([a-f0-9]{32})") ?? ""

        var out: [CourseWork] = []
        if let allWork = firstMatch(html, "[\"'](/?[^\"']*getAllWork\\?[^\"']+)[\"']") {
            let full = (allWork.hasPrefix("http") ? allWork : "https://mooc1.chaoxing.com" + allWork)
                .replacingOccurrences(of: "&amp;", with: "&")
            for start in stride(from: 0, through: 200, by: 50) {
                let page = request(full + "&start=\(start)&size=50", method: "GET", body: nil, ua: pcUA)
                let one = parseWorkListPage(page.body, course: course)
                if one.isEmpty { break }
                out.append(contentsOf: one)
                if one.count < 50 { break }
            }
        }
        if out.isEmpty && !enc.isEmpty {
            let stuenc = firstMatch(html, "[?&]stuenc=([a-f0-9]{32})") ?? enc
            let bases = ["https://mooc1.chaoxing.com/mooc-ans/mooc2/work/list",
                         "https://mooc1.chaoxing.com/mooc2/work/list",
                         "https://mooc2-ans.chaoxing.com/mooc2/work/list"]
            for base in bases {
                var pageWorks: [CourseWork] = []
                for page in 1...20 {
                    let u = base + "?courseId=\(course.courseId)&classId=\(course.classId)&cpi=\(course.cpi)" +
                            "&enc=\(enc)&stuenc=\(stuenc)&page=\(page)"
                    let r = request(u, method: "GET", body: nil, ua: pcUA)
                    let one = parseWorkListPage(r.body, course: course)
                    if one.isEmpty { break }
                    pageWorks.append(contentsOf: one)
                    if !r.body.contains("下一页") { break }
                }
                if !pageWorks.isEmpty { out = pageWorks; break }
            }
        }
        return out
    }

    private func parseWorkListPage(_ html: String, course: Course) -> [CourseWork] {
        if html.count < 20 { return [] }
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        var out: [CourseWork] = []
        let ns = html as NSString
        // 结构 A：li[data]
        if let liRe = try? NSRegularExpression(pattern: "<li\\b[^>]*\\bdata=[\"']([^\"']+)[\"'][^>]*>([\\s\\S]*?)</li>", options: .caseInsensitive) {
            for m in liRe.matches(in: html, range: NSRange(location: 0, length: ns.length)) where m.numberOfRanges >= 3 {
                let detail = ns.substring(with: m.range(at: 1))
                let body = ns.substring(with: m.range(at: 2))
                let title = pick(body, [
                    "class=\"[^\"]*overHidden2[^\"]*\"[^>]*>([\\s\\S]*?)<",
                    "<p[^>]*>([\\s\\S]*?)</p>", "aria-label=\"([^\"]+)\""])
                let status = pick(body, ["class=\"[^\"]*status[^\"]*\"[^>]*>([\\s\\S]*?)<",
                                         "<strong[^>]*>([\\s\\S]*?)</strong>"])
                let timeText = extractTimeText(body)
                if let w = makeWork(detail: detail, title: title, status: status, timeText: timeText,
                                    now: now, course: course, requireId: false) { out.append(w) }
            }
        }
        // 结构 B：div.titTxt（getAllWork）
        if out.isEmpty {
            if let titRe = try? NSRegularExpression(pattern: "<div[^>]*class=[\"'][^\"']*titTxt[^\"']*[\"'][^>]*>([\\s\\S]{0,1200}?)</div>", options: .caseInsensitive) {
                for m in titRe.matches(in: html, range: NSRange(location: 0, length: ns.length)) where m.numberOfRanges >= 2 {
                    let body = ns.substring(with: m.range(at: 1))
                    let detail = pick(body, ["data\\s*=\\s*[\"']([^\"']*workId[^\"']*)[\"']",
                                             "href=[\"']([^\"']*workId[^\"']*)[\"']",
                                             "data\\s*=\\s*[\"'](\\d{4,})[\"']"])
                    let title = pick(body, ["title=[\"']([^\"']+)[\"']",
                                            "class=[\"'][^\"']*tit[^\"']*[\"'][^>]*>([\\s\\S]*?)<"])
                    let status = pick(body, ["<strong[^>]*>([\\s\\S]*?)</strong>",
                                             "class=[\"'][^\"']*status[^\"']*[\"'][^>]*>([\\s\\S]*?)<"])
                    let timeText = extractTimeText(body)
                    if let w = makeWork(detail: detail, title: title, status: status, timeText: timeText,
                                        now: now, course: course, requireId: true) { out.append(w) }
                }
            }
        }
        return out
    }

    private func makeWork(detail: String, title rawTitle: String, status rawStatus: String,
                          timeText rawTime: String, now: Int64, course: Course,
                          requireId: Bool) -> CourseWork? {
        let title = clean(rawTitle)
        if title.isEmpty || title.count > 200 { return nil }
        if title.contains("分组任务") || title.uppercased().contains("PBL") { return nil }
        let status = clean(rawStatus)
        if isSubmitted(status) { return nil }
        let workId = pick(detail, ["workId=(\\d+)", "workRelationId=(\\d+)", "workId%3D(\\d+)", "^(\\d{4,})$"])
        if requireId && workId.isEmpty { return nil }
        let timeText = clean(rawTime)
        let deadline = parseDeadline(timeText, now: now)
        var w = CourseWork()
        w.title = title
        w.type = "作业"
        w.status = status
        w.time = timeText
        w.rawTime = timeText
        w.deadlineMs = deadline
        w.deadline = deadline > 0 ? fmtFullTime(deadline) : ""
        w.workId = workId
        w.course = course.name
        w.teacher = course.teacher
        if detail.hasPrefix("http") { w.detailUrl = detail.replacingOccurrences(of: "&amp;", with: "&") }
        return w
    }

    // MARK: - 随堂练（activeType=42）

    private func fetchPractices(for course: Course) -> [CourseWork] {
        let uid = currentUid() ?? ""
        let ts = String(Int64(Date().timeIntervalSince1970 * 1000))
        let urls = [
            "https://mobilelearn.chaoxing.com/v2/apis/active/student/activelist?fid=0&courseId=\(course.courseId)&classId=\(course.classId)&showNotStartedActive=0&_=\(ts)",
            "https://mobilelearn.chaoxing.com/v2/apis/active/student/activelist?fid=0&courseId=\(course.courseId)&classId=\(course.classId)&uid=\(uid)&showNotStartedActive=0&_=\(ts)"
        ]
        var out: [CourseWork] = []
        for u in urls {
            let r = request(u, method: "GET", body: nil, ua: appUA)
            if let data = r.body.data(using: .utf8),
               let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
                let dataObj = root["data"] as? [String: Any]
                let list = (dataObj?["activeList"] as? [[String: Any]])
                    ?? (dataObj?["activeListVoList"] as? [[String: Any]])
                    ?? (root["activeList"] as? [[String: Any]]) ?? []
                for a in list {
                    if (a["activeType"] as? Int) ?? 0 != 42 { continue }
                    if isSubmittedActivity(a) { continue }
                    let title = clean(firstNonEmpty(a, ["nameOne", "nameFour", "nameTwo", "name"]))
                    if title.isEmpty || title.count > 200 { continue }
                    let startMs = (a["startTime"] as? Int64) ?? 0
                    let deadline = parseEndTime(a)
                    var w = CourseWork()
                    w.title = title
                    w.type = "随堂练"
                    w.course = course.name
                    w.teacher = course.teacher
                    w.status = statusText(a)
                    w.time = startMs > 0 ? fmtTime(startMs) : ""
                    w.deadlineMs = deadline
                    w.deadline = deadline > 0 ? fmtFullTime(deadline) : ""
                    w.workId = "act-" + str(a["id"])
                    out.append(w)
                }
            }
        }
        return out
    }

    // MARK: - 工具

    private func dedup(_ list: [CourseWork]) -> [CourseWork] {
        var seen = Set<String>()
        var out: [CourseWork] = []
        for w in list {
            let key = w.workId.isEmpty ? (w.title + "|" + String(w.deadlineMs)) : w.workId
            if seen.contains(key) { continue }
            seen.insert(key)
            out.append(w)
        }
        return out
    }

    private func isSubmitted(_ s: String) -> Bool {
        return s.contains("已提交") || s.contains("已完成") || s.contains("已批阅") || s.contains("待批阅")
    }

    private func isSubmittedActivity(_ a: [String: Any]) -> Bool {
        if let info = a["extraInfo"] as? [String: Any] {
            for k in ["finished", "submitStatus", "isSubmit"] {
                if let v = info[k] as? Int, v > 0 { return true }
            }
        }
        return false
    }

    private func statusText(_ a: [String: Any]) -> String {
        if let info = a["extraInfo"] as? [String: Any], let s = info["status"] as? String, !s.isEmpty { return s }
        return ""
    }

    private func parseEndTime(_ a: [String: Any]) -> Int64 {
        for k in ["endTime", "endtime", "deadline"] {
            if let v = a[k] as? Int64, v > 0 { return normalizeMs(v) }
            if let v = a[k] as? Int, v > 0 { return normalizeMs(Int64(v)) }
        }
        return 0
    }

    private func normalizeMs(_ v: Int64) -> Int64 {
        return v < 10_000_000_000 ? v * 1000 : v
    }

    private func currentUid() -> String? {
        return HTTPCookieStorage.shared.cookies?.compactMap { c -> String? in
            let n = c.name.lowercased()
            if n == "_uid" || n == "uid" || n == "userid" { return c.value }
            return nil
        }.first
    }

    private func extractTimeText(_ body: String) -> String {
        var t = pick(body, ["class=[\"'][^\"']*time[^\"']*[\"'][^>]*>([\\s\\S]*?)</",
                            "class=[\"'][^\"']*time[^\"']*[\"'][^>]*>([\\s\\S]{0,120}$)"])
        var c = clean(t)
        if !c.isEmpty && (c.contains("剩余") || c.contains("还有") || c.contains("截止") || c.contains("结束")) {
            return c
        }
        if let v = firstMatch(body, "((?:剩余|还有)\\s*[^<>]{0,30})") { return clean(v) }
        if let v = firstMatch(body, "((?:截止时间|截止日期|结束时间)[^<>]{0,40})") { return clean(v) }
        return c
    }

    private func parseDeadline(_ text: String, now: Int64) -> Int64 {
        let s = text.replacingOccurrences(of: "\\s+", with: "", options: .regularExpression)
        // 绝对时间：yyyy-MM-dd HH:mm
        if let re = try? NSRegularExpression(pattern: "(\\d{4})[-/年](\\d{1,2})[-/月](\\d{1,2})[日\\s]+(\\d{1,2}):(\\d{2})"),
           let m = re.firstMatch(in: s, range: NSRange(location: 0, length: (s as NSString).length)), m.numberOfRanges >= 6 {
            let ns = s as NSString
            let y = Int(ns.substring(with: m.range(at: 1))) ?? 0
            let mo = Int(ns.substring(with: m.range(at: 2))) ?? 1
            let d = Int(ns.substring(with: m.range(at: 3))) ?? 1
            let h = Int(ns.substring(with: m.range(at: 4))) ?? 0
            let mi = Int(ns.substring(with: m.range(at: 5))) ?? 0
            var comps = DateComponents()
            comps.year = y; comps.month = mo; comps.day = d; comps.hour = h; comps.minute = mi
            if let date = Calendar.current.date(from: comps) {
                return Int64(date.timeIntervalSince1970 * 1000)
            }
        }
        // 相对时间：剩余 X天X小时X分钟
        var ms: Int64 = 0
        if let v = firstMatch(s, "(\\d+)\\s*天"), let n = Int64(v) { ms += n * 86_400_000 }
        if let v = firstMatch(s, "(\\d+)\\s*(?:小时|时)"), let n = Int64(v) { ms += n * 3_600_000 }
        if let v = firstMatch(s, "(\\d+)\\s*(?:分钟|分)"), let n = Int64(v) { ms += n * 60_000 }
        return ms > 0 ? now + ms : 0
    }

    private func clean(_ s: String) -> String {
        let noTag = s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        let noSpace = noTag.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        return noSpace.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "&nbsp;", with: "")
            .replacingOccurrences(of: "&amp;", with: "&")
    }

    private func pick(_ text: String, _ patterns: [String]) -> String {
        for p in patterns {
            if let m = firstMatch(text, p) { return m }
        }
        return ""
    }

    private func firstMatch(_ text: String, _ pattern: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return nil }
        let ns = text as NSString
        guard let m = re.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)), m.numberOfRanges >= 2 else { return nil }
        return ns.substring(with: m.range(at: 1))
    }

    private func matches(_ text: String, _ pattern: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return [] }
        let ns = text as NSString
        return re.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap { m in
            m.numberOfRanges >= 2 ? ns.substring(with: m.range(at: 1)) : nil
        }
    }

    private func firstNonEmpty(_ o: [String: Any], _ keys: [String]) -> String {
        for k in keys { if let s = o[k] as? String, !s.isEmpty { return s } }
        return ""
    }

    private func str(_ v: Any?) -> String {
        guard let v = v else { return "" }
        let s = String(describing: v)
        return (s == "<null>" || s == "null") ? "" : s
    }

    private func fmtTime(_ ms: Int64) -> String {
        let d = Date(timeIntervalSince1970: Double(ms) / 1000)
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        return f.string(from: d)
    }

    private func fmtFullTime(_ ms: Int64) -> String {
        let d = Date(timeIntervalSince1970: Double(ms) / 1000)
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f.string(from: d)
    }

    // MARK: - HTTP（共享 HTTPCookieStorage，手动跟随重定向）

    private func request(_ urlStr: String, method: String, body: String?, ua: String, referer: String = "") -> Resp {
        var cur = urlStr
        var resp = Resp()
        for _ in 0..<6 {
            guard let u = URL(string: cur) else { break }
            var req = URLRequest(url: u)
            req.httpMethod = method
            req.timeoutInterval = 12
            req.setValue(ua, forHTTPHeaderField: "User-Agent")
            if !referer.isEmpty { req.setValue(referer, forHTTPHeaderField: "Referer") }
            if method == "POST" {
                req.setValue("application/x-www-form-urlencoded; charset=UTF-8", forHTTPHeaderField: "Content-Type")
                req.httpBody = (body ?? "").data(using: .utf8)
            }
            let store = HTTPCookieStorage.shared
            if let cookies = store.cookies(for: u), !cookies.isEmpty {
                req.setValue(HTTPCookie.requestHeaderFields(with: cookies)["Cookie"], forHTTPHeaderField: "Cookie")
            }
            let sem = DispatchSemaphore(value: 0)
            var data: Data?
            var httpResp: HTTPURLResponse?
            let task = URLSession.shared.dataTask(with: req) { d, r, _ in
                data = d; httpResp = r as? HTTPURLResponse; sem.signal()
            }
            task.resume()
            sem.wait()
            resp.body = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            resp.finalURL = httpResp?.url?.absoluteString ?? cur
            if let code = httpResp?.statusCode, code >= 300 && code < 400,
               let loc = httpResp?.value(forHTTPHeaderField: "Location"), !loc.isEmpty {
                cur = URL(string: loc, relativeTo: httpResp?.url)?.absoluteString ?? loc
                continue
            }
            break
        }
        return resp
    }
}
