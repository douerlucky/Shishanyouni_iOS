import Foundation
import Testing
@testable import shishanyouni

@Suite("Life · 电费后台刷新（LF-12 / LF-13 / CQ-1）")
struct LifeElectricityBGTaskTests
{
    @Test("低余额 24h 冷却：余额继续变化不刷屏；满 24h 再提醒")
    func lowBalanceCooldown()
    {
        let suite = "LifeElectricityBGTaskTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)

        #expect(ElectricityLowBalancePolicy.shouldNotify(balance: 19, roomId: "r1", account: "a", now: t0, defaults: defaults))
        ElectricityLowBalancePolicy.markNotified(balance: 19, roomId: "r1", account: "a", now: t0, defaults: defaults)

        // 同房间、24h 内余额从 19 掉到 18.5：不再提醒
        #expect(!ElectricityLowBalancePolicy.shouldNotify(
            balance: 18.5, roomId: "r1", account: "a", now: t0.addingTimeInterval(2 * 3600), defaults: defaults
        ))
        #expect(!ElectricityLowBalancePolicy.shouldNotify(
            balance: 17.99, roomId: "r1", account: "a", now: t0.addingTimeInterval(23 * 3600), defaults: defaults
        ))

        // 满 24 小时：再提醒一次
        #expect(ElectricityLowBalancePolicy.shouldNotify(
            balance: 17.5, roomId: "r1", account: "a", now: t0.addingTimeInterval(24 * 3600), defaults: defaults
        ))
    }

    @Test("回充到阈值以上会重置状态，之后再次跌破会重新提醒")
    func rechargeResetsState()
    {
        let suite = "LifeElectricityBGTaskTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)

        ElectricityLowBalancePolicy.markNotified(balance: 10, roomId: "r1", account: "a", now: t0, defaults: defaults)
        #expect(!ElectricityLowBalancePolicy.shouldNotify(
            balance: 10, roomId: "r1", account: "a", now: t0.addingTimeInterval(3600), defaults: defaults
        ))

        #expect(!ElectricityLowBalancePolicy.shouldNotify(
            balance: 20, roomId: "r1", account: "a", now: t0.addingTimeInterval(7200), defaults: defaults
        ))
        #expect(ElectricityLowBalancePolicy.load(for: "a", defaults: defaults) == nil)

        #expect(ElectricityLowBalancePolicy.shouldNotify(
            balance: 19.5, roomId: "r1", account: "a", now: t0.addingTimeInterval(3 * 3600), defaults: defaults
        ))
    }

    @Test("换房间 / 换账号不会沿用旧提醒状态（不会漏报）")
    func roomAndAccountScope()
    {
        let suite = "LifeElectricityBGTaskTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        ElectricityLowBalancePolicy.markNotified(balance: 10, roomId: "r1", account: "a", now: t0, defaults: defaults)

        #expect(ElectricityLowBalancePolicy.shouldNotify(
            balance: 10, roomId: "r2", account: "a", now: t0.addingTimeInterval(3600), defaults: defaults
        ))
        #expect(ElectricityLowBalancePolicy.shouldNotify(
            balance: 10, roomId: "r1", account: "b", now: t0.addingTimeInterval(3600), defaults: defaults
        ))
        #expect(!ElectricityLowBalancePolicy.shouldNotify(
            balance: 10, roomId: "r1", account: "a", now: t0.addingTimeInterval(3600), defaults: defaults
        ))
    }

    @Test("expire：取消在飞任务、只 complete 一次（success=false）、只调度一次")
    func expireCompletesOnceAndCancels() async
    {
        var completions: [Bool] = []
        var schedules = 0
        let run = ElectricityBGTaskRun(
            complete: { completions.append($0) },
            scheduleNext: { schedules += 1 }
        )
        let task = Task { do { try await Task.sleep(nanoseconds: 30_000_000_000) } catch {} }
        run.attach(task)

        run.expire()
        #expect(task.isCancelled)
        // 过期之后正常完成才到 / 再次过期：都不能再 complete 或 schedule。
        run.finish(success: true)
        run.expire()
        await task.value

        #expect(completions == [false])
        #expect(schedules == 1)
    }

    @Test("正常 finish 只 complete 一次；之后的 expire 是 no-op")
    func finishCompletesOnce()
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

    @Test("错误路径按 success=false 交还任务")
    func failureFinishesFalse()
    {
        var completions: [Bool] = []
        let run = ElectricityBGTaskRun(complete: { completions.append($0) }, scheduleNext: {})
        run.finish(success: false)
        #expect(completions == [false])
    }

    @Test("expire 之后才 attach 的任务会立刻被取消")
    func attachAfterExpireCancelsTask() async
    {
        var completions: [Bool] = []
        let run = ElectricityBGTaskRun(complete: { completions.append($0) }, scheduleNext: {})
        run.expire()
        let task = Task { do { try await Task.sleep(nanoseconds: 30_000_000_000) } catch {} }
        run.attach(task)
        #expect(task.isCancelled)
        await task.value
        #expect(completions == [false])
    }
}