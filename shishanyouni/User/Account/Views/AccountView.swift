import SwiftUI

struct AccountView: View
{
    @EnvironmentObject private var user: User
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
                        AccountAvatar(image: user.account.avatarImage, size: 100)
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
                    nicknameDraft = user.account.nickname
                    showNicknameAlert = true
                } label: {
                    HStack {
                        Text("昵称").foregroundStyle(.primary)
                        Spacer()
                        Text(user.account.nickname.isEmpty ? "未设置" : user.account.nickname)
                            .foregroundStyle(.secondary)
                        Image(systemName: "pencil").foregroundStyle(.secondary)
                    }
                }
            }

            Section {
                LabeledContent("学号", value: user.account.school_id.isEmpty ? "未绑定" : user.account.school_id)
                if !user.account.school_id.isEmpty {
                    Picker("学制", selection: $user.account.studyDuration) {
                        ForEach(StudyPeriod.durations, id: \.self) { years in
                            Text("\(years) 年").tag(years)
                        }
                    }
                    .pickerStyle(.menu)
                }
                NavigationLink {
                    LoginView()
                } label: {
                    HStack {
                        Label("绑定与管理账号", systemImage: "person.badge.key")
                        Spacer()
                        Text(bindingStatusText)
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("学校账号")
            } footer: {
                if user.account.requiresPasswordReentry {
                    Text("账号已绑定，但本次启动没有可用的学校密码（关闭「记住密码」后重启会这样）。请点「绑定与管理账号」重新输入密码。")
                } else if !user.account.school_id.isEmpty {
                    Text("课表和学业只显示学制内已开始的学期。调整学制不会删除已保存的课程、考试或成绩。")
                }
            }

            Section {
                AccountBindingStatusCards(backgroundColor: Color(uiColor: .secondarySystemGroupedBackground))
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }
        }
        .navigationTitle("账号设置")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .sheet(isPresented: $showAvatarPicker) {
            AccountAvatarPicker { image in
                do { try user.account.saveAvatar(image) } catch { avatarError = true }
            }
            .ignoresSafeArea()
        }
        .alert("昵称设置", isPresented: $showNicknameAlert) {
            TextField("输入你的昵称", text: $nicknameDraft)
                .textInputAutocapitalization(.never)
            Button("取消", role: .cancel) {}
            Button("确定") {
                user.account.nickname = nicknameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                user.account.saveUserNickname()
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

    private var bindingStatusText: String
    {
        switch user.account.credentialHealth
        {
        case .unbound: return "未绑定"
        case .ready: return "已绑定"
        case .passwordReentryRequired: return "需重新输入密码"
        }
    }
}
