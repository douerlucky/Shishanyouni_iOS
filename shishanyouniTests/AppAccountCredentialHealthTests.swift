import Foundation
import Testing
@testable import shishanyouni

/// AC-6：凭据健康状态判定。
struct AppAccountCredentialHealthTests
{
    @Test("关闭记住密码后重启：有绑定记录但没有密码 → 需重新输入密码")
    func passwordReentry()
    {
        let health = Account.credentialHealth(
            schoolID: "2023000000",
            hasSchoolPassword: false,
            hasV3Credential: false,
            isCASBound: true,
            isShishanyouniBound: false
        )
        #expect(health == .passwordReentryRequired)
    }

    @Test("有学校密码算可用；只有 V3 凭据时仍提示重新输入学校密码")
    func ready()
    {
        #expect(Account.credentialHealth(
            schoolID: "2023000000",
            hasSchoolPassword: true,
            hasV3Credential: false,
            isCASBound: true,
            isShishanyouniBound: false
        ) == .ready)
        #expect(Account.credentialHealth(
            schoolID: "2023000000",
            hasSchoolPassword: false,
            hasV3Credential: true,
            isCASBound: true,
            isShishanyouniBound: true
        ) == .passwordReentryRequired)
        #expect(Account.credentialHealth(
            schoolID: "2023000000",
            hasSchoolPassword: false,
            hasV3Credential: true,
            isCASBound: false,
            isShishanyouniBound: true
        ) == .passwordReentryRequired)
    }

    @Test("未绑定学号或没有绑定记录时不算已绑定")
    func unbound()
    {
        #expect(Account.credentialHealth(
            schoolID: "",
            hasSchoolPassword: false,
            hasV3Credential: false,
            isCASBound: false,
            isShishanyouniBound: false
        ) == .unbound)
        #expect(Account.credentialHealth(
            schoolID: "2023000000",
            hasSchoolPassword: false,
            hasV3Credential: false,
            isCASBound: false,
            isShishanyouniBound: false
        ) == .unbound)
    }

    @Test("统一引导文案明确指向账号设置重新输入密码")
    func guidanceText()
    {
        #expect(Account.passwordReentryGuidance.contains("重新输入密码"))
        #expect(Account.passwordReentryGuidance.contains("账号设置"))
    }
}