import Foundation
import Testing
@testable import shishanyouni

/// AC-10：权益筛选与到期判断的纯函数单测。
@MainActor
struct AppAccountIAPEntitlementTests
{
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let validIDs: Set<String> = [IAPStore.monthProductID, IAPStore.halfYearProductID]

    @Test("到期时刻即失效：expirationDate <= now 不再算有效")
    func expiredEntitlementIsFiltered()
    {
        let candidates: [(productID: String, expirationDate: Date?)] = [
            (IAPStore.monthProductID, now.addingTimeInterval(-1)),
            (IAPStore.halfYearProductID, now),
        ]
        #expect(IAPStore.filterActiveEntitlements(candidates, now: now, validProductIDs: validIDs).isEmpty)
    }

    @Test("未过期且在白名单内的权益保留，并取到期最晚的一条作为当前权益")
    func activeEntitlementSelection() throws
    {
        let candidates: [(productID: String, expirationDate: Date?)] = [
            (IAPStore.monthProductID, now.addingTimeInterval(3600)),
            (IAPStore.halfYearProductID, now.addingTimeInterval(86400)),
        ]
        let active = IAPStore.filterActiveEntitlements(candidates, now: now, validProductIDs: validIDs)
        #expect(active.count == 2)
        let current = try #require(active.max { $0.expirationDate < $1.expirationDate })
        #expect(current.productID == IAPStore.halfYearProductID)
        #expect(current.expirationDate == now.addingTimeInterval(86400))
    }

    @Test("白名单之外的商品即使未过期也不算有效权益")
    func unknownProductIsFiltered()
    {
        let candidates: [(productID: String, expirationDate: Date?)] = [
            ("com.example.other", now.addingTimeInterval(3600)),
        ]
        #expect(IAPStore.filterActiveEntitlements(candidates, now: now, validProductIDs: validIDs).isEmpty)
    }

    @Test("hasActiveSubscription 边界：必须同时有白名单商品与未来到期时间")
    func activeBoundary()
    {
        #expect(IAPStore.isEntitlementActive(
            productID: IAPStore.monthProductID,
            expirationDate: now.addingTimeInterval(1),
            now: now,
            validProductIDs: validIDs
        ))
        #expect(!IAPStore.isEntitlementActive(
            productID: IAPStore.monthProductID,
            expirationDate: now,
            now: now,
            validProductIDs: validIDs
        ))
        #expect(!IAPStore.isEntitlementActive(
            productID: nil,
            expirationDate: now.addingTimeInterval(1),
            now: now,
            validProductIDs: validIDs
        ))
        #expect(!IAPStore.isEntitlementActive(
            productID: IAPStore.monthProductID,
            expirationDate: nil,
            now: now,
            validProductIDs: validIDs
        ))
    }

    @Test("永久权益（expirationDate == nil）视为未过期，但须在白名单内")
    func lifetimeEntitlement()
    {
        let candidates: [(productID: String, expirationDate: Date?)] = [
            (IAPStore.monthProductID, nil),
        ]
        let active = IAPStore.filterActiveEntitlements(candidates, now: now, validProductIDs: validIDs)
        #expect(active.count == 1)
        #expect(active[0].expirationDate == .distantFuture)
    }

    @Test("商品标题不再携带写死的试用天数或价格")
    func titleHasNoHardcodedPrice()
    {
        let month = IAPStore.preview().title(for: IAPStore.monthProductID)
        let half = IAPStore.preview().title(for: IAPStore.halfYearProductID)
        #expect(month.contains("1个月"))
        #expect(half.contains("6个月"))
        #expect(!month.contains("免费试用"))
        #expect(!half.contains("¥"))
    }
}
