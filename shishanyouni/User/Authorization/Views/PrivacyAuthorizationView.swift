import SwiftUI

/// 管理各功能在本机为当前账号记住的授权，不修改学校系统中的登录状态。
struct PrivacyAuthorizationView: View
{
    @EnvironmentObject private var user: User
    @State private var rememberedScopes: Set<FeatureAuthorizationScope> = []
    @State private var pendingAuthorization: PendingAuthorization?
    @State private var showRevokeAllAlert = false

    private var hasAccount: Bool
    {
        !user.account.school_id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View
    {
        List
        {
            Section
            {
                ForEach(FeatureAuthorizationScope.allCases)
                { scope in
                    Toggle(isOn: binding(for: scope))
                    {
                        HStack(spacing: 12)
                        {
                            Image(systemName: scope.systemImage)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(scope.tint)
                                .frame(width: 34, height: 34)
                                .optionalLiquidGlass(
                                    in: RoundedRectangle(cornerRadius: 9, style: .continuous),
                                    tint: scope.tint.opacity(0.18),
                                    fallback: scope.tint.opacity(0.15)
                                )

                            Text(scope.displayName)
                                .appTextOpacity()
                        }
                    }
                    .disabled(!hasAccount)
                }
            } header: {
                Text("功能授权")
            } footer: {
                Text(hasAccount
                     ? "开关管理当前账号在本机记住的授权。关闭后，下次进入该功能时会再次询问。"
                     : "请先绑定账号，再管理该账号的功能授权。")
            }

            Section
            {
                LiquidGlassCapsuleButton(title: "撤回所有授权", tint: .red, role: .destructive)
                {
                    showRevokeAllAlert = true
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            } footer: {
                Text("撤回所有授权会清除本机所有账号的授权记录，不会删除账号或退出学校系统。")
            }
        }
        .navigationTitle("隐私与授权")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .onAppear(perform: refresh)
        .onChange(of: user.account.school_id) { refresh() }
        .sheet(item: $pendingAuthorization)
        { pending in
            FeatureAuthorizationSheet(scope: pending.scope, remembersOnApproval: true)
            { _ in
                guard user.account.school_id == pending.account else { return }
                FeatureAuthorizationStore.rememberAuthorization(pending.scope, account: pending.account)
                refresh()
            }
        }
        .alert("撤回所有授权？", isPresented: $showRevokeAllAlert)
        {
            Button("撤回", role: .destructive)
            {
                FeatureAuthorizationStore.revokeAll()
                refresh()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("本机所有账号下次进入需要账号信息的功能时，都需要再次确认授权。")
        }
    }

    private func binding(for scope: FeatureAuthorizationScope) -> Binding<Bool>
    {
        Binding(
            get: { rememberedScopes.contains(scope) },
            set: { enabled in
                if enabled
                {
                    pendingAuthorization = PendingAuthorization(scope: scope, account: user.account.school_id)
                }
                else
                {
                    FeatureAuthorizationStore.revoke(scope, account: user.account.school_id)
                    refresh()
                }
            }
        )
    }

    private func refresh()
    {
        rememberedScopes = Set(FeatureAuthorizationScope.allCases.filter
        {
            FeatureAuthorizationStore.isAuthorized($0, account: user.account.school_id)
        })
    }

    private struct PendingAuthorization: Identifiable
    {
        let scope: FeatureAuthorizationScope
        let account: String
        var id: String { scope.id }
    }
}
