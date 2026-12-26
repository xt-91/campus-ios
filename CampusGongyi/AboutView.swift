import SwiftUI
import WebKit

struct AboutView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var showQR = false
    @State private var showAccount = false
    @State private var showChaoxingLogin = false

    private var version: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0.0"
    }

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("阿坝师范学院校园助手")
                        .font(.system(size: 19, weight: .bold))
                        .foregroundColor(Color(hex: "#1565C0"))
                    Text("公益版 v\(version)")
                        .font(.system(size: 13))
                        .foregroundColor(Color(hex: "#607D8B"))

                    sectionTitle("作者信息")
                    Text("开发作者：25级软工岳涛\n本应用为校园学习生活辅助工具，仅供阿坝师范学院在校学生个人使用。")
                        .font(.system(size: 13))
                        .foregroundColor(Color(hex: "#455A64"))
                        .lineSpacing(3)

                    sectionTitle("账号与登录")
                    HStack(spacing: 10) {
                        Button("设置学号密码") { showAccount = true }
                        Button("登录学习通") { showChaoxingLogin = true }
                    }
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.white)
                    .padding(.vertical, 8)
                    .padding(.horizontal, 14)
                    .background(Color(hex: "#1976D2"))
                    .cornerRadius(18)
                    Text("账号密码仅保存在本机，绝不上传至开发者任何服务器。学习通登录后用于同步作业。")
                        .font(.system(size: 12))
                        .foregroundColor(Color(hex: "#78909C"))

                    sectionTitle("自愿打赏")
                    Text("本应用为免费公益版本，打赏完全自愿、金额不限，不打赏也不影响任何功能使用。\n如愿意支持后续维护，可扫码打赏。")
                        .font(.system(size: 13))
                        .foregroundColor(Color(hex: "#455A64"))
                        .lineSpacing(3)
                    Button("查看微信收款码") { showQR = true }
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.white)
                        .padding(.vertical, 8)
                        .padding(.horizontal, 14)
                        .background(Color(hex: "#2E6FD6"))
                        .cornerRadius(18)

                    sectionTitle("免责声明")
                    Text(DisclaimerText.body)
                        .font(.system(size: 13))
                        .foregroundColor(Color(hex: "#455A64"))
                        .lineSpacing(3)
                    Text(LocalStore.disclaimerAccepted ? "✓ 已阅读并遵守免责声明" : "尚未确认免责声明")
                        .font(.system(size: 12))
                        .foregroundColor(LocalStore.disclaimerAccepted ? Color(hex: "#2E7D32") : Color(hex: "#C62828"))
                }
                .padding(20)
            }
            .background(Color(hex: "#F3F6FB").ignoresSafeArea())
            .navigationTitle("关于")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("关闭") { dismiss() }
                }
            }
        }
        .sheet(isPresented: $showQR) { DonateQRView() }
        .sheet(isPresented: $showAccount) { AccountSettingsView() }
        .sheet(isPresented: $showChaoxingLogin) { ChaoxingLoginView() }
    }

    private func sectionTitle(_ s: String) -> some View {
        Text(s)
            .font(.system(size: 15, weight: .bold))
            .foregroundColor(Color(hex: "#263238"))
            .padding(.top, 4)
    }
}

struct DonateQRView: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(spacing: 14) {
            Text("自愿打赏")
                .font(.title3.bold())
            Text("打赏完全自愿、金额不限，不打赏也不影响任何功能使用。")
                .font(.system(size: 13))
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
            if let img = UIImage(named: "donate_qr") {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 240, height: 240)
                    .padding(10)
                    .background(Color.white)
                    .cornerRadius(12)
            }
            Button("关闭") { dismiss() }
                .foregroundColor(.white)
                .padding(.horizontal, 28)
                .padding(.vertical, 9)
                .background(Color(hex: "#1976D2"))
                .cornerRadius(18)
        }
        .padding(24)
    }
}

struct AccountSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var sid = LocalStore.sid
    @State private var pwd = LocalStore.pwd
    @State private var saved = false

    var body: some View {
        NavigationView {
            VStack(alignment: .leading, spacing: 14) {
                Text("学号与密码仅保存在本机，用于后台导入课表，不会上传至开发者任何服务器。")
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
                TextField("学号", text: $sid)
                    .keyboardType(.numberPad)
                    .textFieldStyle(.roundedBorder)
                SecureField("密码", text: $pwd)
                    .textFieldStyle(.roundedBorder)
                Button("保存") {
                    LocalStore.saveAccount(sid: sid, pwd: pwd)
                    saved = true
                    dismiss()
                }
                .font(.headline)
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 11)
                .background(Color(hex: "#1976D2"))
                .cornerRadius(20)
                Spacer()
            }
            .padding(20)
            .navigationTitle("设置学号密码")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }
}

/// 学习通 WebView 登录：成功后把 WKHTTPCookieStore 的 Cookie 同步到 HTTPCookieStorage 供作业接口使用。
struct ChaoxingLoginView: UIViewControllerRepresentable {
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator {
        return Coordinator(dismiss: dismiss)
    }

    func makeUIViewController(context: Context) -> UIViewController {
        let vc = UIViewController()
        let web = WKWebView(frame: .zero)
        web.navigationDelegate = context.coordinator
        web.translatesAutoresizingMaskIntoConstraints = false
        vc.view.addSubview(web)
        NSLayoutConstraint.activate([
            web.topAnchor.constraint(equalTo: vc.view.topAnchor),
            web.leadingAnchor.constraint(equalTo: vc.view.leadingAnchor),
            web.trailingAnchor.constraint(equalTo: vc.view.trailingAnchor),
            web.bottomAnchor.constraint(equalTo: vc.view.bottomAnchor)
        ])
        let url = URL(string: "https://passport2.chaoxing.com/login?refer=https%3A%2F%2Fi.chaoxing.com")!
        web.load(URLRequest(url: url))
        return vc
    }

    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        let dismiss: DismissAction
        init(dismiss: DismissAction) { self.dismiss = dismiss }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { cookies in
                let hasUid = cookies.contains { c in
                    let n = c.name.lowercased()
                    return (n == "_uid" || n == "uid" || n == "userid") && Int(c.value) != nil
                }
                if hasUid {
                    HomeworkFetcher.syncCookies(from: webView.configuration.websiteDataStore.httpCookieStore) {
                        DispatchQueue.main.async { self.dismiss() }
                    }
                }
            }
        }
    }
}
