import SwiftUI

/// 学校直连查询和成绩组成共用同一套登录及短信验证。每张页面独立持有，关闭时结束验证。
@MainActor
final class AcademicLogin: ObservableObject
{
    @Published var showCode = false
    @Published var code = ""
    var sendCode: (() async -> String?)?
    private(set) var maskedPhone = ""
    private var continuation: CheckedContinuation<String?, Never>?

    /// `requiresPasswordReentry` 由调用方按账号状态传入：已绑定但本次启动没有学校密码时，
    /// 不再误导为「请先绑定统一身份认证账号」。
    func login(_ kind: AcademicQueryKind, username: String, password: String,
               requiresPasswordReentry: Bool = false) async throws -> String
    {
        try Task.checkCancellation()
        guard !password.isEmpty else {
            throw ShishanyouniV3Error.business(requiresPasswordReentry
                ? Account.passwordReentryGuidance
                : "请先绑定\(SchoolServiceName.unifiedIdentity)账号。")
        }
        let api = kind == .exam
            ? SchoolAcademicAPI()
            : SchoolAcademicAPI(serviceURL: SchoolDirectAPI.jwglLoginServiceURL, followServiceRedirects: true)
        return try await api.loginAndGetCookie(username: username, rsaPassword: password, mfaCodeProvider: requestMFA)
    }

    private func requestMFA(_ phone: String?) async -> String?
    {
        guard !Task.isCancelled, continuation == nil else { return nil }
        maskedPhone = phone ?? ""
        code = ""
        sendCode = MFACodeContext.activeSendCodeAction
        return await withCheckedContinuation {
            continuation = $0
            showCode = true
        }
    }

    func finishMFA(_ result: String?)
    {
        showCode = false
        continuation?.resume(returning: result)
        continuation = nil
        sendCode = nil
    }
}

struct AcademicLoginSheet: View
{
    @ObservedObject var login: AcademicLogin

    var body: some View
    {
        MFACodeInputSheet(
            maskedPhone: login.maskedPhone, code: $login.code, onSendCode: $login.sendCode,
            onCancel: { login.finishMFA(nil) },
            onConfirm: { login.finishMFA(login.code.trimmingCharacters(in: .whitespacesAndNewlines)) }
        )
    }
}
