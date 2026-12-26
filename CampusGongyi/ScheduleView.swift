import SwiftUI

struct ScheduleView: View {
    @Binding var semester: Semester?
    @Binding var boySemester: Semester?
    @Binding var girlSemester: Semester?
    @Binding var couple: CoupleConfig
    @Binding var isSyncing: Bool
    var onSync: () -> Void
    var onEditAccount: () -> Void
    var onEditCouple: () -> Void

    @State private var shownWeek: Int = 1
    @State private var now = Date()
    @State private var showWeekPicker = false

    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    private let periodW: CGFloat = 68
    private let dayW: CGFloat = 100
    private let headerH: CGFloat = 44
    private let rowH: CGFloat = 56
    private let gapH: CGFloat = 6

    private var activeSemester: Semester? {
        if couple.enabled { return boySemester ?? girlSemester }
        return semester
    }

    private var availableWeeks: [Int] {
        return activeSemester?.weeksWithData() ?? []
    }

    private var grid: [[String]]? {
        return activeSemester?.grid(of: shownWeek)
    }

    private var maxCols: Int {
        return max(1, grid?.map { $0.count }.max() ?? 8)
    }

    var body: some View {
        VStack(spacing: 0) {
            // 顶部说明（与 Android 公益版一致）
            HStack(spacing: 4) {
                if couple.enabled {
                    Text("蓝色=")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(Color(hex: "#0D47A1"))
                    Text(couple.showNames ? couple.boyName : "男生")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(Color(hex: "#0D47A1"))
                    Text(" · 粉色=")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(Color(hex: "#AD1457"))
                    Text(couple.showNames ? couple.girlName : "女生")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(Color(hex: "#AD1457"))
                    Text("（两人同课上下排列）· 左右滑动查看整周 →")
                        .font(.system(size: 11))
                        .foregroundColor(Color(hex: "#AD1457"))
                } else {
                    Text("整学期双人课表 · 后台直连教务")
                        .font(.system(size: 12))
                        .foregroundColor(Color(hex: "#78909C"))
                }
            }
            .padding(.vertical, 6)

            // 周次切换
            HStack(spacing: 12) {
                Button(action: { switchWeek(-1) }) {
                    Image(systemName: "chevron.left").font(.system(size: 15, weight: .bold))
                        .foregroundColor(Color(hex: "#1976D2"))
                }
                Button(action: { showWeekPicker = true }) {
                    Text(availableWeeks.isEmpty ? "暂无课表" : "\(shownWeek) 第\(shownWeek)周")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(Color(hex: "#263238"))
                }
                Button(action: { switchWeek(1) }) {
                    Image(systemName: "chevron.right").font(.system(size: 15, weight: .bold))
                        .foregroundColor(Color(hex: "#1976D2"))
                }
            }
            .padding(.bottom, 6)

            if isSyncing {
                ProgressView("后台导入课表中…")
                    .font(.system(size: 12))
                    .padding(.vertical, 10)
            }

            ScrollView {
                VStack(spacing: 10) {
                    if let grid = grid {
                        scheduleTable(grid)
                    } else {
                        VStack(spacing: 12) {
                            Text("暂无本地课表缓存")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundColor(Color(hex: "#607D8B"))
                            Text("设置学号密码后即可在后台通过学校教务接口导入整学期课表。")
                                .font(.system(size: 12))
                                .foregroundColor(.secondary)
                                .multilineTextAlignment(.center)
                            HStack(spacing: 10) {
                                Button("设置学号密码") { onEditAccount() }
                                Button("更新课表") { onSync() }
                            }
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(.white)
                            .padding(.vertical, 8)
                            .padding(.horizontal, 14)
                            .background(Color(hex: "#1976D2"))
                            .cornerRadius(18)
                        }
                        .padding(24)
                        .frame(maxWidth: .infinity)
                        .background(Color.white)
                        .cornerRadius(14)
                        .padding(.horizontal, 12)
                    }

                    nextClassCards
                }
                .padding(.bottom, 16)
            }
        }
        .background(Color(hex: "#F3F6FB").ignoresSafeArea())
        .onAppear {
            if let sem = activeSemester {
                let w = sem.shownWeek()
                shownWeek = availableWeeks.contains(w) ? w : (availableWeeks.first ?? 1)
            }
        }
        .onChange(of: couple.enabled) { _ in
            if let sem = activeSemester {
                let w = sem.shownWeek()
                shownWeek = availableWeeks.contains(w) ? w : (availableWeeks.first ?? 1)
            }
        }
        .onReceive(timer) { now = $0 }
        .sheet(isPresented: $showWeekPicker) {
            weekPickerSheet
        }
    }

    // MARK: - 课表格

    private func scheduleTable(_ grid: [[String]]) -> some View {
        ScrollView(.horizontal, showsIndicators: true) {
            VStack(spacing: 0) {
                // 表头
                HStack(spacing: 0) {
                    cellText("节次", width: periodW, height: headerH, bg: couple.enabled ? "#D6E9FF" : "#D6E9FF",
                             fg: "#0D47A1", align: .center, bold: true)
                    ForEach(1..<maxCols, id: \.self) { c in
                        let label = grid[safe: 0]?[safe: c] ?? ""
                        cellText(label, width: dayW, height: headerH,
                                 bg: couple.enabled ? "#FBD9E8" : "#D6E9FF",
                                 fg: "#0D47A1", align: .center, bold: true)
                    }
                }
                // 课程行
                ForEach(1..<grid.count, id: \.self) { r in
                    let row = grid[r]
                    let period = ScheduleKit.cleanCell(row[safe: 0] ?? "")
                    if !period.replacingOccurrences(of: " ", with: "").hasPrefix("11-") {
                        let bothSlots = (1..<maxCols).reduce(1) { max($0, coupleSlotsFor(row, $1)) }
                        let slots = couple.enabled ? bothSlots : 1
                        let rowHeight = rowH * CGFloat(slots)
                        HStack(spacing: 0) {
                            cellText(ScheduleKit.periodWithTimes(period), width: periodW, height: rowHeight,
                                     bg: "#F7F9FC", fg: "#263238", align: .top, bold: true, fontSize: 11)
                            ForEach(1..<maxCols, id: \.self) { c in
                                let raw = ScheduleKit.cleanCell(row[safe: c] ?? "")
                                if couple.enabled {
                                    coupleCell(raw, width: dayW, height: rowHeight)
                                } else {
                                    cellText(ScheduleKit.courseDisplayText(raw), width: dayW, height: rowHeight,
                                             bg: raw.isEmpty ? "#FAFBFC" : "#E3F2FD",
                                             fg: "#0D47A1", align: .top, fontSize: 9.5)
                                }
                            }
                        }
                        if r < grid.count - 1 {
                            Spacer().frame(height: gapH)
                        }
                    }
                }
            }
            .background(Color.white)
        }
        .padding(.horizontal, 12)
    }

    private func coupleSlotsFor(_ row: [String], _ col: Int) -> Int {
        return ScheduleKit.coupleSlots(ScheduleKit.cleanCell(row[safe: col] ?? ""))
    }

    private func cellText(_ text: String, width: CGFloat, height: CGFloat, bg: String, fg: String,
                          align: Alignment, bold: Bool = false, fontSize: CGFloat = 11) -> some View {
        Text(text)
            .font(.system(size: fontSize, weight: bold ? .semibold : .regular))
            .foregroundColor(Color(hex: fg))
            .padding(EdgeInsets(top: 3, leading: 4, bottom: 3, trailing: 4))
            .frame(width: width, height: height, alignment: align)
            .background(Color(hex: bg))
            .overlay(Rectangle().stroke(Color(hex: "#E8EEF6"), lineWidth: 0.5))
    }

    /// 情侣双人同格：男生蓝底在上、女生粉底在下，上下留白严格对称（各 2pt，中间 2pt）。
    private func coupleCell(_ raw: String, width: CGFloat, height: CGFloat) -> some View {
        let parts = raw.components(separatedBy: ScheduleKit.coupleSep)
        let boyText = ScheduleKit.courseDisplayText(parts.count > 0 ? parts[0] : "")
        let girlText = ScheduleKit.courseDisplayText(parts.count > 1 ? parts[1] : "")
        let both = !boyText.isEmpty && !girlText.isEmpty
        let innerH = height - 4
        let gap: CGFloat = both ? 2 : 0
        let boyH = both ? (innerH - gap) / 2 : innerH
        let girlH = both ? innerH - gap - boyH : innerH

        return VStack(spacing: gap) {
            if !boyText.isEmpty {
                coupleBlock(boyText, name: couple.showNames ? couple.boyName : "",
                            height: boyH, bg: "#D6E9FF", border: "#90CAF9", fg: "#0D47A1")
            }
            if !girlText.isEmpty {
                coupleBlock(girlText, name: couple.showNames ? couple.girlName : "",
                            height: girlH, bg: "#FBD9E8", border: "#F48FB1", fg: "#AD1457")
            }
        }
        .padding(2)
        .frame(width: width, height: height, alignment: .top)
        .background(Color.white)
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: "#CFDCEB"), lineWidth: 1))
    }

    private func coupleBlock(_ text: String, name: String, height: CGFloat,
                             bg: String, border: String, fg: String) -> some View {
        let label = name.isEmpty ? text : (name + "\n" + text)
        return Text(label)
            .font(.system(size: 9.5))
            .foregroundColor(Color(hex: fg))
            .padding(EdgeInsets(top: 3, leading: 4, bottom: 2, trailing: 4))
            .frame(width: dayW - 4, height: height, alignment: .topLeading)
            .background(Color(hex: bg))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(hex: border), lineWidth: 1))
    }

    // MARK: - 下节课卡片

    private var nextClassCards: some View {
        VStack(spacing: 10) {
            if couple.enabled {
                nextCard(label: couple.showNames ? couple.boyName : "男生",
                         sem: boySemester, titleColor: "#1565C0", borderColor: "#DCE6F2", dot: "#1976D2")
                nextCard(label: couple.showNames ? couple.girlName : "女生",
                         sem: girlSemester, titleColor: "#AD1457", borderColor: "#F8DDE8", dot: "#EC407A")
            } else {
                nextCard(label: "", sem: semester, titleColor: "#1565C0", borderColor: "#DCE6F2", dot: "#1976D2")
            }
            HStack(spacing: 10) {
                Button("设置学号密码") { onEditAccount() }
                Button("更新课表") { onSync() }
                if couple.enabled { Button("情侣设置") { onEditCouple() } }
            }
            .font(.system(size: 12))
            .foregroundColor(Color(hex: "#1976D2"))
        }
        .padding(.horizontal, 12)
    }

    private func nextCard(label: String, sem: Semester?, titleColor: String, borderColor: String, dot: String) -> some View {
        let lesson = sem.flatMap { NextClassFinder.find(in: $0, couple: couple.enabled) }
        let nowMs = Int64(now.timeIntervalSince1970 * 1000)
        let prefix = label.isEmpty ? "" : (label + " · ")
        let title = lesson == nil ? (prefix + "下节课") : (prefix + (lesson!.inProgress ? "正在上课" : "下节课"))
        let countdown: String = {
            guard let l = lesson else { return "" }
            if l.inProgress {
                return "距离下课 " + ScheduleKit.formatCountdown(l.endMs - nowMs, fallback: "即将下课")
            }
            return "距离上课 " + ScheduleKit.formatCountdown(l.startMs - nowMs, fallback: "即将上课")
        }()
        var detail = ""
        if let l = lesson {
            detail = l.title + "\n" + l.dayText + " · 第\(l.weekNo)周 · " + l.period + " · " + l.timeRange
            if !l.detail.isEmpty { detail += "\n" + l.detail }
        } else {
            detail = "近期暂无后续课程安排"
        }

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                HStack(spacing: 8) {
                    RoundedRectangle(cornerRadius: 4).fill(Color(hex: dot)).frame(width: 8, height: 8)
                    Text(title)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(Color(hex: titleColor))
                }
                Spacer()
                if !countdown.isEmpty {
                    Text(countdown)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(Color(hex: "#D84315"))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color(hex: "#FFF3E0"))
                        .overlay(Capsule().stroke(Color(hex: "#FFE0B2"), lineWidth: 1))
                        .clipShape(Capsule())
                }
            }
            Rectangle().fill(Color(hex: "#EDF2F8")).frame(height: 1)
            Text(detail)
                .font(.system(size: 13))
                .foregroundColor(Color(hex: "#263238"))
                .lineSpacing(4)
        }
        .padding(16)
        .background(Color.white)
        .cornerRadius(16)
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color(hex: borderColor), lineWidth: 1))
    }

    // MARK: - 周切换

    private func switchWeek(_ delta: Int) {
        let weeks = availableWeeks
        guard let minW = weeks.first, let maxW = weeks.last else { return }
        var target = shownWeek + delta
        if target > maxW || target < minW { return }
        for _ in 0..<30 {
            if weeks.contains(target) { break }
            target += delta
            if target < minW || target > maxW { return }
        }
        shownWeek = target
    }

    private var weekPickerSheet: some View {
        VStack {
            Text("选择周次").font(.headline).padding()
            ScrollView {
                ForEach(availableWeeks, id: \.self) { w in
                    Button("第 \(w) 周") {
                        shownWeek = w
                        showWeekPicker = false
                    }
                    .font(.system(size: 14))
                    .foregroundColor(w == shownWeek ? Color(hex: "#1976D2") : Color(hex: "#455A64"))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                }
            }
            Button("关闭") { showWeekPicker = false }
                .foregroundColor(.white)
                .padding(.horizontal, 28)
                .padding(.vertical, 9)
                .background(Color(hex: "#1976D2"))
                .cornerRadius(18)
                .padding(.bottom, 20)
        }
    }
}
