import SwiftUI

struct AccountCard: View
{
    @EnvironmentObject private var userinfo: userInfo

    private var displayName: String
    {
        if !userinfo.nickname.isEmpty { return userinfo.nickname }
        return userinfo.username.isEmpty ? "访客" : userinfo.username
    }

    var body: some View
    {
        HStack(spacing: 16) {
            AccountAvatar(image: userinfo.avatarImage, size: 68)
            VStack(alignment: .leading, spacing: 5) {
                Text(displayName).font(.headline).foregroundStyle(.primary)
                Text(userinfo.isCASBound || userinfo.isShishanyouniBound ? "已绑定学校账号" : "未绑定学校账号")
                    .font(.subheadline).foregroundStyle(.secondary)
                if let grade = AccountGrade.title(for: userinfo.username) {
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
}
