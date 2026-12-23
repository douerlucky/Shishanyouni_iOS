import Foundation

/// 课表 Widget 的 timeline 规划（纯 Foundation，主 App 与 Widget 共用、可单测）。
///
/// 旧实现只排 now..+150 分钟 6 个等距 entry 并 `.atEnd`，没有把订阅到期纳入：
/// 到期后 entry 里固定的 `isCampusPassActive` 仍是 true，课表会继续显示最多 2.5 小时。
enum ScheduleWidgetTimeline
{
    static let step: TimeInterval = 30 * 60
    static let entryCount = 6

    /// 本次时间线的 entry 时间点：now 起每 30 分钟一个（共 6 个）。
    /// 订阅到期时刻若落在窗口内，会额外插入一个 entry，让到期那一刻就有锁定态 entry。
    static func entryDates(now: Date, subscriptionExpiration: Date?) -> [Date]
    {
        var dates = (0 ..< entryCount).map { now.addingTimeInterval(Double($0) * step) }
        if let expiration = subscriptionExpiration,
           expiration > now,
           expiration < (dates.last ?? now)
        {
            dates.append(expiration)
            dates.sort()
        }
        return dates
    }

    /// 本次 timeline 的下一次刷新时间。没有订阅到期时沿用 `.atEnd` 的语义（窗口末尾）；
    /// 到期时间更早时在到期点请求刷新，届时 `buildEntry(at:)` 会读到 `isActive == false`。
    static func reloadDate(now: Date, entryDates: [Date], subscriptionExpiration: Date?) -> Date
    {
        let last = entryDates.last ?? now
        guard let expiration = subscriptionExpiration, expiration > now else { return last }
        return min(last, expiration)
    }
}
