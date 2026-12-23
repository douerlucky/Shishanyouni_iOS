import Foundation
import Testing
@testable import shishanyouni

/// AC-1 / AC-2 的状态机回归：busy 由 catalogRequestID 推导、登录 single-flight、MFA 不覆盖 continuation。
@MainActor
struct ChooseCourseModelTests
{
    private final class LoginCounter
    {
        var value = 0
    }

    private struct LoginBoom: Error {}

    // MARK: - AC-1

    @Test("AC-1：目录失效后读取教学班的 busy 自动复位；旧会话不能清除新请求的 busy")
    func invalidatingCatalogResetsPreparingBusy()
    {
        let model = ChooseCourseModel()
        let oldSession = model.currentCourseSession
        model.beginPreparingSelection()
        #expect(model.isPreparingSelection)
        #expect(model.loadingOverlayMessage == "正在读取教学班…")

        model.invalidateCatalog()
        #expect(!model.isPreparingSelection)
        #expect(model.loadingOverlayMessage == "正在加载课程…")
        #expect(!model.isCurrentCourseSession(oldSession))

        // 新目录又重新进入“读取教学班”；旧会话的守卫仍为 false，旧任务回来也清不掉这个 busy。
        model.beginPreparingSelection()
        #expect(model.isPreparingSelection)
        #expect(!model.isCurrentCourseSession(oldSession))
        model.finishPreparingSelection()
        #expect(!model.isPreparingSelection)
    }

    @Test("AC-1：切换账号后旧的 catalogRequestID 会话失效、目录 busy 不残留")
    func accountChangeInvalidatesCatalogSession()
    {
        let model = ChooseCourseModel()
        let oldSession = model.currentCourseSession
        model.beginPreparingSelection()
        #expect(model.isPreparingSelection)

        // 只验证账号语义；不调用网络（loginRunner 故意抛错把后台目录刷新快速结束）。
        model.loginRunner = { _, _, _ in throw LoginBoom() }
        let changed = model.accountDidChange(schoolID: "202399999", encryptedPasswordSchool: "pw")
        #expect(changed)
        #expect(model.accountIdentifier == "202399999")
        #expect(!model.isCurrentCourseSession(oldSession))
        #expect(!model.isPreparingSelection)
    }

    // MARK: - AC-2

    @Test("AC-2：并发的 MFA 请求共享同一次输入，后到的请求不会覆盖前一个 continuation")
    func concurrentMFAPromptsShareOneCode() async
    {
        let model = ChooseCourseModel()
        let first = Task { await model.requestMFACode(maskedPhone: "138****0000") }
        for _ in 0 ..< 1_000 where !model.showMFASheet
        {
            await Task.yield()
        }
        #expect(model.showMFASheet)
        #expect(model.mfaMaskedPhone == "138****0000")

        let second = Task { await model.requestMFACode(maskedPhone: "138****0000") }
        await Task.yield()
        await Task.yield()

        model.resolveMFACode(" 123456 ")
        let firstCode = await first.value
        let secondCode = await second.value
        #expect(firstCode == "123456")
        #expect(secondCode == "123456")
        #expect(!model.showMFASheet)

        // 第一次完成后，新的 MFA 请求又能重新弹一次 Sheet。
        let third = Task { await model.requestMFACode(maskedPhone: "139****0000") }
        for _ in 0 ..< 1_000 where !model.showMFASheet
        {
            await Task.yield()
        }
        #expect(model.showMFASheet)
        #expect(model.mfaMaskedPhone == "139****0000")
        model.resolveMFACode(nil)
        #expect(await third.value == nil)
    }

    @Test("AC-2：并发登录 single-flight，只调用一次登录实现并共享同一个 cookie")
    func loginIsSingleFlight() async throws
    {
        let model = ChooseCourseModel()
        let counter = LoginCounter()
        model.loginRunner = { _, _, _ in
            counter.value += 1
            try await Task.sleep(nanoseconds: 60_000_000)
            return "cookie-1"
        }

        async let first = model.loginForCourseSelection()
        async let second = model.loginForCourseSelection()
        let firstCookie = try await first
        let secondCookie = try await second
        #expect(firstCookie == "cookie-1")
        #expect(secondCookie == "cookie-1")
        #expect(counter.value == 1)

        // 完成后 single-flight 会释放：下一次登录重新调用登录实现。
        model.loginRunner = { _, _, _ in
            counter.value += 1
            return "cookie-2"
        }
        let again = try await model.loginForCourseSelection()
        #expect(again == "cookie-2")
        #expect(counter.value == 2)
    }

    @Test("AC-2：登录失败会释放 single-flight，下一次可以重新登录")
    func failedLoginReleasesSingleFlight() async
    {
        let model = ChooseCourseModel()
        model.loginRunner = { _, _, _ in throw LoginBoom() }

        var didThrow = false
        do
        {
            _ = try await model.loginForCourseSelection()
        }
        catch is LoginBoom
        {
            didThrow = true
        }
        catch
        {
            didThrow = false
        }
        #expect(didThrow)

        model.loginRunner = { _, _, _ in "cookie-after-failure" }
        let cookie = try? await model.loginForCourseSelection()
        #expect(cookie == "cookie-after-failure")
    }
}
