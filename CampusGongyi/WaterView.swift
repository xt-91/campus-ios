import SwiftUI

/// 公益版「洗澡」占位页：仅保留界面，不含任何蓝牙、水表协议、云端结算或设备控制代码。
struct WaterView: View {
    private let reasons = [
        "1. 本版本该功能为空壳，仅作界面展示，不提供开水、关水、查余额或账单结算。",
        "2. 相关实现存在缺陷，可能导致扣费异常、账单丢失或无法正常付款，请勿依赖第三方补丁拼凑使用。",
        "3. 涉及第三方设备协议与云端结算服务，存在侵权与合规风险，故公益版整体移除其后端实现。"
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("功能不可用")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(Color(hex: "#C62828"))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color(hex: "#FDECEF"))
                    .cornerRadius(20)

                Text("公益版不提供「洗澡」功能")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(Color(hex: "#263238"))
                    .padding(.top, 4)

                Text("为避免设备与资金风险，本版本仅保留界面，未接入任何水表、蓝牙或结算服务。")
                    .font(.system(size: 13))
                    .foregroundColor(Color(hex: "#607D8B"))
                    .lineSpacing(3)

                ForEach(reasons, id: \.self) { r in
                    Text(r)
                        .font(.system(size: 13))
                        .foregroundColor(Color(hex: "#37474F"))
                        .lineSpacing(3)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(hex: "#FAFBFD"))
                        .cornerRadius(10)
                }

                Text("如需使用洗澡/水表功能，请使用学校官方渠道或开发者个人版本。")
                    .font(.system(size: 12))
                    .foregroundColor(Color(hex: "#90A4AE"))
                    .padding(.top, 6)
            }
            .padding(18)
            .background(Color.white)
            .cornerRadius(14)
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(Color(hex: "#F2D7DC"), lineWidth: 1)
            )
            .padding(12)
        }
        .background(Color(hex: "#F3F6FB").ignoresSafeArea())
    }
}
