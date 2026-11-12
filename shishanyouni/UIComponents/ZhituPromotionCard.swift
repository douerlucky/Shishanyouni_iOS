import SwiftUI

/// “我的”和校园通行证页共用的知途公测介绍卡片。
struct ZhituPromotionCard: View
{
    @Environment(\.openURL) private var openURL

    var body: some View
    {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)

        VStack(alignment: .leading, spacing: 14)
        {
            HStack(spacing: 12)
            {
                Image("ZhituLogo")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 48, height: 48)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 6)
                {
                    Text("试试知途")
                        .font(.system(size: 19, weight: .bold, design: .rounded))
                        .foregroundStyle(.primary)
                        .appTextOpacity()

                    Text("一个陪伴你大学四年的伴学智能 Agent")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .appTextOpacity()
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Image("ZhituChime")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 86, height: 120)
                    .accessibilityHidden(true)
            }

            Text("下载体验即可获得一个月狮山有你通行证")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(appActionBlue)
                .fixedSize(horizontal: false, vertical: true)
                .appTextOpacity()

            LiquidGlassCapsuleButton(title: "打开官网了解", tint: appActionBlue)
            {
                if let url = URL(string: "https://zhitu.douerlucky.cn/")
                {
                    openURL(url)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background
        {
            shape.fill(Color(uiColor: .secondarySystemGroupedBackground))
                .overlay(shape.fill(appActionBlue.opacity(0.12)))
                .componentBackgroundOpacity()
        }
    }
}
