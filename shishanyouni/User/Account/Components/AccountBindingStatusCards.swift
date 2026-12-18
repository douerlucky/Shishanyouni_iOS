import SwiftUI

/// 账号设置和绑定页共用的状态卡片，直接跟随账号状态更新。
struct AccountBindingStatusCards: View
{
    @EnvironmentObject private var userinfo: userInfo
    var backgroundColor = Color(uiColor: .systemGray6)

    var body: some View
    {
        VStack(spacing: 12) {
            statusCard("狮山有你后端连接", isBound: userinfo.isShishanyouniBound)
            statusCard("\(SchoolServiceName.unifiedIdentity)连接", isBound: userinfo.isCASBound)
        }
    }

    private func statusCard(_ title: String, isBound: Bool) -> some View
    {
        HStack(spacing: 12) {
            Circle()
                .fill(isBound ? Color.green : Color.red)
                .frame(width: 12, height: 12)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline)
                    .fontWeight(.medium)
                Text(isBound ? "已绑定" : "未绑定")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(backgroundColor, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
