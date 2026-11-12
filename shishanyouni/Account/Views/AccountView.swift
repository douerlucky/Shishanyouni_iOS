import SwiftUI

struct AccountView: View
{
    @EnvironmentObject private var userinfo: userInfo
    @Environment(\.colorStyle) private var colorStyle
    @State private var showAvatarPicker = false
    @State private var showNicknameAlert = false
    @State private var nicknameDraft = ""
    @State private var avatarError = false

    var body: some View
    {
        List {
            Section {
                Button {
                    showAvatarPicker = true
                } label: {
                    VStack(spacing: 8) {
                        AccountAvatar(image: userinfo.avatarImage, size: 100)
                            .overlay(alignment: .bottomTrailing) {
                                Image(systemName: "camera.circle.fill")
                                    .font(.title2)
                                    .symbolRenderingMode(.palette)
                                    .foregroundStyle(.white, colorStyle.resolve(.blue))
                            }
                        Text("更换头像").font(.footnote).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                }
                .buttonStyle(.plain)
                .listRowBackground(Color.clear)
            }

            Section {
                Button {
                    nicknameDraft = userinfo.nickname
                    showNicknameAlert = true
                } label: {
                    HStack {
                        Text("昵称").foregroundStyle(.primary)
                        Spacer()
                        Text(userinfo.nickname.isEmpty ? "未设置" : userinfo.nickname)
                            .foregroundStyle(.secondary)
                        Image(systemName: "pencil").foregroundStyle(.secondary)
                    }
                }
            }

            Section("学校账号") {
                NavigationLink {
                    LoginView()
                } label: {
                    HStack {
                        Label("绑定与管理账号", systemImage: "person.badge.key")
                        Spacer()
                        Text(userinfo.isCASBound || userinfo.isShishanyouniBound ? "已绑定" : "未绑定")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }

                // 连接状态放在“绑定账号”入口下面，和绑定页的顺序保持一致。
                bindingRow("狮山有你后端连接", isBound: userinfo.isShishanyouniBound)
                bindingRow("统一身份认证连接", isBound: userinfo.isCASBound)
            }
        }
        .navigationTitle("账号设置")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .sheet(isPresented: $showAvatarPicker) {
            AccountAvatarPicker { image in
                do { try userinfo.saveAvatar(image) } catch { avatarError = true }
            }
            .ignoresSafeArea()
        }
        .alert("昵称设置", isPresented: $showNicknameAlert) {
            TextField("输入你的昵称", text: $nicknameDraft)
                .textInputAutocapitalization(.never)
            Button("取消", role: .cancel) {}
            Button("确定") {
                userinfo.nickname = nicknameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                userinfo.saveUserNickname()
            }
        } message: {
            Text("请输入你想使用的昵称")
        }
        .alert("头像保存失败", isPresented: $avatarError) {
            Button("好", role: .cancel) {}
        } message: {
            Text("请重试，或检查设备存储空间。")
        }
    }

    private func bindingRow(_ title: String, isBound: Bool) -> some View
    {
        HStack {
            Text(title)
            Spacer()
            Text(isBound ? "已绑定" : "未绑定")
                .foregroundStyle(.secondary)
        }
    }
}
