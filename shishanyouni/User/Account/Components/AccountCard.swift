import SwiftUI

struct AccountCard: View
{
    @EnvironmentObject private var user: User

    private var displayName: String
    {
        if !user.account.nickname.isEmpty { return user.account.nickname }
        return user.account.school_id.isEmpty ? "访客" : user.account.school_id
    }

    var body: some View
    {
        HStack(spacing: 16) {
            AccountAvatar(image: user.account.avatarImage, size: 68)
            VStack(alignment: .leading, spacing: 5) {
                Text(displayName).font(.headline).foregroundStyle(.primary)
                Text(bindingDescription)
                    .font(.subheadline).foregroundStyle(.secondary)
                if let grade = AccountGrade.title(for: user.account.school_id) {
                    Text(grade).font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("年级未识别").font(.caption).foregroundStyle(.secondary)
                }
            }
            .appTextOpacity()
            Spacer(minLength: 0)
        }
        .padding(.vertical, 8)
    }

    private var bindingDescription: String
    {
        switch user.account.credentialHealth
        {
        case .unbound: return "未绑定学校账号"
        case .ready: return "已绑定学校账号"
        case .passwordReentryRequired: return "已绑定 · 需重新输入密码"
        }
    }
}
