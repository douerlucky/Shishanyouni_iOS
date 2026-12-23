import SwiftUI

/// 账号设置和绑定页共用的状态卡片，直接跟随账号状态更新。
struct AccountBindingStatusCards: View
{
    @EnvironmentObject private var user: User
    var backgroundColor = Color(uiColor: .systemGray6)

    var body: some View
    {
        VStack(spacing: 12) {
            statusCard(
                "狮山有你后端连接",
                detail: user.account.isShishanyouniBound ? "已绑定" : "未绑定",
                tint: user.account.isShishanyouniBound ? .green : .red
            )
            statusCard(
                "\(SchoolServiceName.unifiedIdentity)连接",
                detail: casDetailText,
                tint: casStatusTint
            )

            if let error = user.account.credentialLoadError
            {
                noticeRow(
                    text: "已保存的密码暂时无法读取：\(error)。请解锁设备后重新打开应用，或重新输入密码。",
                    icon: "lock.trianglebadge.exclamationmark"
                )
            }
            else if user.account.requiresPasswordReentry
            {
                noticeRow(
                    text: "账号仍已绑定，但本次启动没有学校密码。请重新输入密码，才能继续使用学校直连功能。",
                    icon: "key.horizontal.fill"
                )
            }
        }
    }

    private var casDetailText: String
    {
        guard user.account.isCASBound else { return "未绑定" }
        return user.account.hasSchoolPassword ? "已绑定" : "已绑定 · 需重新输入密码"
    }

    private var casStatusTint: Color
    {
        guard user.account.isCASBound else { return .red }
        return user.account.hasSchoolPassword ? .green : .orange
    }

    private func statusCard(_ title: String, detail: String, tint: Color) -> some View
    {
        HStack(spacing: 12) {
            Circle()
                .fill(tint)
                .frame(width: 12, height: 12)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline)
                    .fontWeight(.medium)
                Text(detail)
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

    private func noticeRow(text: String, icon: String) -> some View
    {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon)
                .foregroundStyle(.orange)
            Text(text)
                .font(.footnote)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
