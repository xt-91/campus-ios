import SwiftUI

enum DisclaimerText {
    static let body =
        "1. 应用性质：本应用为个人开发的学习辅助工具，非阿坝师范学院官方应用，" +
        "与学校及超星学习通等第三方平台无隶属、授权或合作关系。\n\n" +
        "2. 数据来源：课表、作业等信息均来自学校官方系统或用户本人设备，应用仅作展示与便捷查询。" +
        "数据准确性、完整性、及时性以学校官方系统为准；因系统维护、接口变更、网络波动或账号权限变化造成的延迟、缺失或错误，本应用不承担任何责任。\n\n" +
        "3. 账号与隐私：学号、密码及情侣模式中双方的账号信息仅保存在本机，不会上传至开发者服务器或任何第三方。" +
        "请自行保管手机与账号，避免在公共设备上保存密码。使用情侣模式前，应已取得对方的明确同意。\n\n" +
        "4. 第三方服务：学习通作业依赖用户本人登录态，课程与作业内容以学习通官方平台显示为准，" +
        "因第三方服务异常产生的问题与本应用无关。\n\n" +
        "5. 使用规范：使用者应遵守学校网络与信息安全管理规定，不得将本应用用于商业用途、转发传播、批量请求、" +
        "绕过权限或任何违反校规及法律法规的行为。因不当使用产生的账号限制、数据异常或其他一切后果，由使用者自行承担。\n\n" +
        "6. 变更与终止：本应用可能随学校接口调整而变更或停止部分功能，不承诺长期可用，也不提供数据备份与恢复服务；" +
        "作者保留随时远程停止本公益版服务的权利。\n\n" +
        "7. iOS 公益版限制：「洗澡」功能为空壳且未接入任何后端实现；本版本不含校园跑模块。请勿尝试二次打包或分发修改版。"
}

struct DisclaimerView: View {
    var onAccept: () -> Void

    @State private var agreed = false

    var body: some View {
        VStack(spacing: 0) {
            Text("免责声明")
                .font(.title2.bold())
                .foregroundColor(Color(hex: "#1565C0"))
                .padding(.top, 28)
                .padding(.bottom, 6)

            Text("首次使用请阅读并勾选确认")
                .font(.subheadline)
                .foregroundColor(.secondary)
                .padding(.bottom, 14)

            ScrollView {
                Text(DisclaimerText.body)
                    .font(.system(size: 13))
                    .foregroundColor(Color(hex: "#455A64"))
                    .lineSpacing(4)
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.white)
                    .cornerRadius(14)
                    .padding(.horizontal, 16)
            }

            HStack(spacing: 10) {
                Image(systemName: agreed ? "checkmark.square.fill" : "square")
                    .foregroundColor(agreed ? Color(hex: "#1976D2") : .gray)
                    .font(.title3)
                Text("我已阅读并遵守上述免责声明")
                    .font(.subheadline)
                    .foregroundColor(Color(hex: "#263238"))
            }
            .contentShape(Rectangle())
            .onTapGesture { agreed.toggle() }
            .padding(.vertical, 14)

            Button(action: { if agreed { onAccept() } }) {
                Text("同意并进入")
                    .font(.headline)
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(agreed ? Color(hex: "#1976D2") : Color.gray.opacity(0.45))
                    .cornerRadius(22)
            }
            .disabled(!agreed)
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .background(Color(hex: "#F3F6FB").ignoresSafeArea())
    }
}

extension Color {
    init(hex: String) {
        let s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        var v: UInt64 = 0
        Scanner(string: s).scanHexInt64(&v)
        let r = Double((v >> 16) & 0xFF) / 255
        let g = Double((v >> 8) & 0xFF) / 255
        let b = Double(v & 0xFF) / 255
        self.init(red: r, green: g, blue: b)
    }
}
