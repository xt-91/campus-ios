import SwiftUI

struct CoupleSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var cfg: CoupleConfig = LocalStore.couple
    @State private var showError = false
    var onSave: (CoupleConfig) -> Void
    var onDisable: () -> Void

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("双方信息仅保存在本机，不上传开发者任何服务器。至少填写一方的学号和密码。")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)

                    group("男生（蓝色）", name: $cfg.boyName, sid: $cfg.boySid, pwd: $cfg.boyPwd)
                    group("女生（粉色）", name: $cfg.girlName, sid: $cfg.girlSid, pwd: $cfg.girlPwd)

                    Toggle("显示称呼", isOn: $cfg.showNames)
                        .font(.system(size: 14))
                        .padding(.top, 4)

                    if showError {
                        Text("请至少填写一方的学号和密码")
                            .font(.system(size: 12))
                            .foregroundColor(Color(hex: "#C62828"))
                    }

                    Button("保存并开启") {
                        let ok = !(cfg.boySid.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || cfg.boyPwd.isEmpty)
                            || !(cfg.girlSid.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || cfg.girlPwd.isEmpty)
                        if !ok { showError = true; return }
                        cfg.enabled = true
                        cfg.boyName = cfg.boyName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "男生" : cfg.boyName
                        cfg.girlName = cfg.girlName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "女生" : cfg.girlName
                        LocalStore.couple = cfg
                        onSave(cfg)
                        dismiss()
                    }
                    .font(.headline)
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(Color(hex: "#1976D2"))
                    .cornerRadius(20)

                    Button("关闭情侣模式（信息保留）") {
                        cfg.enabled = false
                        LocalStore.couple = cfg
                        onDisable()
                        dismiss()
                    }
                    .font(.system(size: 13))
                    .foregroundColor(Color(hex: "#AD1457"))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                }
                .padding(20)
            }
            .background(Color(hex: "#F3F6FB").ignoresSafeArea())
            .navigationTitle("情侣模式设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("取消") { dismiss() }
                }
            }
        }
    }

    private func group(_ title: String, name: Binding<String>, sid: Binding<String>, pwd: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 14, weight: .bold))
                .foregroundColor(title.contains("男生") ? Color(hex: "#0D47A1") : Color(hex: "#AD1457"))
            TextField("称呼（可选）", text: name)
                .textFieldStyle(.roundedBorder)
            TextField("学号", text: sid)
                .keyboardType(.numberPad)
                .textFieldStyle(.roundedBorder)
            SecureField("密码", text: pwd)
                .textFieldStyle(.roundedBorder)
        }
        .padding(12)
        .background(Color.white)
        .cornerRadius(12)
    }
}
