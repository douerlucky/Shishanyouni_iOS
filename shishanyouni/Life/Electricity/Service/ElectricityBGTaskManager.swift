import Foundation
import BackgroundTasks
import UserNotifications

/// 低余额提醒策略（LF-12）：不再「余额一变就提醒」，而是：
/// - 低于阈值首次提醒；
/// - 同一房间 24 小时冷却，避免每 2 小时刷屏；
/// - 余额回到阈值以上即重置，回充后再降下来会重新提醒；
/// - 状态按账号存，并校验房间，换绑后不会用旧账号 / 旧房间的状态漏报。
enum ElectricityLowBalancePolicy
{
    static let threshold: Double = 20
    static let cooldown: TimeInterval = 24 * 60 * 60

    struct State: Codable, Equatable
    {
        var lastNotifiedAt: Date
        var roomId: String
        var balance: Double
    }

    static func stateKey(for account: String) -> String
    {
        "electricity_low_balance_state.\(account)"
    }

    static func load(for account: String, defaults: UserDefaults = .standard) -> State?
    {
        guard let data = defaults.data(forKey: stateKey(for: account)) else { return nil }
        return try? JSONDecoder().decode(State.self, from: data)
    }

    static func save(_ state: State?, for account: String, defaults: UserDefaults = .standard)
    {
        let key = stateKey(for: account)
        if let state, let data = try? JSONEncoder().encode(state)
        {
            defaults.set(data, forKey: key)
        }
        else
        {
            defaults.removeObject(forKey: key)
        }
    }

    /// 只判断「这一次要不要发」：余额回到阈值以上会顺手清掉状态（回充重置）。
    static func shouldNotify(balance: Double, roomId: String, account: String,
                             now: Date = Date(), defaults: UserDefaults = .standard) -> Bool
    {
        guard balance < threshold else
        {
            // 回充 / 余额回到阈值以上：下一次再降到阈值以下时应重新提醒。
            save(nil, for: account, defaults: defaults)
            return false
        }
        guard let state = load(for: account, defaults: defaults) else { return true }
        if state.roomId != roomId { return true }
        return now.timeIntervalSince(state.lastNotifiedAt) >= cooldown
    }

    static func markNotified(balance: Double, roomId: String, account: String,
                             now: Date = Date(), defaults: UserDefaults = .standard)
    {
        save(State(lastNotifiedAt: now, roomId: roomId, balance: balance), for: account, defaults: defaults)
    }
}

/// 一次后台刷新任务的「只结束一次」护栏：`expirationHandler` 与正常完成可能同时到达，
/// 旧实现里两处都会 `setTaskCompleted`，还可能都 `scheduleNext`（LF-13 / CQ-1）。
final class ElectricityBGTaskRun
{
    private let lock = NSLock()
    private let complete: (Bool) -> Void
    private let scheduleNext: () -> Void
    private var isFinished = false
    private var workTask: Task<Void, Never>?

    init(complete: @escaping (Bool) -> Void, scheduleNext: @escaping () -> Void)
    {
        self.complete = complete
        self.scheduleNext = scheduleNext
    }

    /// 绑定在飞的刷新 Task；若任务已因过期结束，则立刻取消它。
    func attach(_ task: Task<Void, Never>)
    {
        lock.lock()
        workTask = task
        let finished = isFinished
        lock.unlock()
        if finished { task.cancel() }
    }

    /// 正常结束：success 表示是否在预算内完成了一次有效刷新。
    func finish(success: Bool)
    {
        guard claim() else { return }
        complete(success)
        scheduleNext()
    }

    /// 系统即将收回后台时间：取消在飞请求并交还任务（success: false），不能再等网络返回。
    func expire()
    {
        guard claim() else { return }
        let task = currentWorkTask()
        task?.cancel()
        complete(false)
        scheduleNext()
    }

    private func claim() -> Bool
    {
        lock.lock()
        defer { lock.unlock() }
        guard !isFinished else { return false }
        isFinished = true
        return true
    }

    private func currentWorkTask() -> Task<Void, Never>?
    {
        lock.lock()
        defer { lock.unlock() }
        return workTask
    }
}

final class ElectricityBGTaskManager
{
    static let taskID = "cn.edu.hzau.shishanyouni.electricityCheck"
    static let shared = ElectricityBGTaskManager()

    private init() {}

    func register()
    {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.taskID, using: nil)
        { task in
            // 系统理论上会传入注册类型；不匹配时安全结束，避免后台任务崩溃。
            guard let refreshTask = task as? BGAppRefreshTask else
            {
                task.setTaskCompleted(success: false)
                return
            }
            self.handleRefresh(refreshTask)
        }
    }

    func scheduleNext()
    {
        let request = BGAppRefreshTaskRequest(identifier: Self.taskID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 2 * 60 * 60)
        do
        {
            try BGTaskScheduler.shared.submit(request)
            print("✅ [电量] 后台任务已调度，2小时后执行")
        }
        catch
        {
            print("⚠️ [电量] 后台任务调度失败: \(error)")
        }
    }

    private func handleRefresh(_ task: BGAppRefreshTask)
    {
        let run = ElectricityBGTaskRun(
            complete: { success in task.setTaskCompleted(success: success) },
            scheduleNext: { [weak self] in self?.scheduleNext() }
        )

        task.expirationHandler = {
            print("⏰ [电量] 后台任务超时，取消在飞请求")
            run.expire()
        }

        let defaults = UserDefaults.standard
        let username = defaults.string(forKey: PreferenceKey.savedUsername) ?? ""
        let binding = ElectricityRoomBindingStore.binding(for: username, defaults: defaults)

        guard !username.isEmpty, binding.isBound else
        {
            print("ℹ️ [电量] 无账号或未绑定房间，跳过后台刷新")
            run.finish(success: true)
            return
        }

        let password: String
        do
        {
            password = try KeychainHelper.shared.read(for: username)
        }
        catch KeychainError.notFound
        {
            // 「记住密码」没开：没有可用的学校密码，无法后台登录（电费页已提示）。
            print("ℹ️ [电量] 未保存学校密码（记住密码未开启），跳过后台刷新")
            run.finish(success: true)
            return
        }
        catch KeychainError.interactionNotAllowed
        {
            // 锁屏 / 首次解锁前读不到：不是「没有保存」，不能当作成功跳过。
            print("⚠️ [电量] 设备锁定，暂时读不到学校密码，跳过后台刷新")
            run.finish(success: false)
            return
        }
        catch
        {
            print("⚠️ [电量] 读取学校密码失败: \(error)")
            run.finish(success: false)
            return
        }

        guard let encryptedPassword = encryptSchoolPassword(password: password) else
        {
            print("⚠️ [电量] 学校密码加密失败")
            run.finish(success: false)
            return
        }

        let account = username
        let roomId = binding.roomID
        let roomName = binding.roomName

        let work = Task { [weak self] in
            var success = false
            do
            {
                let query = ElectricityAPI()
                let token = try await query.loginAndGetToken(username: account, rsaPassword: encryptedPassword)
                let records = try await query.fetchElectricityAccount(token: token, roomId: roomId)
                if let record = records.first(where: { $0.roomId == roomId })
                {
                    await self?.handleBalance(record: record, account: account, roomId: roomId, roomName: roomName)
                }
                success = true
            }
            catch
            {
                print("⚠️ [电量] 后台查询失败: \(error)")
                success = false
            }
            run.finish(success: success)
        }
        run.attach(work)
    }

    private func handleBalance(record: ElectricityRecord, account: String, roomId: String,
                               roomName: String, defaults: UserDefaults = .standard, now: Date = Date()) async
    {
        guard let balance = Double(record.balance) else { return }

        guard ElectricityLowBalancePolicy.shouldNotify(
            balance: balance, roomId: roomId, account: account, now: now, defaults: defaults
        ) else { return }

        let content = UNMutableNotificationContent()
        content.title = "电费余额不足"
        let displayName = record.roomName.isEmpty ? (roomName.isEmpty ? roomId : roomName) : record.roomName
        content.body = "\(displayName) 余额 \(String(format: "%.2f", balance)) 元，请及时充值。"
        content.sound = .default
        let request = UNNotificationRequest(
            identifier: "low_balance_\(roomId)",
            content: content,
            trigger: nil
        )
        do
        {
            try await UNUserNotificationCenter.current().add(request)
            ElectricityLowBalancePolicy.markNotified(
                balance: balance, roomId: roomId, account: account, now: now, defaults: defaults
            )
            print("✅ [电量] 后台通知已发送: \(balance) 元")
        }
        catch
        {
            print("⚠️ [电量] 通知发送失败: \(error)")
        }
    }
}
