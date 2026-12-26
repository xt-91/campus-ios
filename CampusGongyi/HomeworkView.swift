import SwiftUI

struct HomeworkView: View {
    @Binding var works: [CourseWork]
    @Binding var isSyncing: Bool
    var onSync: () -> Void
    var onOpenLogin: () -> Void
    var onDelete: (String) -> Void

    @State private var tab = 0

    private var urgentMs: Int64 = 48 * 3600 * 1000

    init(works: Binding<[CourseWork]>, isSyncing: Binding<Bool>,
         onSync: @escaping () -> Void, onOpenLogin: @escaping () -> Void,
         onDelete: @escaping (String) -> Void) {
        self._works = works
        self._isSyncing = isSyncing
        self.onSync = onSync
        self.onOpenLogin = onOpenLogin
        self.onDelete = onDelete
    }
    private var visibleWorks: [CourseWork] {
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        let filtered = works.filter { $0.isPractice == (tab == 1) }
        return filtered.sorted { a, b in
            let da = a.deadlineMs > 0 ? a.deadlineMs : Int64.max
            let db = b.deadlineMs > 0 ? b.deadlineMs : Int64.max
            if da != db { return da < db }
            return a.title < b.title
        }.filter { $0.deadlineMs == 0 || $0.deadlineMs >= now - 3 * 86_400_000 }
    }

    private var urgentCount: Int {
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        return works.filter { $0.deadlineMs > now && $0.deadlineMs <= now + urgentMs }.count
    }

    var body: some View {
        VStack(spacing: 0) {
            Text("共 \(works.count) 条作业，其中 \(urgentCount) 条 48 小时内需处理，已按截止时间排序。")
                .font(.system(size: 12))
                .foregroundColor(Color(hex: "#455A64"))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(Color(hex: "#E8F1FD"))
                .cornerRadius(10)
                .padding(.horizontal, 12)
                .padding(.top, 4)

            // 胶囊切换栏
            HStack(spacing: 0) {
                tabButton(0, title: "作业")
                tabButton(1, title: "随堂练")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            ScrollView {
                if visibleWorks.isEmpty {
                    VStack(spacing: 12) {
                        Text(works.isEmpty ? "暂无本地作业缓存" : "该分类暂无作业")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(Color(hex: "#607D8B"))
                        Text("点击同步后，将使用你登录的学习通账号在后台读取作业；登录态仅保存在本机。")
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                        HStack(spacing: 10) {
                            Button("登录学习通") { onOpenLogin() }
                            Button("同步作业") { onSync() }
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
                } else {
                    LazyVStack(spacing: 10) {
                        ForEach(visibleWorks) { w in
                            workCard(w)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 18)
                }
            }
        }
        .background(Color(hex: "#F3F6FB").ignoresSafeArea())
    }

    private func tabButton(_ idx: Int, title: String) -> some View {
        Button(action: { tab = idx }) {
            Text(title)
                .font(.system(size: 14, weight: tab == idx ? .bold : .regular))
                .foregroundColor(tab == idx ? .white : Color(hex: "#607D8B"))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .background(tab == idx ? Color(hex: "#1976D2") : Color.white)
                .cornerRadius(12)
                .overlay(RoundedRectangle(cornerRadius: 12)
                    .stroke(tab == idx ? Color(hex: "#1976D2") : Color(hex: "#DDE6F2"), lineWidth: 1))
        }
        .padding(.horizontal, idx == 0 ? 2 : 4)
    }

    private func colors(for w: CourseWork) -> (bg: String, fg: String) {
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        if w.deadlineMs == 0 { return ("#F5F7FA", "#607D8B") }
        if w.deadlineMs < now { return ("#FFEBEE", "#C62828") }
        let diff = w.deadlineMs - now
        if diff <= urgentMs { return ("#FFEBEE", "#C62828") }
        if diff <= 7 * 86_400_000 { return ("#E3F2FD", "#0D47A1") }
        if diff <= 30 * 86_400_000 { return ("#FFF8E1", "#E65100") }
        return ("#E8F5E9", "#1B5E20")
    }

    private func remainText(_ w: CourseWork) -> String {
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        let diff = w.deadlineMs - now
        if diff < 0 { return "已截止 \((-diff) / 86_400_000) 天" }
        let days = diff / 86_400_000
        let hours = (diff % 86_400_000) / 3_600_000
        if days > 0 { return "距截止 \(days) 天 \(hours) 小时" }
        let mins = (diff % 3_600_000) / 60_000
        if hours > 0 { return "距截止 \(hours) 小时 \(mins) 分" }
        return "距截止 \(max(0, mins)) 分"
    }

    private func workCard(_ w: CourseWork) -> some View {
        let c = colors(for: w)
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(w.course.isEmpty ? "学习通作业" : w.course)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(Color(hex: "#1565C0"))
                    .lineLimit(1)
                Spacer()
                Text(w.type)
                    .font(.system(size: 10))
                    .foregroundColor(Color(hex: "#0D47A1"))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color(hex: "#E3F2FD"))
                    .cornerRadius(8)
            }
            Text(w.title.isEmpty ? "（无标题作业）" : w.title)
                .font(.system(size: 15, weight: .bold))
                .foregroundColor(Color(hex: "#263238"))
            HStack(spacing: 6) {
                if !w.status.isEmpty {
                    Text(w.status)
                        .font(.system(size: 11))
                        .foregroundColor(Color(hex: "#546E7A"))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color(hex: "#F5F7FA"))
                        .cornerRadius(8)
                }
                Text(w.deadline.isEmpty ? "截止时间未公布" : ("截止 " + w.deadline))
                    .font(.system(size: 12))
                    .foregroundColor(Color(hex: c.fg))
            }
            if w.deadlineMs > 0 {
                Text(remainText(w))
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(Color(hex: c.fg))
            }
        }
        .padding(EdgeInsets(top: 12, leading: 14, bottom: 12, trailing: 14))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(hex: c.bg))
        .cornerRadius(14)
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color(hex: "#E4EAF3"), lineWidth: 1))
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if w.isPastDue {
                Button(role: .destructive) { onDelete(w.id) } label: {
                    Text("删除")
                }
            }
        }
    }
}
