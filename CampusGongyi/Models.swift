import Foundation

// MARK: - 课表数据（与 Android 公益版缓存结构同构）

struct WeekData: Codable {
    var week: Int
    var grid: [[String]]
}

struct Semester: Codable {
    var ok: Bool = true
    var mode: String = "semester"
    var weeks: [WeekData] = []
    var days: [String] = []
    var term: String = ""
    var currentWeek: Int = 1
    var weekAnchorMs: Int64 = 0
    var weekAnchorWeek: Int = 0
    var source: String = "direct-api"

    static func parse(_ text: String) -> Semester? {
        guard let data = text.data(using: .utf8) else { return nil }
        guard let sem = try? JSONDecoder().decode(Semester.self, from: data), sem.mode == "semester" else {
            return nil
        }
        return sem
    }

    func jsonString() -> String {
        guard let data = try? JSONEncoder().encode(self) else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }

    func grid(of week: Int) -> [[String]]? {
        return weeks.first(where: { $0.week == week })?.grid
    }

    func weeksWithData() -> [Int] {
        return weeks.filter { !$0.grid.isEmpty }.map { $0.week }.sorted()
    }

    func shownWeek() -> Int {
        let apiWeek = max(1, currentWeek)
        let anchorWeek = weekAnchorWeek > 0 ? weekAnchorWeek : apiWeek
        let anchorMs = weekAnchorMs > 0 ? weekAnchorMs : Int64(Date().timeIntervalSince1970 * 1000)
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let days = (nowMs - anchorMs) / 86_400_000
        var week = anchorWeek + Int(days / 7)
        if week < 1 { week = 1 }
        let maxWeek = weeks.map { $0.week }.max() ?? week
        if week > maxWeek { week = maxWeek }
        return week
    }
}

// MARK: - 作业数据

struct CourseWork: Codable, Identifiable {
    var id: String { workId.isEmpty ? (title + "|" + deadline) : workId }
    var title: String = ""
    var type: String = "作业"
    var status: String = ""
    var time: String = ""
    var deadlineMs: Int64 = 0
    var deadline: String = ""
    var course: String = ""
    var teacher: String = ""
    var workId: String = ""
    var detailUrl: String = ""
    var rawTime: String = ""
    var isPractice: Bool { type == "随堂练" }

    var isPastDue: Bool {
        return deadlineMs > 0 && deadlineMs < Int64(Date().timeIntervalSince1970 * 1000)
    }
}

// MARK: - 情侣模式配置

struct CoupleConfig: Codable {
    var enabled: Bool = false
    var boyName: String = "男生"
    var boySid: String = ""
    var boyPwd: String = ""
    var girlName: String = "女生"
    var girlSid: String = ""
    var girlPwd: String = ""
    var showNames: Bool = true
}

// MARK: - 作息与课程工具

enum ScheduleKit {
    static let weekCN = ["周一", "周二", "周三", "周四", "周五", "周六", "周日"]
    static let periodStart = ["08:20", "09:15", "10:20", "11:15", "14:20", "15:15", "16:20", "17:15", "19:20", "20:15"]
    static let periodEnd = ["09:05", "10:00", "11:05", "12:00", "15:05", "16:00", "17:05", "18:00", "20:05", "21:00"]
    static let coupleSep = "@@COUPLE@@"
    static let nextCourseSep = "@@NEXT@@"

    static func hhmmToMinutes(_ s: String) -> Int {
        let p = s.split(separator: ":")
        guard p.count == 2, let h = Int(p[0]), let m = Int(p[1]) else { return 0 }
        return h * 60 + m
    }

    static func minutesToHHmm(_ min: Int) -> String {
        return String(format: "%02d:%02d", min / 60, min % 60)
    }

    /// 把「1-2节」换算成整大节起止分钟（统一作息，不分季节）
    static func periodMinutes(_ period: String) -> (Int, Int)? {
        let pattern = try? NSRegularExpression(pattern: "(\\d+)\\s*[-—~至]\\s*(\\d+)")
        let ns = period as NSString
        var first = 0, last = 0
        if let m = pattern?.firstMatch(in: period, range: NSRange(location: 0, length: ns.length)), m.numberOfRanges >= 3 {
            first = Int(ns.substring(with: m.range(at: 1))) ?? 0
            last = Int(ns.substring(with: m.range(at: 2))) ?? 0
        } else {
            let single = try? NSRegularExpression(pattern: "(\\d+)\\s*节")
            if let m = single?.firstMatch(in: period, range: NSRange(location: 0, length: ns.length)), m.numberOfRanges >= 2 {
                first = Int(ns.substring(with: m.range(at: 1))) ?? 0
                last = first
            }
        }
        guard first >= 1, last <= periodStart.count, first <= last else { return nil }
        return (hhmmToMinutes(periodStart[first - 1]), hhmmToMinutes(periodEnd[last - 1]))
    }

    static func periodWithTimes(_ period: String) -> String {
        guard let mins = periodMinutes(period) else { return period }
        return period + "\n" + minutesToHHmm(mins.0) + "–" + minutesToHHmm(mins.1)
    }

    static func formatCountdown(_ diffMs: Int64, fallback: String) -> String {
        if diffMs < 1000 { return fallback }
        let total = diffMs / 1000
        let days = total / 86400
        let hours = (total % 86400) / 3600
        let mins = (total % 3600) / 60
        let secs = total % 60
        var out = ""
        if days > 0 { out += "\(days)天 " }
        out += "\(hours)小时 \(mins)分 \(secs)秒"
        return out
    }

    static func cleanCell(_ s: String) -> String {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return (t == "null" || t == "<null>") ? "" : t
    }

    /// 与 Android courseDisplayText 一致：课程名 + 教师 · 教室 · 周次 + 【班级】
    static func courseDisplayText(_ raw: String) -> String {
        let cell = cleanCell(raw)
        if cell.isEmpty { return "" }
        let parts = cell.components(separatedBy: nextCourseSep)
        return parts.map { one in
            let lines = one.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            guard let first = lines.first, !first.isEmpty else { return "" }
            var out = first
            if lines.count > 1 {
                out += "\n" + lines.dropFirst().joined(separator: "\n")
            }
            return out
        }.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    static func courseCount(_ raw: String) -> Int {
        let cell = cleanCell(raw)
        if cell.isEmpty { return 0 }
        return max(1, cell.components(separatedBy: nextCourseSep).count)
    }

    static func coupleSlots(_ raw: String) -> Int {
        let parts = raw.components(separatedBy: coupleSep)
        let b = parts.count > 0 ? courseCount(parts[0]) : 0
        let g = parts.count > 1 ? courseCount(parts[1]) : 0
        return max(1, (b > 0 ? 1 : 0) + (g > 0 ? 1 : 0))
    }

    static func detailLabel(_ s: String) -> String {
        if s.contains("实验楼") || s.contains("教室") || s.contains("楼") { return "上课地点" }
        if s.range(of: "^\\p{Han}{2,4}$", options: .regularExpression) != nil && !s.contains("周") {
            return "任课教师"
        }
        return "备注"
    }

    /// 合并两人同一周的课表：表头与节次列共用，课程格用 coupleSep 分隔
    static func mergeCoupleGrid(_ boy: [[String]]?, _ girl: [[String]]?) -> [[String]]? {
        let rows = max(boy?.count ?? 0, girl?.count ?? 0)
        if rows <= 0 { return nil }
        var out: [[String]] = []
        for r in 0..<rows {
            let br = boy?[safe: r]
            let gr = girl?[safe: r]
            let cols = max(br?.count ?? 0, gr?.count ?? 0)
            var line: [String] = []
            for c in 0..<cols {
                let b = cleanCell(br?[safe: c] ?? "")
                let g = cleanCell(gr?[safe: c] ?? "")
                if r == 0 || c == 0 {
                    line.append(b.isEmpty ? g : b)
                } else {
                    line.append(b + coupleSep + g)
                }
            }
            out.append(line)
        }
        return out
    }
}

extension Array {
    subscript(safe index: Int) -> Element? {
        return index >= 0 && index < count ? self[index] : nil
    }
}

// MARK: - 下节课查找

struct NextLesson {
    var startMs: Int64
    var endMs: Int64
    var inProgress: Bool
    var title: String
    var period: String
    var timeRange: String
    var dayText: String
    var weekNo: Int
    var detail: String
}

enum NextClassFinder {
    static func find(in sem: Semester, couple: Bool) -> NextLesson? {
        if sem.weeks.isEmpty { return nil }
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let anchorWeek = sem.weekAnchorWeek > 0 ? sem.weekAnchorWeek : max(1, sem.currentWeek)
        let anchorMs = sem.weekAnchorMs > 0 ? sem.weekAnchorMs : nowMs
        let maxWeek = sem.weeks.map { $0.week }.max() ?? 0
        let calendar = Calendar.current

        for offset in 0...7 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: Date()) else { continue }
            var comps = calendar.dateComponents([.year, .month, .day], from: day)
            comps.hour = 0; comps.minute = 0; comps.second = 0
            guard let dayStart = calendar.date(from: comps) else { continue }
            let dayStartMs = Int64(dayStart.timeIntervalSince1970 * 1000)
            let weekNo = anchorWeek + Int(((dayStartMs + 12 * 3_600_000 - anchorMs) / 86_400_000) / 7)
            if weekNo < 1 || weekNo > maxWeek { continue }
            let col = ((calendar.component(.weekday, from: day) + 5) % 7) + 1 // 周一=1
            guard let grid = sem.grid(of: weekNo), col < (grid[safe: 1]?.count ?? 0) else { continue }
            let dayText = ScheduleKit.weekCN[col - 1]
            for r in 1..<grid.count {
                let row = grid[r]
                let period = ScheduleKit.cleanCell(row[safe: 0] ?? "")
                if period.replacingOccurrences(of: " ", with: "").hasPrefix("11-") { continue }
                let raw = ScheduleKit.cleanCell(row[safe: col] ?? "")
                if raw.isEmpty || raw == "null" { continue }
                guard let mins = ScheduleKit.periodMinutes(period) else { continue }
                let startMs = dayStartMs + Int64(mins.0) * 60_000
                let endMs = dayStartMs + Int64(mins.1) * 60_000
                let inProgress = startMs <= nowMs && nowMs < endMs
                if !inProgress && startMs <= nowMs { continue }
                let cellText = couple ? raw.components(separatedBy: ScheduleKit.coupleSep).first ?? "" : raw
                let firstCourse = cellText.components(separatedBy: ScheduleKit.nextCourseSep).first ?? ""
                let lines = firstCourse.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                guard let title = lines.first, !title.isEmpty else { continue }
                var detail = ""
                for line in lines.dropFirst() {
                    if line.isEmpty { continue }
                    if !detail.isEmpty { detail += "\n" }
                    if line.hasPrefix("【班级】") {
                        detail += "上课班级：" + line.replacingOccurrences(of: "【班级】", with: "")
                    } else {
                        let segs = line.components(separatedBy: CharacterSet(charactersIn: "·、|,，/"))
                        for seg in segs {
                            let s = seg.trimmingCharacters(in: .whitespacesAndNewlines)
                            if s.isEmpty { continue }
                            if !detail.isEmpty { detail += "\n" }
                            detail += ScheduleKit.detailLabel(s) + "：" + s
                        }
                    }
                }
                if couple && cellText.contains(ScheduleKit.nextCourseSep) {
                    let cnt = cellText.components(separatedBy: ScheduleKit.nextCourseSep).count
                    if !detail.isEmpty { detail += "\n" }
                    detail += "本节课程：\(cnt) 门"
                }
                return NextLesson(startMs: startMs, endMs: endMs, inProgress: inProgress,
                                  title: title, period: period,
                                  timeRange: ScheduleKit.minutesToHHmm(mins.0) + "–" + ScheduleKit.minutesToHHmm(mins.1),
                                  dayText: dayText, weekNo: weekNo, detail: detail)
            }
        }
        return nil
    }
}
