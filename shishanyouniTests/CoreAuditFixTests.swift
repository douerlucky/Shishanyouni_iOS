import Foundation
import Security
import Testing
@testable import shishanyouni

// MARK: - 网络重试策略 / 总 deadline / 重试反馈

@MainActor
@Suite(.serialized)
struct CoreNetworkAuditTests
{
    @Test("默认策略只对只读 HTTP method 允许重试，非幂等 POST 默认 0 次")
    func retryPolicyDefaultsByHTTPMethod()
    {
        var get = URLRequest(url: URL(string: "https://example.invalid/list")!)
        get.httpMethod = "GET"
        var head = URLRequest(url: URL(string: "https://example.invalid/head")!)
        head.httpMethod = "HEAD"
        var post = URLRequest(url: URL(string: "https://example.invalid/submit")!)
        post.httpMethod = "POST"
        var put = URLRequest(url: URL(string: "https://example.invalid/item")!)
        put.httpMethod = "PUT"
        var delete = URLRequest(url: URL(string: "https://example.invalid/item")!)
        delete.httpMethod = "DELETE"

        #expect(RetryPolicy.defaultPolicy(for: get) == .readOnly)
        #expect(RetryPolicy.defaultPolicy(for: head).maxRetries == NetworkService.maxRetries)
        #expect(RetryPolicy.defaultPolicy(for: post) == .none)
        #expect(RetryPolicy.defaultPolicy(for: put).maxRetries == 0)
        #expect(RetryPolicy.defaultPolicy(for: delete).maxRetries == 0)
        #expect(RetryPolicy.none.maxRetries == 0)
        #expect(RetryPolicy.readOnly.maxRetries == 3)
    }

    @Test("总预算固定 45 秒、退避按 1/2/4 秒翻倍并带抖动上限")
    func retryBudgetAndBackoff()
    {
        #expect(NetworkService.defaultTimeout == 30)
        #expect(NetworkService.defaultTotalDeadline == 45)
        #expect(NetworkService.maxRetries == 3)
        #expect(RetryPolicy.readOnly.totalDeadline == 45)
        #expect(RetryPolicy.readOnly.baseDelay(forAttempt: 0) == 1)
        #expect(RetryPolicy.readOnly.baseDelay(forAttempt: 1) == 2)
        #expect(RetryPolicy.readOnly.baseDelay(forAttempt: 2) == 4)
        #expect(RetryPolicy.readOnly.maxJitter == 0.5)
        #expect(RetryPolicy.none.baseDelay(forAttempt: 5) == 0)
    }

    @Test("断网、取消与业务错误不会重试")
    func nonRetryableErrorsFailFast()
    {
        #expect(NetworkService.isRetryable(NSError(domain: NSURLErrorDomain, code: NSURLErrorTimedOut)))
        #expect(NetworkService.isRetryable(NSError(domain: NSURLErrorDomain, code: NSURLErrorNetworkConnectionLost)))
        #expect(!NetworkService.isRetryable(NSError(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet)))
        #expect(!NetworkService.isRetryable(NSError(domain: NSURLErrorDomain, code: NSURLErrorCancelled)))
        #expect(!NetworkService.isRetryable(NSError(domain: NSURLErrorDomain, code: NSURLErrorDataNotAllowed)))
        #expect(!NetworkService.isRetryable(NSError(domain: "FakeBusiness", code: NSURLErrorTimedOut)))
    }

    @Test("非幂等 POST 未显式 opt-in 时只发一次请求")
    func postDoesNotRetryByDefault() async
    {
        CoreAuditURLProtocol.reset(outcome: .failure(NSURLErrorTimedOut, 0))
        let session = makeSession()
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: URL(string: "https://submit.invalid/")!)
        request.httpMethod = "POST"

        do
        {
            _ = try await NetworkService.perform(with: session, request: request)
            Issue.record("模拟超时应抛出")
        }
        catch
        {
            #expect((error as NSError).code == NSURLErrorTimedOut)
        }
        #expect(CoreAuditURLProtocol.requestCount == 1)
    }

    @Test("只读 POST 接口显式传 .readOnly 才会重试")
    func readOnlyOptInRetriesPost() async
    {
        CoreAuditURLProtocol.reset(outcome: .failure(NSURLErrorTimedOut, 0))
        let session = makeSession()
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: URL(string: "https://query.invalid/")!)
        request.httpMethod = "POST"
        let policy = RetryPolicy(maxRetries: 2, baseDelay: 0, maxJitter: 0, totalDeadline: 5)

        do
        {
            _ = try await NetworkService.perform(with: session, request: request, retryPolicy: policy)
            Issue.record("模拟超时应抛出")
        }
        catch
        {
            #expect((error as NSError).code == NSURLErrorTimedOut)
        }
        #expect(CoreAuditURLProtocol.requestCount == 3)
    }

    @Test("明确断网时即使允许重试也只请求一次")
    func offlineFailsFast() async
    {
        CoreAuditURLProtocol.reset(outcome: .failure(NSURLErrorNotConnectedToInternet, 0))
        let session = makeSession()
        defer { session.invalidateAndCancel() }
        let policy = RetryPolicy(maxRetries: 3, baseDelay: 0, maxJitter: 0, totalDeadline: 5)

        do
        {
            _ = try await NetworkService.perform(
                with: session, request: URLRequest(url: URL(string: "https://offline.invalid/")!),
                retryPolicy: policy
            )
            Issue.record("断网应抛出")
        }
        catch
        {
            #expect((error as NSError).code == NSURLErrorNotConnectedToInternet)
        }
        #expect(CoreAuditURLProtocol.requestCount == 1)
    }

    @Test("总 deadline 封顶最坏耗时：慢超时不会跑到 127 秒")
    func totalDeadlineCapsSlowRetries() async
    {
        CoreAuditURLProtocol.reset(outcome: .failure(NSURLErrorTimedOut, 0.25))
        let session = makeSession()
        defer { session.invalidateAndCancel() }
        let policy = RetryPolicy(maxRetries: 3, baseDelay: 0, maxJitter: 0, totalDeadline: 0.4)
        let started = Date()

        do
        {
            _ = try await NetworkService.perform(
                with: session, request: URLRequest(url: URL(string: "https://deadline.invalid/")!),
                retryPolicy: policy
            )
            Issue.record("应该超时失败")
        }
        catch
        {
            #expect((error as NSError).code == NSURLErrorTimedOut)
        }

        let elapsed = Date().timeIntervalSince(started)
        #expect(elapsed < 1.5)
        #expect(CoreAuditURLProtocol.requestCount < 4)
    }

    @Test("任务取消会立即中止请求，且不会继续重试")
    func cancellationStopsRetries() async
    {
        CoreAuditURLProtocol.reset(outcome: .failure(NSURLErrorTimedOut, 2.0))
        let session = makeSession()
        defer { session.invalidateAndCancel() }
        let policy = RetryPolicy(maxRetries: 3, baseDelay: 0, maxJitter: 0, totalDeadline: 10)
        let request = URLRequest(url: URL(string: "https://cancel.invalid/")!)
        let started = Date()

        let task = Task {
            try await NetworkService.perform(with: session, request: request, retryPolicy: policy)
        }
        for _ in 0 ..< 100 where CoreAuditURLProtocol.requestCount == 0
        {
            try? await Task.sleep(for: .milliseconds(10))
        }
        #expect(CoreAuditURLProtocol.requestCount == 1)
        task.cancel()

        do
        {
            _ = try await task.value
            Issue.record("取消后应抛出")
        }
        catch
        {
            #expect(Date().timeIntervalSince(started) < 3.0)
        }
        #expect(CoreAuditURLProtocol.requestCount == 1)
    }

    @Test("成功响应原样返回 Data 和 HTTPURLResponse")
    func successPassesThrough() async throws
    {
        CoreAuditURLProtocol.reset(outcome: .success(Data("ok".utf8), 200, 0))
        let session = makeSession()
        defer { session.invalidateAndCancel() }

        let (data, response) = try await NetworkService.perform(
            with: session, request: URLRequest(url: URL(string: "https://success.invalid/")!),
            retryPolicy: .none
        )
        #expect(data == Data("ok".utf8))
        #expect((response as? HTTPURLResponse)?.statusCode == 200)
        #expect(CoreAuditURLProtocol.requestCount == 1)
    }

    @Test("重试中心聚合并发重试状态并优先展示重试次数最多的请求")
    func retryCenterAggregatesState()
    {
        let center = NetworkRetryCenter.shared
        center.reset()
        defer { center.reset() }
        let first = UUID()
        let second = UUID()

        center.beginRetry(token: first, attempt: 1, maxRetries: 3, delay: 1)
        #expect(center.isRetrying)
        #expect(center.message == "网络较差，正在第 1 次重试…")

        center.beginRetry(token: second, attempt: 2, maxRetries: 3, delay: 2)
        #expect(center.currentRetry?.attempt == 2)
        #expect(center.message == "网络较差，正在第 2 次重试…")

        center.endRetry(token: second)
        #expect(center.currentRetry?.attempt == 1)
        center.endRetry(token: first)
        #expect(!center.isRetrying)
        #expect(center.message == nil)
    }

    @Test("退避等待期间展示重试提示，结束后自动清除")
    func retryFeedbackAppearsDuringBackoff() async
    {
        let center = NetworkRetryCenter.shared
        center.reset()
        CoreAuditURLProtocol.reset(outcome: .failure(NSURLErrorTimedOut, 0))
        let session = makeSession()
        defer { session.invalidateAndCancel() }
        let policy = RetryPolicy(maxRetries: 1, baseDelay: 1.0, maxJitter: 0, totalDeadline: 5)
        let request = URLRequest(url: URL(string: "https://feedback.invalid/")!)

        let task = Task {
            try await NetworkService.perform(with: session, request: request, retryPolicy: policy)
        }
        for _ in 0 ..< 200 where !center.isRetrying
        {
            try? await Task.sleep(for: .milliseconds(10))
        }
        #expect(center.isRetrying)
        #expect(center.message == "网络较差，正在第 1 次重试…")

        do
        {
            _ = try await task.value
            Issue.record("模拟超时应抛出")
        }
        catch {}
        #expect(!center.isRetrying)
        #expect(center.message == nil)
    }

    private func makeSession() -> URLSession
    {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [CoreAuditURLProtocol.self]
        return URLSession(configuration: configuration)
    }
}

private enum CoreAuditURLProtocolOutcome
{
    case failure(Int, TimeInterval)
    case success(Data, Int, TimeInterval)
}

/// 完全离线的 URLProtocol：可以模拟立即失败、延迟失败、成功与超时。
private final class CoreAuditURLProtocol: URLProtocol, @unchecked Sendable
{
    private static let lock = NSLock()
    private static var outcome: CoreAuditURLProtocolOutcome = .failure(NSURLErrorTimedOut, 0)
    private static var count = 0

    static var requestCount: Int
    {
        lock.lock(); defer { lock.unlock() }
        return count
    }

    static func reset(outcome: CoreAuditURLProtocolOutcome)
    {
        lock.lock(); defer { lock.unlock() }
        self.outcome = outcome
        count = 0
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading()
    {
        Self.lock.lock()
        Self.count += 1
        let outcome = Self.outcome
        Self.lock.unlock()

        switch outcome
        {
        case let .failure(code, delay):
            if delay > 0 { Thread.sleep(forTimeInterval: delay) }
            client?.urlProtocol(self, didFailWithError: NSError(domain: NSURLErrorDomain, code: code))
        case let .success(data, statusCode, delay):
            if delay > 0 { Thread.sleep(forTimeInterval: delay) }
            guard let url = request.url,
                  let response = HTTPURLResponse(url: url, statusCode: statusCode, httpVersion: nil, headerFields: nil)
            else { return }
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    override func stopLoading() {}
}

// MARK: - Keychain 原子写与错误语义

@Suite(.serialized)
struct CoreKeychainAuditTests
{
    @Test("覆盖保存是原子更新：旧值可被新值替换，读取返回新值")
    func saveReadOverwriteRoundTrip() throws
    {
        guard keychainIsAvailable() else { return }
        let helper = makeHelper()
        let account = "account-roundtrip"
        defer { helper.delete(for: account) }

        try helper.savePassword("first-password", for: account)
        #expect(try helper.read(for: account) == "first-password")
        #expect(helper.get(for: account) == "first-password")

        try helper.savePassword("second-password", for: account)
        #expect(try helper.read(for: account) == "second-password")
        #expect(helper.get(for: account) == "second-password")
    }

    @Test("没保存过的账号 read 抛 notFound，get 仍返回 nil")
    func missingAccountThrowsNotFound()
    {
        guard keychainIsAvailable() else { return }
        let helper = makeHelper()
        #expect(throws: KeychainError.notFound) { try helper.read(for: "never-saved") }
        #expect(helper.get(for: "never-saved") == nil)
    }

    @Test("删除后 read 抛 notFound")
    func deleteThenReadThrowsNotFound() throws
    {
        guard keychainIsAvailable() else { return }
        let helper = makeHelper()
        let account = "account-delete"
        defer { helper.delete(for: account) }
        try helper.savePassword("to-delete", for: account)
        #expect(try helper.read(for: account) == "to-delete")

        helper.delete(for: account)
        #expect(throws: KeychainError.notFound) { try helper.read(for: account) }
    }

    @Test("兼容接口 save(...)->Bool 与 get 仍可用")
    func compatibilityWrappersStillWork()
    {
        guard keychainIsAvailable() else { return }
        let helper = makeHelper()
        let account = "account-compat"
        defer { helper.delete(for: account) }

        #expect(helper.save(password: "legacy-password", for: account))
        #expect(helper.get(for: account) == "legacy-password")
        #expect(helper.save(password: "updated", for: account))
        #expect(helper.get(for: account) == "updated")
    }

    @Test("读取旧 WhenUnlocked item 后会升级为 AfterFirstUnlock")
    func readUpgradesLegacyAccessibility() throws
    {
        guard keychainIsAvailable() else { return }
        let helper = makeHelper()
        let account = "account-accessibility"
        defer { helper.delete(for: account) }

        try helper.savePassword("legacy", for: account, accessible: .whenUnlockedThisDeviceOnly)
        #expect(accessibility(forService: helper.service, account: account) == (kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String))

        #expect(try helper.read(for: account) == "legacy")
        #expect(accessibility(forService: helper.service, account: account) == (kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String))
    }

    @Test("新保存默认使用 AfterFirstUnlockThisDeviceOnly")
    func newSaveDefaultsToBackgroundAccessible() throws
    {
        guard keychainIsAvailable() else { return }
        let helper = makeHelper()
        let account = "account-default-accessibility"
        defer { helper.delete(for: account) }

        try helper.savePassword("fresh", for: account)
        #expect(accessibility(forService: helper.service, account: account) == (kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String))
    }

    @Test("不同 service 命名空间互不干扰")
    func serviceNamespaceIsolation() throws
    {
        guard keychainIsAvailable() else { return }
        let helperA = makeHelper()
        let helperB = makeHelper()
        let account = "same-account"
        defer {
            helperA.delete(for: account)
            helperB.delete(for: account)
        }

        try helperA.savePassword("from-a", for: account)
        #expect(try helperA.read(for: account) == "from-a")
        #expect(throws: KeychainError.notFound) { try helperB.read(for: account) }
    }

    @Test("OSStatus 映射区分 notFound / interactionNotAllowed 与其他错误")
    func errorMappingIsDistinct()
    {
        #expect(KeychainError(status: errSecItemNotFound) == .notFound)
        #expect(KeychainError(status: errSecInteractionNotAllowed) == .interactionNotAllowed)
        #expect(KeychainError(status: errSecAuthFailed) == .osStatus(errSecAuthFailed))
        #expect(KeychainError.interactionNotAllowed.errorDescription?.contains("锁定") == true)
        #expect(KeychainError.notFound.errorDescription != nil)
        #expect(KeychainError.unexpectedData.errorDescription != nil)
        #expect(KeychainError.encodingFailed.errorDescription != nil)
        #expect(KeychainError.osStatus(-1).errorDescription?.contains("-1") == true)
    }

    /// 未签名/无钥匙串 entitlement 的模拟器测试宿主会返回 errSecMissingEntitlement；
    /// 这类环境限制下跳过依赖真实 Keychain 的用例（行为另由签名构建/真机验证）。
    private func keychainIsAvailable() -> Bool
    {
        let helper = makeHelper()
        let account = "availability-probe"
        defer { helper.delete(for: account) }
        do
        {
            try helper.savePassword("probe", for: account)
            return true
        }
        catch KeychainError.osStatus(let status) where status == errSecMissingEntitlement
        {
            return false
        }
        catch
        {
            return true
        }
    }

    private func makeHelper() -> KeychainHelper
    {
        KeychainHelper(service: "com.shishanyouni.tests.core-quality.\(UUID().uuidString)")
    }

    private func accessibility(forService service: String, account: String) -> String?
    {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let attributes = result as? [String: Any] else { return nil }
        return attributes[kSecAttrAccessible as String] as? String
    }
}

// MARK: - App / Widget 共享存储键一致性

@Suite(.serialized)
struct CoreSharedStorageKeyAuditTests
{
    @Test("App 与 Widget 同值的共享存储 key 保持一致")
    func sharedWidgetKeysStayInSync()
    {
        #expect(PreferenceKey.semesterStartDateTimestamp == WidgetAppGroup.Key.semesterStartTimestamp)
        #expect(PreferenceKey.scheduleBackgroundImageFilename == WidgetAppGroup.Key.backgroundImageFilename)
        #expect(PreferenceKey.backgroundImageOpacity == WidgetAppGroup.Key.backgroundOpacity)
        #expect(PreferenceKey.legacyCourses == WidgetAppGroup.Key.savedCourses)
    }
}

// MARK: - 隐私清单（PrivacyInfo.xcprivacy）

@Suite(.serialized)
struct CorePrivacyManifestAuditTests
{
    @Test("App bundle 的 PrivacyInfo.xcprivacy 声明 UserDefaults CA92.1")
    func appManifestDeclaresUserDefaults() throws
    {
        let url = try #require(Bundle.main.url(forResource: "PrivacyInfo", withExtension: "xcprivacy"))
        try assertUserDefaultsManifest(at: url)
    }

    @Test("Widget Extension 的 PrivacyInfo.xcprivacy 随 .appex 打包并声明 UserDefaults CA92.1")
    func widgetManifestDeclaresUserDefaults() throws
    {
        let plugins = try #require(Bundle.main.builtInPlugInsURL)
        let url = plugins.appendingPathComponent("ScheduleWidgetExtension.appex/PrivacyInfo.xcprivacy")
        #expect(FileManager.default.fileExists(atPath: url.path))
        try assertUserDefaultsManifest(at: url)
    }

    private func assertUserDefaultsManifest(at url: URL) throws
    {
        let data = try Data(contentsOf: url)
        let plist = try #require(
            try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        )
        #expect(plist["NSPrivacyTracking"] as? Bool == false)
        let accessedTypes = try #require(plist["NSPrivacyAccessedAPITypes"] as? [[String: Any]])
        let userDefaults = try #require(accessedTypes.first {
            $0["NSPrivacyAccessedAPIType"] as? String == "NSPrivacyAccessedAPICategoryUserDefaults"
        })
        #expect(userDefaults["NSPrivacyAccessedAPITypeReasons"] as? [String] == ["CA92.1"])
        // 当前代码只使用了 UserDefaults 这一类 required-reason API（未使用文件时间戳 / 磁盘空间 / 开机时间 / 键盘）。
        #expect(accessedTypes.count == 1)
    }
}

// MARK: - 裁剪几何（CQ-2 抽取的 ImageCropGeometry）

@Suite(.serialized)
struct CoreImageCropGeometryAuditTests
{
    @Test("iPhone 竖屏裁剪框按 9:19.5 居中且不出屏")
    func iphonePortraitCropFits()
    {
        let screen = CGSize(width: 393, height: 852)
        let rect = ImageCropGeometry.cropRect(for: screen)
        #expect(abs(rect.width - 353) < 0.01)
        #expect(abs(rect.height - 353 / ImageCropGeometry.targetRatio) < 0.01)
        #expect(rect.minX >= 20 - 0.01)
        #expect(rect.minY >= 20 - 0.01)
        #expect(rect.maxX <= screen.width - 20 + 0.01)
        #expect(rect.maxY <= screen.height - 20 + 0.01)
        #expect(abs(rect.midX - screen.width / 2) < 0.01)
        #expect(abs(rect.midY - screen.height / 2) < 0.01)
    }

    @Test("iPad 竖屏与横屏的裁剪框由高度约束，不再越出屏幕")
    func ipadCropStaysInsideScreen()
    {
        for screen in [CGSize(width: 834, height: 1194), CGSize(width: 1194, height: 834)]
        {
            let rect = ImageCropGeometry.cropRect(for: screen)
            #expect(rect.minX >= 0)
            #expect(rect.minY >= 0)
            #expect(rect.maxX <= screen.width)
            #expect(rect.maxY <= screen.height)
            #expect(abs(rect.width / rect.height - ImageCropGeometry.targetRatio) < 0.0001)
            // 旧实现按宽度推高度，iPad 竖屏会得到约 1720pt 高、比屏幕还高。
            #expect(rect.height <= screen.height - ImageCropGeometry.edgeMargin * 2 + 0.01)
            #expect(abs(rect.midX - screen.width / 2) < 0.01)
            #expect(abs(rect.midY - screen.height / 2) < 0.01)
        }
    }

    @Test("旋转后重新按新尺寸计算的裁剪框仍然合法")
    func rotationRecomputesValidCropRect()
    {
        let portrait = ImageCropGeometry.cropRect(for: CGSize(width: 393, height: 852))
        let landscape = ImageCropGeometry.cropRect(for: CGSize(width: 852, height: 393))
        #expect(portrait.width > landscape.width)
        #expect(landscape.height <= 393 - ImageCropGeometry.edgeMargin * 2 + 0.01)
        #expect(abs(landscape.midX - 426) < 0.01)
        #expect(abs(landscape.midY - 196.5) < 0.01)
    }

    @Test("最小缩放比例下图片仍能盖住裁剪框")
    func minScaleCoversCropRect()
    {
        let image = CGSize(width: 1000, height: 1000)
        let screen = CGSize(width: 393, height: 852)
        let crop = ImageCropGeometry.cropRect(for: screen)
        let scale = ImageCropGeometry.minScale(imageSize: image, screenSize: screen)
        let fill = ImageCropGeometry.fillScale(imageSize: image, screenSize: screen)

        #expect(abs(fill - 0.852) < 0.001)
        #expect(image.width * fill * scale >= crop.width - 0.01)
        #expect(image.height * fill * scale >= crop.height - 0.01)
    }

    @Test("偏移量会被 clamp 到合法范围，阻尼越界只超出 25%")
    func offsetClampingAndResistance()
    {
        let image = CGSize(width: 1000, height: 2000)
        let screen = CGSize(width: 393, height: 852)
        let limit = ImageCropGeometry.maxOffset(imageSize: image, screenSize: screen, currentScale: 1)
        #expect(limit.width > 0)
        #expect(limit.height > 0)

        let clamped = ImageCropGeometry.clampedOffset(
            CGSize(width: 99999, height: -99999), imageSize: image, screenSize: screen, currentScale: 1
        )
        #expect(clamped.width == limit.width)
        #expect(clamped.height == -limit.height)

        let resisted = ImageCropGeometry.resistedOffset(
            CGSize(width: limit.width + 100, height: 0), imageSize: image, screenSize: screen, currentScale: 1
        )
        #expect(abs(resisted.width - (limit.width + 25)) < 0.01)
        #expect(abs(resisted.height) < 0.01)
    }

    @Test("裁剪矩形换算到原图像素后不越界，且保持 9:19.5 比例")
    func cropRectInImagePixelsStaysInsideImage()
    {
        let image = CGSize(width: 1000, height: 2000)
        let screen = CGSize(width: 393, height: 852)
        let scale = ImageCropGeometry.minScale(imageSize: image, screenSize: screen)

        for currentScale in [scale, max(scale, 1), 2]
        {
            let offset = ImageCropGeometry.clampedOffset(
                CGSize(width: 99999, height: -99999), imageSize: image, screenSize: screen, currentScale: currentScale
            )
            let rect = ImageCropGeometry.cropRectInImagePixels(
                imageSize: image, screenSize: screen, scale: currentScale, offset: offset
            )
            #expect(rect.minX >= -0.01)
            #expect(rect.minY >= -0.01)
            #expect(rect.maxX <= image.width + 0.01)
            #expect(rect.maxY <= image.height + 0.01)
            #expect(abs(rect.width / rect.height - ImageCropGeometry.targetRatio) < 0.0001)
        }

        // 居中、未缩放时，像素矩形应覆盖图片中央区域（不是整张图）。
        let centered = ImageCropGeometry.cropRectInImagePixels(
            imageSize: image, screenSize: screen, scale: 1, offset: .zero
        )
        #expect(centered.minX > 0)
        #expect(centered.minY > 0)
        #expect(centered.maxX < image.width)
        #expect(centered.maxY < image.height)
    }
}

// MARK: - 电量后台任务：expiration / 只完成一次（CQ-1 的 ElectricityBGTaskRun）

@Suite(.serialized)
struct CoreElectricityBGTaskRunAuditTests
{
    @Test("正常 finish 只完成一次并只调度一次下一次")
    func finishCompletesExactlyOnce()
    {
        var completions: [Bool] = []
        var schedules = 0
        let run = ElectricityBGTaskRun(
            complete: { completions.append($0) },
            scheduleNext: { schedules += 1 }
        )

        run.finish(success: true)
        run.finish(success: false)
        run.expire()

        #expect(completions == [true])
        #expect(schedules == 1)
    }

    @Test("expire 会取消在飞任务、complete(false)，之后的 finish 不再回调")
    func expireCancelsInFlightTaskAndCompletesOnce() async
    {
        var completions: [Bool] = []
        var schedules = 0
        let run = ElectricityBGTaskRun(
            complete: { completions.append($0) },
            scheduleNext: { schedules += 1 }
        )
        let task = Task<Void, Never> {
            try? await Task.sleep(for: .seconds(60))
        }
        run.attach(task)

        run.expire()
        #expect(task.isCancelled)
        #expect(completions == [false])
        #expect(schedules == 1)

        run.finish(success: true)
        #expect(completions == [false])
        #expect(schedules == 1)
    }

    @Test("任务过期后才 attach 的在飞 Task 也会被立刻取消")
    func attachAfterExpireCancelsTask()
    {
        var completions: [Bool] = []
        var schedules = 0
        let run = ElectricityBGTaskRun(
            complete: { completions.append($0) },
            scheduleNext: { schedules += 1 }
        )
        run.expire()
        #expect(completions == [false])

        let task = Task<Void, Never> {
            try? await Task.sleep(for: .seconds(60))
        }
        run.attach(task)
        #expect(task.isCancelled)
    }
}