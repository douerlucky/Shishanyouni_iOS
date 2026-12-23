// 学校统一身份认证登录及验证码请求。

import Foundation

/// 只负责学校 CAS 登录校验和短信 MFA 流程。
class SchoolIdentityAPI
{
    private let loginClient: CASLoginClient

    init(sessionConfiguration: URLSessionConfiguration = .ephemeral)
    {
        loginClient = CASLoginClient(configuration: .init(
            loginURL: SchoolDirectAPI.casPortalLoginURL,
            logTag: "Login",
            cookiePolicy: .byName,
            sessionConfiguration: sessionConfiguration,
            loginPageUserAgent: CASUserAgent.chrome,
            loginFormUserAgent: CASUserAgent.chrome
        ))
    }

    /// 校验 CAS 账号密码；如服务端要求短信验证，会通过 `mfaCodeProvider` 弹出验证码输入。
    func bind(username: String, password: String, mfaCodeProvider: MFACodeProvider? = nil) async throws -> CASBindResult
    {
        loginClient.clearCookies()

        // ===== Step 1: GET 获取 Execution =====
        let execution: String
        switch try await loginClient.fetchLoginPage()
        {
        case .loginForm(let value):
            execution = value
        case .alreadyAuthenticated:
            // 旧实现只接受登录表单；已登录跳转无法解析 execution，保持同样错误。
            throw NSError(domain: "ExecutionNotFound", code: 404)
        }

        // ===== Step 2: 短信 MFA + POST 提交表单 =====
        let mfaState = try await loginClient.performMFAIfNeeded(
            username: username,
            password: password,
            mfaCodeProvider: mfaCodeProvider
        )

        switch try await loginClient.submitLogin(
            username: username,
            password: password,
            execution: execution,
            mfaState: mfaState
        )
        {
        case .rejected(let data):
            // CAS 失败时仍返回登录页（HTTP 200），不能直接判定为密码错误。
            return .failure(message: CASLoginFailure.message(from: data))
        case .redirect(let statusCode, _):
            // 302 表示登录成功
            if statusCode == 302 { return .success }
            return .failure(message: "未知错误，状态码: \(statusCode)")
        case .unexpectedStatus(let statusCode):
            return .failure(message: "未知错误，状态码: \(statusCode)")
        }
    }
}
