import Foundation

/// 远程开关与公告：与 Android 公益版共用同一个 Gitee status.json。
struct GateAnnouncement {
    var id: String
    var title: String
    var body: String
    var url: String
}

struct GateDecision {
    var allowed: Bool
    var reason: String
    var notice: String
    var minVersion: Int
    var announcement: GateAnnouncement?
}

enum RemoteGate {
    static let primaryURL = "https://gitee.com/xt0227/campus-gongyi/raw/master/status.json"
    static let backupURL = "https://gitee.com/xt0227/campus-gongyi/raw/main/status.json"
    static let defaultOffNotice = "本公益版本已被作者远程停止服务。\n作者可随时停止所有用户的使用，请关注后续通知。"

    static var cachedNotice: String {
        let n = LocalStore.gateNotice
        return n.isEmpty ? defaultOffNotice : n
    }

    static func check(completion: @escaping (GateDecision) -> Void) {
        DispatchQueue.global(qos: .utility).async {
            var body = fetch(primaryURL)
            if body == nil { body = fetch(backupURL) }
            var decision = GateDecision(allowed: true, reason: "", notice: cachedNotice,
                                        minVersion: 0, announcement: nil)
            if let body = body, let data = body.data(using: .utf8),
               let j = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
                let enabled = (j["enabled"] as? Bool) ?? true
                let minVer = (j["minVersion"] as? Int) ?? 0
                var notice = (j["notice"] as? String) ?? ""
                if notice.isEmpty { notice = defaultOffNotice }
                let annId = ((j["announcementId"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                var annTitle = ((j["announcementTitle"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if annTitle.isEmpty { annTitle = "作者公告" }
                let annBody = ((j["announcement"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let annUrl = ((j["announcementUrl"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                LocalStore.gateEnabledCached = enabled
                LocalStore.gateNotice = notice

                if !enabled {
                    decision.allowed = false
                    decision.reason = notice
                } else if minVer > 0 && appVersionCode() < minVer {
                    decision.allowed = false
                    decision.reason = "本公益版本已过期，请从作者处获取最新版本。"
                } else if !annBody.isEmpty && !annId.isEmpty && annId != LocalStore.announcementReadId {
                    decision.announcement = GateAnnouncement(
                        id: annId, title: annTitle, body: annBody,
                        url: annUrl.lowercased().hasPrefix("https://") ? annUrl : "")
                }
            } else if LocalStore.gateHasCache && !LocalStore.gateEnabledCached {
                // 断网沿用停机缓存：停机优先
                decision.allowed = false
                decision.reason = cachedNotice
            }
            DispatchQueue.main.async { completion(decision) }
        }
    }

    static func markAnnouncementRead(_ id: String) {
        if !id.isEmpty { LocalStore.announcementReadId = id }
    }

    private static func appVersionCode() -> Int {
        guard let info = Bundle.main.infoDictionary,
              let v = info["CFBundleVersion"] as? String, let n = Int(v) else { return 0 }
        return n
    }

    private static func fetch(_ urlStr: String) -> String? {
        guard let url = URL(string: urlStr) else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 6
        req.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        let sem = DispatchSemaphore(value: 0)
        var result: String?
        let task = URLSession.shared.dataTask(with: req) { data, resp, _ in
            if let h = resp as? HTTPURLResponse, h.statusCode == 200, let data = data {
                result = String(data: data, encoding: .utf8)
            }
            sem.signal()
        }
        task.resume()
        sem.wait()
        return result
    }
}
