import SwiftUI
import Darwin

@main
struct CampusGongyiApp: App {
    @StateObject private var state = AppState()
    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(state)
        }
    }
}

final class AppState: ObservableObject {
    @Published var accepted = LocalStore.disclaimerAccepted
    @Published var semester: Semester? = LocalStore.mySemester
    @Published var boySemester: Semester? = LocalStore.boySemester
    @Published var girlSemester: Semester? = LocalStore.girlSemester
    @Published var couple: CoupleConfig = LocalStore.couple
    @Published var works: [CourseWork] = LocalStore.cachedWorks
    @Published var tab = 0
    @Published var syncingSchedule = false
    @Published var syncingHomework = false
    @Published var blockedReason: String?
    @Published var announcement: GateAnnouncement?
    @Published var showAbout = false
    @Published var showAccount = false
    @Published var showCoupleSettings = false
    @Published var showChaoxingLogin = false
    @Published var toast: String?

    func acceptDisclaimer() {
        LocalStore.disclaimerAccepted = true
        accepted = true
        checkGate()
        autoSync()
    }

    func checkGate() {
        RemoteGate.check { [weak self] d in
            guard let self = self else { return }
            if !d.allowed {
                self.blockedReason = d.reason.isEmpty ? RemoteGate.defaultOffNotice : d.reason
            } else {
                self.blockedReason = nil
                if let ann = d.announcement { self.announcement = ann }
            }
        }
    }

    func autoSync() {
        if LocalStore.hasAccount { syncSchedule() }
        if HomeworkFetcher.isLoggedIn() { syncHomework() }
    }

    func syncSchedule() {
        let sid = LocalStore.sid
        let pwd = LocalStore.pwd
        guard !sid.isEmpty && !pwd.isEmpty else {
            showAccount = true
            return
        }
        syncingSchedule = true
        CasScheduleFetcher.fetch(sid: sid, pwd: pwd) { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .success(let sem):
                self.semester = sem
                LocalStore.mySemester = sem
                self.toast = "课表已通过教务接口导入（\(sem.weeks.count) 周）"
                if !self.couple.enabled {
                    // 若旧情侣缓存存在，同步单人缓存到双子缓存的对应一侧
                    if self.couple.boySid == sid { self.boySemester = sem; LocalStore.boySemester = sem }
                    if self.couple.girlSid == sid { self.girlSemester = sem; LocalStore.girlSemester = sem }
                }
            case .failure(let err):
                self.toast = err.localizedDescription
            }
            self.syncingSchedule = false
        }
    }

    func syncCoupleSchedules() {
        let cfg = LocalStore.couple
        if !cfg.boySid.isEmpty && !cfg.boyPwd.isEmpty {
            CasScheduleFetcher.fetch(sid: cfg.boySid, pwd: cfg.boyPwd) { [weak self] result in
                if case .success(let sem) = result {
                    self?.boySemester = sem
                    LocalStore.boySemester = sem
                }
            }
        }
        if !cfg.girlSid.isEmpty && !cfg.girlPwd.isEmpty {
            CasScheduleFetcher.fetch(sid: cfg.girlSid, pwd: cfg.girlPwd) { [weak self] result in
                if case .success(let sem) = result {
                    self?.girlSemester = sem
                    LocalStore.girlSemester = sem
                }
            }
        }
    }

    func syncHomework() {
        guard HomeworkFetcher.isLoggedIn() else {
            toast = "请先在「关于」中登录学习通"
            return
        }
        syncingHomework = true
        HomeworkFetcher.shared.fetch { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .success(let list):
                let deleted = LocalStore.deletedWorkKeys
                let filtered = list.filter { !deleted.contains($0.id) }
                self.works = filtered
                LocalStore.cachedWorks = filtered
                self.toast = "已同步 \(filtered.count) 条作业"
            case .failure(let err):
                self.toast = err.localizedDescription
            }
            self.syncingHomework = false
        }
    }

    func deleteWork(_ id: String) {
        var deleted = LocalStore.deletedWorkKeys
        deleted.insert(id)
        LocalStore.deletedWorkKeys = deleted
        works.removeAll { $0.id == id }
        LocalStore.cachedWorks = works
    }

    func toggleCouple() {
        var c = couple
        if !c.enabled {
            let hasInfo = !(c.boySid.isEmpty && c.girlSid.isEmpty)
            if !hasInfo {
                showCoupleSettings = true
                return
            }
            c.enabled = true
            couple = c
            LocalStore.couple = c
            syncCoupleSchedules()
        } else {
            c.enabled = false
            couple = c
            LocalStore.couple = c
        }
    }

    func saveCouple(_ c: CoupleConfig) {
        couple = c
        LocalStore.couple = c
        syncCoupleSchedules()
    }
}

struct RootView: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        Group {
            if !state.accepted {
                DisclaimerView { state.acceptDisclaimer() }
            } else if let reason = state.blockedReason {
                blockedView(reason)
            } else {
                mainView
            }
        }
        .alert("作者公告", isPresented: Binding(
            get: { state.announcement != nil },
            set: { if !$0 { if let a = state.announcement { RemoteGate.markAnnouncementRead(a.id) }; state.announcement = nil } }
        )) {
            if let ann = state.announcement, !ann.url.isEmpty {
                Button("查看详情") {
                    if let u = URL(string: ann.url) { UIApplication.shared.open(u) }
                    RemoteGate.markAnnouncementRead(ann.id)
                    state.announcement = nil
                }
            }
            Button("知道了") {
                if let a = state.announcement { RemoteGate.markAnnouncementRead(a.id) }
                state.announcement = nil
            }
        } message: {
            Text(state.announcement?.body ?? "")
        }
        .sheet(isPresented: $state.showAbout) { AboutView() }
        .sheet(isPresented: $state.showAccount) { AccountSettingsView() }
        .sheet(isPresented: $state.showCoupleSettings) {
            CoupleSettingsView(onSave: { state.saveCouple($0) }, onDisable: {
                var c = state.couple
                c.enabled = false
                state.couple = c
                LocalStore.couple = c
            })
        }
        .sheet(isPresented: $state.showChaoxingLogin) { ChaoxingLoginView() }
        .onAppear { if state.accepted { state.checkGate() } }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
            if state.accepted { state.checkGate() }
        }
    }

    private func blockedView(_ reason: String) -> some View {
        VStack(spacing: 18) {
            Text("服务已停止")
                .font(.title2.bold())
            Text(reason)
                .font(.system(size: 14))
                .foregroundColor(Color(hex: "#455A64"))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)
            Button("退出应用") { exit(0) }
                .font(.headline)
                .foregroundColor(.white)
                .padding(.horizontal, 30)
                .padding(.vertical, 10)
                .background(Color(hex: "#1976D2"))
                .cornerRadius(20)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(hex: "#F3F6FB").ignoresSafeArea())
    }

    private var mainView: some View {
        VStack(spacing: 0) {
            // 顶部栏（蓝色渐变）
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("阿坝师范学院校园助手·公益版")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(.white)
                    Text("公益版 · 课表 · 作业 · 洗澡(停用)")
                        .font(.system(size: 10))
                        .foregroundColor(Color.white.opacity(0.85))
                }
                Spacer()
                Button(state.couple.enabled ? "情侣" : "单人") { state.toggleCouple() }
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color(hex: state.couple.enabled ? "#EC407A" : "#3949AB"))
                    .clipShape(Capsule())
                Button("关于") { state.showAbout = true }
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.leading, 6)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(LinearGradient(gradient: Gradient(colors: [Color(hex: "#1E88E5"), Color(hex: "#1565C0")]),
                                       startPoint: .leading, endPoint: .trailing))

            ZStack {
                if state.tab == 0 {
                    ScheduleView(semester: $state.semester, boySemester: $state.boySemester,
                                 girlSemester: $state.girlSemester, couple: $state.couple,
                                 isSyncing: $state.syncingSchedule,
                                 onSync: { state.syncSchedule() },
                                 onEditAccount: { state.showAccount = true },
                                 onEditCouple: { state.showCoupleSettings = true })
                } else if state.tab == 1 {
                    HomeworkView(works: $state.works, isSyncing: $state.syncingHomework,
                                 onSync: { state.syncHomework() },
                                 onOpenLogin: { state.showChaoxingLogin = true },
                                 onDelete: { state.deleteWork($0) })
                } else {
                    WaterView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // 底部导航（校园跑已删除）
            HStack(spacing: 0) {
                tabButton(0, title: "课表", icon: "calendar")
                tabButton(1, title: "学习通作业", icon: "doc.text")
                tabButton(2, title: "洗澡", icon: "drop")
            }
            .padding(.vertical, 8)
            .padding(.bottom, 14)
            .background(Color.white)
            .overlay(Rectangle().fill(Color(hex: "#E8EEF6")).frame(height: 1), alignment: .top)
        }
        .ignoresSafeArea(edges: .bottom)
        .overlay(alignment: .top) {
            if let t = state.toast {
                Text(t)
                    .font(.system(size: 12))
                    .foregroundColor(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Color.black.opacity(0.72))
                    .cornerRadius(16)
                    .padding(.top, 100)
                    .onAppear {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2.6) { state.toast = nil }
                    }
            }
        }
    }

    private func tabButton(_ idx: Int, title: String, icon: String) -> some View {
        Button(action: {
            state.tab = idx
            if idx == 1 && HomeworkFetcher.isLoggedIn() && state.works.isEmpty { state.syncHomework() }
        }) {
            VStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 18))
                Text(title)
                    .font(.system(size: 11, weight: state.tab == idx ? .bold : .regular))
            }
            .foregroundColor(state.tab == idx ? Color(hex: "#0D47A1") : Color(hex: "#8A94A6"))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
            .background(state.tab == idx ? Color(hex: "#E8F1FD") : Color.clear)
            .cornerRadius(12)
            .padding(.horizontal, 6)
        }
    }
}
