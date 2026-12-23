import Foundation

/// 全校课程直连查询的 CAS 会话入口（AC-11）。
///
/// `SchoolAcademicAPI` 按 `serviceURL + username` 复用 30 分钟 TTL 的 Cookie（auth-core），
/// 搜索与详情不再每次完整重登。这里只负责：
/// 1) 用账号状态拦截「没有学校密码」的误导性登录尝试；
/// 2) 业务响应是登录页时清掉缓存、强制重登并重试一次（TTL 内 Cookie 也可能已失效）。
enum CourseCASQuery
{
    static let serviceURL = SchoolDirectAPI.byjxytLoginServiceURL

    @MainActor
    static func validate(account: Account) throws
    {
        if account.school_id.isEmpty
        {
            throw AllCourseQueryError.apiError("请先在账号页面绑定\(SchoolServiceName.unifiedIdentity)账号。")
        }
        if account.requiresPasswordReentry || account.encryptedPasswordSchool.isEmpty
        {
            throw AllCourseQueryError.apiError(Account.passwordReentryGuidance)
        }
    }

    @MainActor
    static func run<T>(
        api: SchoolAcademicAPI,
        username: String,
        password: String,
        mfaCodeProvider: @escaping MFACodeProvider,
        perform: (String) async throws -> T
    ) async throws -> T
    {
        let cookie = try await api.loginAndGetCookie(
            username: username,
            rsaPassword: password,
            mfaCodeProvider: mfaCodeProvider
        )
        do
        {
            return try await perform(cookie)
        }
        catch AllCourseQueryError.sessionExpired
        {
            SchoolAcademicAPI.clearCachedCookie(username: username, serviceURL: serviceURL)
            let freshCookie = try await api.loginAndGetCookie(
                username: username,
                rsaPassword: password,
                mfaCodeProvider: mfaCodeProvider,
                forceRefresh: true
            )
            return try await perform(freshCookie)
        }
    }
}
