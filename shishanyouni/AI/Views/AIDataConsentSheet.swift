import SwiftUI

// MARK: - 数据范围与首次发送确认

/// 首次发送前的确认 sheet，也用于查看数据范围 / 撤回同意。
struct AIDataConsentSheet: View
{
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var user: User

    /// true：首次发送前的确认；false：查看数据范围 / 撤回同意。
    let isConsentRequest: Bool
    var onAgree: (() -> Void)?
    var onCancel: (() -> Void)?

    @State private var didRevoke = false

    init(isConsentRequest: Bool = false, onAgree: (() -> Void)? = nil, onCancel: (() -> Void)? = nil)
    {
        self.isConsentRequest = isConsentRequest
        self.onAgree = onAgree
        self.onCancel = onCancel
    }

    private var consented: Bool
    {
        AIUsageConsent.hasConsented(account: user.account.school_id)
    }

    var body: some View
    {
        NavigationStack
        {
            ScrollView
            {
                VStack(alignment: .leading, spacing: 16)
                {
                    Text(isConsentRequest ? "使用智学助手前，请确认要发送的数据范围" : "智学助手会发送哪些数据")
                        .font(.headline)

                    Text("你当前选择的功能会通过 HTTPS 把下列内容发送给第三方大模型服务 \(AIDataConsentText.recipient) 用于生成分析：")
                        .font(.subheadline)
                        .foregroundColor(.secondary)

                    VStack(alignment: .leading, spacing: 12)
                    {
                        ForEach(AIDataConsentText.items)
                        { item in
                            VStack(alignment: .leading, spacing: 4)
                            {
                                Text(item.id).font(.subheadline.bold())
                                Text(item.detail)
                                    .font(.footnote)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 14)
                            .fill(Color(uiColor: .secondarySystemGroupedBackground))
                    )

                    Text(AIDataConsentText.notSent)
                        .font(.footnote)
                    Text(AIDataConsentText.hint)
                        .font(.footnote)
                        .foregroundColor(.secondary)

                    if !isConsentRequest
                    {
                        Divider()
                        if consented
                        {
                            Text("已同意发送上述数据。")
                                .font(.footnote)
                                .foregroundColor(.green)
                            Button("撤回数据发送同意", role: .destructive)
                            {
                                AIUsageConsent.revoke(account: user.account.school_id)
                                didRevoke = true
                            }
                            .font(.subheadline)
                        }
                        else
                        {
                            Text("尚未同意发送数据；首次使用时会先征求你的同意。")
                                .font(.footnote)
                                .foregroundColor(.secondary)
                        }
                    }
                }
                .padding()
            }
            .navigationTitle(isConsentRequest ? "发送前确认" : "数据范围与隐私")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar
            {
                ToolbarItem(placement: .cancellationAction)
                {
                    Button(isConsentRequest ? "取消" : "关闭")
                    {
                        onCancel?()
                        dismiss()
                    }
                }
                if isConsentRequest
                {
                    ToolbarItem(placement: .confirmationAction)
                    {
                        Button("同意并继续")
                        {
                            onAgree?()
                        }
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
