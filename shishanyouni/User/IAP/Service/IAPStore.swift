//
//  IAPStore.swift
//  shishanyouni
//
//  Created by Codex on 2026/4/29.
//

import Foundation
import StoreKit

@MainActor
final class IAPStore: ObservableObject
{
    static let shared = IAPStore()

    struct ProductCopy
    {
        let title: String
        let subtitle: String
        let accent: String
    }

    enum StatusTone
    {
        case info
        case success
        case error
    }

    /// 一条已验签且在有效期内的 StoreKit 权益。
    struct Entitlement: Equatable
    {
        let productID: String
        let expirationDate: Date
    }

    static let monthProductID = "com.shishanyouni.vip.month_vip"
    static let halfYearProductID = "com.shishanyouni.vip.six_month_vip"

    @Published private(set) var products: [Product] = []
    @Published private(set) var purchasedProductIDs: Set<String> = []
    @Published private(set) var activeProductID: String?
    @Published private(set) var activeExpirationDate: Date?
    @Published private(set) var isLoadingProducts = false
    @Published private(set) var productLoadError: String?
    @Published private(set) var storefrontCountryCode: String?
    @Published private(set) var isPurchasing = false
    @Published private(set) var statusMessage = "正在加载校园通行证商品..."
    @Published private(set) var statusTone: StatusTone = .info
    /// 每个商品当前的 introductory offer 试用资格；未加载前按「无资格」处理，不展示免费试用。
    @Published private(set) var introOfferEligibility: [String: Bool] = [:]

    private var previewSubscriptionOverride: Bool?

    private let productIDs = [
        IAPStore.monthProductID,
        IAPStore.halfYearProductID,
    ]
    private var updatesTask: Task<Void, Never>?
    private var expirationTask: Task<Void, Never>?
    private var didBootstrap = false
    private var activeProductLoadID: UUID?
    init(autoload: Bool = true)
    {
        guard autoload else { return }

        Task
        {
            await bootstrap()
        }
    }

    deinit
    {
        updatesTask?.cancel()
        expirationTask?.cancel()
    }

    func bootstrap() async
    {
        if updatesTask == nil { updatesTask = observeTransactionUpdates() }
        guard !didBootstrap else { return }
        didBootstrap = true
        // 两条 StoreKit 请求互不依赖；商品读取即使卡住，也能按时显示重试入口。
        async let entitlements: Void = refreshEntitlements()
        async let availableProducts: Void = loadProducts()
        _ = await (entitlements, availableProducts)
    }

    func loadProducts() async
    {
        guard !isLoadingProducts else { return }

        let loadID = UUID()
        activeProductLoadID = loadID
        isLoadingProducts = true
        productLoadError = nil
        storefrontCountryCode = nil
        let startedAt = Date()

        // StoreKit 偶尔不会及时返回；超时只切换页面状态，迟到的结果仍可正常更新。
        let timeoutTask = Task
        {
            try? await Task.sleep(nanoseconds: 15_000_000_000)
            guard !Task.isCancelled, activeProductLoadID == loadID, isLoadingProducts else { return }
            isLoadingProducts = false
            productLoadError = "连接 App Store 超时，请稍后重试。"
            setStatus(productLoadError ?? "", tone: .error)
            print("[StoreKit] product request timed out after 15s, storefront=\(storefrontCountryCode ?? "nil")")
        }
        defer { timeoutTask.cancel() }

        do
        {
            let storefront = await Storefront.current
            guard activeProductLoadID == loadID else { return }
            storefrontCountryCode = storefront?.countryCode

            let fetchedProducts = try await Product.products(for: productIDs)
            guard activeProductLoadID == loadID else { return }

            isLoadingProducts = false
            products = fetchedProducts.sorted
            { lhs, rhs in
                productOrder(for: lhs.id) < productOrder(for: rhs.id)
            }
            print("[StoreKit] elapsed=\(Date().timeIntervalSince(startedAt))s, storefront=\(storefront?.countryCode ?? "nil") (\(storefront?.id ?? "nil")), requested=\(productIDs), returned=\(products.map(\.id))")

            Task { [weak self] in
                await self?.loadIntroOfferEligibility(for: fetchedProducts, loadID: loadID)
            }

            if products.isEmpty
            {
                productLoadError = "App Store 当前未返回校园通行证商品，请确认“媒体与购买项目”的账户及商店地区后重试。"
                setStatus(productLoadError ?? "", tone: .error)
            }
            else
            {
                productLoadError = nil
                setStatus(hasActiveSubscription ? "已读取商品，并检测到当前有效的校园通行证权益。" : "已读取校园通行证商品。", tone: .success)
            }
        }
        catch
        {
            guard activeProductLoadID == loadID else { return }
            isLoadingProducts = false
            productLoadError = "商品加载失败：\(error.localizedDescription)"
            setStatus("商品加载失败：\(error.localizedDescription)", tone: .error)
            print("[StoreKit] elapsed=\(Date().timeIntervalSince(startedAt))s, storefront=\(storefrontCountryCode ?? "nil"), requested=\(productIDs), error=\(error)")
        }
    }

    private func setStatus(_ message: String, tone: StatusTone = .info)
    {
        statusMessage = message
        statusTone = tone
    }

    /// 只有 StoreKit 确认用户有资格、且 introductory offer 是免费试用时，才显示「免费试用」。
    private func loadIntroOfferEligibility(for products: [Product], loadID: UUID) async
    {
        var eligibility: [String: Bool] = [:]
        for product in products
        {
            guard let subscription = product.subscription,
                  let offer = subscription.introductoryOffer,
                  offer.paymentMode == .freeTrial else
            {
                eligibility[product.id] = false
                continue
            }
            eligibility[product.id] = await subscription.isEligibleForIntroOffer
        }
        guard !Task.isCancelled, activeProductLoadID == loadID else { return }
        introOfferEligibility = eligibility
    }

    func purchase(_ product: Product) async
    {
        isPurchasing = true
        setStatus("正在开通：\(title(for: product.id))")
        defer { isPurchasing = false }

        do
        {
            let result = try await product.purchase()

            switch result
            {
            case let .success(verificationResult):
                let transaction = try verify(verificationResult)
                setStatus("开通成功：\(title(for: transaction.productID))", tone: .success)
                await transaction.finish()
                await refreshEntitlements()
            case .pending:
                setStatus("订单正在等待系统确认，稍后会自动刷新。")
            case .userCancelled:
                setStatus("你取消了这次开通。")
            @unknown default:
                setStatus("出现了未知购买状态。", tone: .error)
            }
        }
        catch
        {
            setStatus("购买失败：\(error.localizedDescription)", tone: .error)
        }
    }

    func restorePurchases() async
    {
        do
        {
            try await AppStore.sync()
            await refreshEntitlements()
            setStatus(
                hasActiveSubscription ? "已同步购买记录" : "当前没有可同步的有效校园通行证权益。",
                tone: hasActiveSubscription ? .success : .info
            )
        }
        catch
        {
            setStatus("同步购买记录失败：\(error.localizedDescription)", tone: .error)
        }
    }

    func refreshEntitlements() async
    {
        var candidates: [(productID: String, expirationDate: Date?)] = []
        let now = Date()

        for await result in Transaction.currentEntitlements
        {
            guard case let .verified(transaction) = result else { continue }
            candidates.append((transaction.productID, transaction.expirationDate))
        }

        let activeEntitlements = Self.filterActiveEntitlements(
            candidates,
            now: now,
            validProductIDs: Set(productIDs)
        )
        let currentAccess = activeEntitlements.max { lhs, rhs in
            lhs.expirationDate < rhs.expirationDate
        }

        activeProductID = currentAccess?.productID
        activeExpirationDate = currentAccess?.expirationDate
        purchasedProductIDs = Set(activeEntitlements.map(\.productID))
        scheduleExpirationRefresh(after: currentAccess?.expirationDate)

        IAPWidgetSync.saveSubscriptionStatus(
            isActive: currentAccess != nil,
            productID: currentAccess?.productID,
            expiration: currentAccess?.expirationDate == .distantFuture ? nil : currentAccess?.expirationDate.timeIntervalSince1970
        )
    }

    /// 到期后在前台自动刷新一次，不等回到前台才失效（AC-10）。
    private func scheduleExpirationRefresh(after expirationDate: Date?)
    {
        expirationTask?.cancel()
        expirationTask = nil
        guard let expirationDate, expirationDate != .distantFuture else { return }
        let delay = expirationDate.timeIntervalSinceNow
        guard delay > 0 else { return }
        expirationTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000) + 100_000_000)
            guard !Task.isCancelled else { return }
            await self?.refreshEntitlements()
        }
    }

    var hasActiveSubscription: Bool
    {
        if let previewSubscriptionOverride { return previewSubscriptionOverride }
        return Self.isEntitlementActive(
            productID: activeProductID,
            expirationDate: activeExpirationDate,
            now: Date(),
            validProductIDs: Set(productIDs)
        )
    }

    func isPurchased(_ productID: String) -> Bool
    {
        hasActiveSubscription && activeProductID == productID
    }

    /// AC-10：只认白名单内的商品；未到期才有效。`expirationDate == nil` 视为永不过期。
    nonisolated static func filterActiveEntitlements(
        _ candidates: [(productID: String, expirationDate: Date?)],
        now: Date,
        validProductIDs: Set<String>
    ) -> [Entitlement]
    {
        candidates.compactMap { candidate in
            guard validProductIDs.contains(candidate.productID) else { return nil }
            let expiration = candidate.expirationDate ?? .distantFuture
            guard expiration > now else { return nil }
            return Entitlement(productID: candidate.productID, expirationDate: expiration)
        }
    }

    nonisolated static func isEntitlementActive(
        productID: String?,
        expirationDate: Date?,
        now: Date,
        validProductIDs: Set<String>
    ) -> Bool
    {
        guard let productID, validProductIDs.contains(productID), let expirationDate else { return false }
        return expirationDate > now
    }

    func title(for productID: String) -> String
    {
        switch productID
        {
        case IAPStore.monthProductID:
            return "校园通行证（1个月）"
        case IAPStore.halfYearProductID:
            return "校园通行证一学期（6个月）"
        default:
            return productID
        }
    }

    /// AC-3：试用与续费文案全部由 StoreKit 的 `displayPrice` / `introductoryOffer` 生成，不写死价格或天数。
    func copy(for product: Product) -> ProductCopy
    {
        let accent: String
        switch product.id
        {
        case IAPStore.monthProductID: accent = "month"
        case IAPStore.halfYearProductID: accent = "halfyear"
        default: accent = "default"
        }
        return ProductCopy(title: title(for: product.id), subtitle: offerSummary(for: product), accent: accent)
    }

    func isEligibleForIntroOffer(_ product: Product) -> Bool
    {
        guard let offer = product.subscription?.introductoryOffer,
              offer.paymentMode == .freeTrial else { return false }
        return introOfferEligibility[product.id] ?? false
    }

    func offerSummary(for product: Product) -> String
    {
        let price = "\(product.displayPrice) \(billingPeriodText(for: product))"
        if isEligibleForIntroOffer(product), let offer = product.subscription?.introductoryOffer
        {
            return "免费试用 \(periodText(for: offer.period))，之后 \(price)，可随时取消"
        }
        return "\(price)，可随时取消"
    }

    /// 当前是否有用户可用的免费试用；返回试用时长文案（如「7 天」），用于页面顶部说明。
    var eligibleTrialPeriodText: String?
    {
        for product in products where isEligibleForIntroOffer(product)
        {
            if let offer = product.subscription?.introductoryOffer
            {
                return periodText(for: offer.period)
            }
        }
        return nil
    }

    func periodText(for period: Product.SubscriptionPeriod) -> String
    {
        switch period.unit
        {
        case .day: return period.value == 1 ? "1 天" : "\(period.value) 天"
        case .week: return period.value == 1 ? "1 周" : "\(period.value) 周"
        case .month: return period.value == 1 ? "1 个月" : "\(period.value) 个月"
        case .year: return period.value == 1 ? "1 年" : "\(period.value) 年"
        @unknown default: return "\(period.value)"
        }
    }

    func billingPeriodText(for product: Product) -> String
    {
        guard let period = product.subscription?.subscriptionPeriod else { return "" }
        switch period.unit
        {
        case .day: return period.value == 1 ? "/ 天" : "/ \(period.value) 天"
        case .week: return period.value == 1 ? "/ 周" : "/ \(period.value) 周"
        case .month: return period.value == 1 ? "/ 月" : "/ \(period.value) 个月"
        case .year: return period.value == 1 ? "/ 年" : "/ \(period.value) 年"
        @unknown default: return ""
        }
    }

    private func observeTransactionUpdates() -> Task<Void, Never>
    {
        Task.detached(priority: .background)
        { [weak self] in
            for await result in Transaction.updates
            {
                guard case let .verified(transaction) = result else { continue }
                await transaction.finish()
                await self?.refreshEntitlements()
            }
        }
    }

    private func verify<T>(_ result: VerificationResult<T>) throws -> T
    {
        switch result
        {
        case let .verified(safe):
            return safe
        case .unverified:
            throw StoreError.failedVerification
        }
    }

    private func productOrder(for productID: String) -> Int
    {
        productIDs.firstIndex(of: productID) ?? .max
    }

}

extension IAPStore
{
    static func preview(hasActiveSubscription: Bool = false) -> IAPStore
    {
        let store = IAPStore(autoload: false)
        store.previewSubscriptionOverride = hasActiveSubscription
        return store
    }
}

extension IAPStore
{
    enum StoreError: LocalizedError
    {
        case failedVerification

        var errorDescription: String?
        {
            switch self
            {
            case .failedVerification:
                return "交易校验失败，系统拒绝了这次购买。"
            }
        }
    }
}
