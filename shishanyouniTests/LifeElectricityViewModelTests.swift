import Foundation
import Testing
@testable import shishanyouni

@MainActor
@Suite("Life · 电费绑定 / 查询状态机（LF-2/4/5/8/15）")
struct LifeElectricityViewModelTests
{
    // MARK: - LF-8 绑定竞态

    @Test("快速切换楼栋：旧楼栋的楼层响应后到不会覆盖新选择")
    func rapidBuildingSwitchDropsStaleFloors() async
    {
        let env = makeEnv()
        defer { cleanup(env) }
        let api = env.api
        let viewModel = env.viewModel

        api.buildings = { [item("A 楼", "A"), item("B 楼", "B")] }
        var floorRequests: [(String, CheckedContinuation<[PickerItem], Error>)] = []
        api.floors = { buildingId in
            try await withCheckedThrowingContinuation { continuation in
                floorRequests.append((buildingId, continuation))
            }
        }
        api.rooms = { buildingId, floorNum in [item("\(buildingId)-\(floorNum)-101", "room-\(buildingId)-\(floorNum)")] }

        viewModel.activate(account: "20230001", password: "enc", requiresPasswordReentry: false)
        viewModel.prepareBinding()
        #expect(viewModel.showBindingSheet)

        await waitUntil { floorRequests.count == 1 }
        #expect(floorRequests[0].0 == "A")
        #expect(viewModel.selectedBuildingId == "A")

        viewModel.selectBuilding("B")
        await waitUntil { floorRequests.count == 2 }
        #expect(floorRequests[1].0 == "B")
        #expect(viewModel.selectedBuildingId == "B")

        // A 楼的楼层响应后到：必须丢弃。
        floorRequests[0].1.resume(returning: [item("A 1 层", "1-111"), item("A 2 层", "2-222")])
        try? await Task.sleep(nanoseconds: 20_000_000)
        #expect(viewModel.floors.isEmpty)
        #expect(viewModel.selectedFloorId.isEmpty)
        #expect(viewModel.selectedBuildingId == "B")

        floorRequests[1].1.resume(returning: [item("B 3 层", "3-333")])
        await waitUntil { !viewModel.isBindingLoading }
        #expect(viewModel.floors.map(\.value) == ["3-333"])
        #expect(viewModel.selectedFloorId == "3-333")
        #expect(viewModel.rooms.map(\.value) == ["room-B-3"])
        #expect(viewModel.selectedRoomId == "room-B-3")
    }

    @Test("换楼层只发一次房间请求；旧楼层的房间响应不会覆盖新楼层")
    func floorSwitchLoadsOnceAndIgnoresStaleRooms() async
    {
        let env = makeEnv()
        defer { cleanup(env) }
        let api = env.api
        let viewModel = env.viewModel

        api.buildings = { [item("A 楼", "A")] }
        api.floors = { _ in [item("1 层", "1-111"), item("2 层", "2-222")] }
        var roomRequests: [(String, String, CheckedContinuation<[PickerItem], Error>)] = []
        api.rooms = { buildingId, floorNum in
            try await withCheckedThrowingContinuation { continuation in
                roomRequests.append((buildingId, floorNum, continuation))
            }
        }

        viewModel.activate(account: "20230001", password: "enc", requiresPasswordReentry: false)
        viewModel.prepareBinding()
        await waitUntil { roomRequests.count == 1 }
        #expect(roomRequests[0].1 == "1", "首屏只应为第一层发一次房间请求")
        roomRequests[0].2.resume(returning: [item("101", "r101")])
        await waitUntil { !viewModel.isBindingLoading }
        #expect(viewModel.rooms.map(\.value) == ["r101"])
        #expect(viewModel.selectedRoomId == "r101")

        viewModel.selectFloor("2-222")
        await waitUntil { roomRequests.count == 2 }
        #expect(roomRequests[1].1 == "2")
        #expect(viewModel.rooms.isEmpty)
        #expect(viewModel.selectedRoomId.isEmpty)

        viewModel.selectFloor("1-111")
        await waitUntil { roomRequests.count == 3 }
        #expect(roomRequests[2].1 == "1")

        // 2 层的旧响应后到：不能写进 1 层。
        roomRequests[1].2.resume(returning: [item("201", "r201")])
        try? await Task.sleep(nanoseconds: 20_000_000)
        #expect(viewModel.rooms.isEmpty)

        roomRequests[2].2.resume(returning: [item("101", "r101")])
        await waitUntil { !viewModel.isBindingLoading }
        #expect(viewModel.rooms.map(\.value) == ["r101"])
        #expect(roomRequests.count == 3, "选楼层不能触发 onChange + 显式调用的双发请求")
    }

    // MARK: - LF-4 错误重试

    @Test("绑定阶段失败后的重试会重跑对应的绑定请求，而不是去查电费")
    func bindingFailureRetriesSameBindingStep() async
    {
        let env = makeEnv()
        defer { cleanup(env) }
        let api = env.api
        let viewModel = env.viewModel

        api.buildings = { [item("A 楼", "A")] }
        var floorAttempts = 0
        var shouldFail = true
        api.floors = { _ in
            floorAttempts += 1
            if shouldFail { throw NSError(domain: "bind", code: 500, userInfo: [NSLocalizedDescriptionKey: "楼层加载失败"]) }
            return [item("1 层", "1-111")]
        }
        api.rooms = { _, _ in [item("101", "r101")] }

        viewModel.activate(account: "20230001", password: "enc", requiresPasswordReentry: false)
        viewModel.prepareBinding()
        await waitUntil { viewModel.bindingAlert != nil }
        #expect(viewModel.bindingAlert?.retry != nil)
        #expect(!viewModel.isBindingLoading)
        #expect(floorAttempts == 1)
        #expect(api.accountCalls.isEmpty, "绑定失败的重试不能误调电费查询")

        shouldFail = false
        viewModel.bindingAlert?.retry?()
        await waitUntil { viewModel.bindingAlert == nil && !viewModel.isBindingLoading && !viewModel.rooms.isEmpty }
        #expect(floorAttempts == 2)
        #expect(api.accountCalls.isEmpty)
        #expect(viewModel.rooms.map(\.value) == ["r101"])
    }

    @Test("余额查询失败后重试成功；错误提示带重试闭包")
    func refreshFailureCanRetry() async
    {
        let env = makeEnv()
        defer { cleanup(env) }
        let api = env.api
        let viewModel = env.viewModel
        saveBinding(roomID: "r1", roomName: "1-101", account: "20230001", defaults: env.defaults)

        var shouldFail = true
        api.account = { roomId in
            if shouldFail { throw NSError(domain: "query", code: 500, userInfo: [NSLocalizedDescriptionKey: "查询失败"]) }
            return [self.record(roomId: roomId, roomName: "1-101", balance: "12.5")]
        }

        viewModel.activate(account: "20230001", password: "enc", requiresPasswordReentry: false)
        await waitUntil { viewModel.alert != nil }
        #expect(viewModel.alert?.retry != nil)
        #expect(!viewModel.isLoading)
        #expect(api.accountCalls == ["r1"])

        shouldFail = false
        viewModel.alert?.retry?()
        await waitUntil { !viewModel.isLoading && viewModel.records.count == 1 }
        #expect(viewModel.alert == nil)
        #expect(api.accountCalls == ["r1", "r1"])
        #expect(api.loginCalls == 1, "重试应复用同一 token")
    }

    // MARK: - LF-5 换绑、空结果、房间名校验

    @Test("换绑立即清空旧余额，只接受当前 roomId 的记录")
    func rebindClearsOldRecordsAndFiltersMismatch() async
    {
        let env = makeEnv()
        defer { cleanup(env) }
        let api = env.api
        let viewModel = env.viewModel
        saveBinding(roomID: "r1", roomName: "1-101", account: "20230001", defaults: env.defaults)

        api.buildings = { [item("A 楼", "A")] }
        api.floors = { _ in [item("1 层", "1-111")] }
        api.rooms = { _, _ in [item("101", "r1"), item("102", "r2")] }
        api.account = { roomId in
            if roomId == "r1" { return [self.record(roomId: "r1", roomName: "1-101", balance: "88.0")] }
            return [
                self.record(roomId: "stale-room", roomName: "别的房间", balance: "1.0"),
                self.record(roomId: roomId, roomName: "1-102", balance: "66.0"),
            ]
        }

        viewModel.activate(account: "20230001", password: "enc", requiresPasswordReentry: false)
        await waitUntil { !viewModel.isLoading && viewModel.records.count == 1 }
        #expect(viewModel.savedRoomId == "r1")
        #expect(viewModel.savedRoomName == "1-101")

        viewModel.prepareBinding()
        await waitUntil { viewModel.rooms.count == 2 && !viewModel.isBindingLoading }
        viewModel.selectRoom("r2")
        viewModel.confirmBinding()

        #expect(viewModel.records.isEmpty, "换绑后旧房间余额必须立刻清空")
        #expect(viewModel.savedRoomId == "r2")
        #expect(viewModel.savedRoomName == "102")
        #expect(!viewModel.showBindingSheet)

        await waitUntil { !viewModel.isLoading && viewModel.records.count == 1 }
        #expect(viewModel.records.map(\.roomId) == ["r2"])
        #expect(api.accountCalls.last == "r2")
    }

    @Test("查询成功但结果为空：没有错误、不显示旧记录（交给空态）")
    func emptyRecordsStayEmptyWithoutError() async
    {
        let env = makeEnv()
        defer { cleanup(env) }
        let api = env.api
        let viewModel = env.viewModel
        saveBinding(roomID: "r1", roomName: "1-101", account: "20230001", defaults: env.defaults)
        api.account = { _ in [] }

        viewModel.activate(account: "20230001", password: "enc", requiresPasswordReentry: false)
        await waitUntil { !viewModel.isLoading && api.accountCalls.count == 1 }
        #expect(viewModel.records.isEmpty)
        #expect(viewModel.alert == nil)
        #expect(viewModel.savedRoomName == "1-101")
    }

    // MARK: - LF-2 账号隔离

    @Test("绑定按学号作用域：切换账号后看不到上一个账号的房间，也不会用新账号去查它")
    func bindingIsScopedByAccount() async
    {
        let env = makeEnv()
        defer { cleanup(env) }
        let api = env.api
        let viewModel = env.viewModel
        saveBinding(roomID: "r1", roomName: "1-101", account: "20230001", defaults: env.defaults)
        api.account = { roomId in [self.record(roomId: roomId, roomName: "1-101", balance: "9.0")] }

        viewModel.activate(account: "20230001", password: "enc1", requiresPasswordReentry: false)
        await waitUntil { !viewModel.isLoading && viewModel.records.count == 1 }
        #expect(viewModel.savedRoomId == "r1")
        #expect(api.accountCalls == ["r1"])

        viewModel.activate(account: "20230002", password: "enc2", requiresPasswordReentry: false)
        #expect(viewModel.savedRoomId == "")
        #expect(viewModel.savedRoomName == "")
        #expect(viewModel.records.isEmpty)
        #expect(api.accountCalls == ["r1"], "新账号未绑定时不应拿旧 roomId 去查询")
    }

    @Test("旧版全局 key 只迁移给当前登录账号，随后删除")
    func legacyBindingMigratesToCurrentAccountOnly()
    {
        let suite = "LifeElectricityStoreTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("20230001", forKey: PreferenceKey.savedUsername)
        defaults.set("legacy-room", forKey: PreferenceKey.electricityRoomID)
        defaults.set("旧房间", forKey: PreferenceKey.electricityRoomName)

        let binding = ElectricityRoomBindingStore.binding(for: "20230001", defaults: defaults)
        #expect(binding.roomID == "legacy-room")
        #expect(binding.roomName == "旧房间")
        #expect(defaults.string(forKey: PreferenceKey.electricityRoomID) == nil)
        #expect(defaults.string(forKey: PreferenceKey.electricityRoomName) == nil)
        #expect(ElectricityRoomBindingStore.binding(for: "20230002", defaults: defaults).roomID == "")

        ElectricityRoomBindingStore.clearAll(defaults: defaults)
        #expect(ElectricityRoomBindingStore.binding(for: "20230001", defaults: defaults).roomID == "")
    }

    @Test("记住密码关闭后重启：错误提示使用 Account.passwordReentryGuidance")
    func passwordReentryGuidanceIsShown() async
    {
        let env = makeEnv()
        defer { cleanup(env) }
        let api = env.api
        let viewModel = env.viewModel
        saveBinding(roomID: "r1", roomName: "1-101", account: "20230001", defaults: env.defaults)
        api.account = { _ in throw NSError(domain: "auth", code: 500) }

        viewModel.activate(account: "20230001", password: "", requiresPasswordReentry: true)
        await waitUntil { viewModel.alert != nil }
        #expect(viewModel.alert?.message == Account.passwordReentryGuidance)
    }

    // MARK: - LF-15 view 层 single-flight

    @Test("同一 ViewModel 内并发查询只登录一次；之后刷新复用 token")
    func tokenRequestIsSingleFlightAndReused() async
    {
        let env = makeEnv()
        defer { cleanup(env) }
        let api = env.api
        let viewModel = env.viewModel
        saveBinding(roomID: "r1", roomName: "1-101", account: "20230001", defaults: env.defaults)

        var loginContinuation: CheckedContinuation<String, Error>?
        api.login = { _, _ in
            try await withCheckedThrowingContinuation { loginContinuation = $0 }
        }
        api.account = { roomId in [self.record(roomId: roomId, roomName: "1-101", balance: "20.0")] }

        viewModel.activate(account: "20230001", password: "enc", requiresPasswordReentry: false)
        await waitUntil { loginContinuation != nil }
        #expect(api.loginCalls == 1)

        // 登录还没返回时再刷新一次：不应再发起第二次登录。
        viewModel.refresh()
        try? await Task.sleep(nanoseconds: 20_000_000)
        #expect(api.loginCalls == 1)

        loginContinuation?.resume(returning: "token-1")
        await waitUntil { !viewModel.isLoading && viewModel.records.count == 1 }
        #expect(api.loginCalls == 1)
        #expect(api.accountCalls.count == 1, "被取消的旧请求不应继续查电费")

        viewModel.refresh()
        await waitUntil { api.accountCalls.count == 2 && !viewModel.isLoading }
        #expect(api.loginCalls == 1, "同一 ViewModel 内 token 复用，不再登录")
    }

    @Test("业务返回 401 会清掉 token，下一次刷新重新登录")
    func unauthorizedClearsToken() async
    {
        let env = makeEnv()
        defer { cleanup(env) }
        let api = env.api
        let viewModel = env.viewModel
        saveBinding(roomID: "r1", roomName: "1-101", account: "20239999", defaults: env.defaults)

        var unauthorized = true
        api.account = { roomId in
            if unauthorized { throw NSError(domain: "query", code: 401) }
            return [self.record(roomId: roomId, roomName: "1-101", balance: "20.0")]
        }

        viewModel.activate(account: "20239999", password: "enc", requiresPasswordReentry: false)
        await waitUntil { viewModel.alert != nil }
        #expect(api.loginCalls == 1)

        unauthorized = false
        viewModel.refresh()
        await waitUntil { !viewModel.isLoading && viewModel.records.count == 1 }
        #expect(api.loginCalls == 2, "401 之后应清掉缓存 token 并重新登录")
    }

    // MARK: - Helpers

    private struct Env
    {
        let viewModel: ElectricityViewModel
        let api: FakeElectricityAPI
        let defaults: UserDefaults
        let suiteName: String
    }

    private func makeEnv() -> Env
    {
        let suiteName = "LifeElectricityViewModelTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        let api = FakeElectricityAPI()
        let viewModel = ElectricityViewModel(api: api, defaults: defaults, scheduleBackgroundRefresh: {})
        return Env(viewModel: viewModel, api: api, defaults: defaults, suiteName: suiteName)
    }

    private func cleanup(_ env: Env)
    {
        env.defaults.removePersistentDomain(forName: env.suiteName)
    }

    private func saveBinding(roomID: String, roomName: String, account: String, defaults: UserDefaults)
    {
        ElectricityRoomBindingStore.save(
            ElectricityRoomBindingStore.Binding(roomID: roomID, roomName: roomName),
            for: account,
            defaults: defaults
        )
    }

    private func item(_ label: String, _ value: String) -> PickerItem
    {
        PickerItem(label: label, value: value)
    }

    private func record(roomId: String, roomName: String = "房间", balance: String = "10.0") -> ElectricityRecord
    {
        ElectricityRecord(
            roomId: roomId,
            roomName: roomName,
            accountAddress: "地址",
            balance: balance,
            eleAmount: nil,
            roomTypeName: nil,
            baseMeterList: nil
        )
    }

    private func waitUntil(_ condition: @MainActor () -> Bool) async
    {
        for _ in 0 ..< 400
        {
            if condition() { return }
            try? await Task.sleep(nanoseconds: 1_000_000)
        }
    }
}

@MainActor
private final class FakeElectricityAPI: ElectricityAPIProtocol
{
    var login: (String, String) async throws -> String = { _, _ in "token" }
    var buildings: () async throws -> [PickerItem] = { [] }
    var floors: (String) async throws -> [PickerItem] = { _ in [] }
    var rooms: (String, String) async throws -> [PickerItem] = { _, _ in [] }
    var account: (String) async throws -> [ElectricityRecord] = { _ in [] }

    private(set) var loginCalls = 0
    private(set) var buildingCalls = 0
    private(set) var floorCalls: [String] = []
    private(set) var roomCalls: [String] = []
    private(set) var accountCalls: [String] = []

    func loginAndGetToken(
        username: String,
        rsaPassword: String,
        mfaCodeProvider: MFACodeProvider?,
        forceRefresh: Bool
    ) async throws -> String
    {
        loginCalls += 1
        return try await login(username, rsaPassword)
    }

    func fetchBuildingList(token: String) async throws -> [PickerItem]
    {
        buildingCalls += 1
        return try await buildings()
    }

    func fetchFloorList(token: String, buildingId: String) async throws -> [PickerItem]
    {
        floorCalls.append(buildingId)
        return try await floors(buildingId)
    }

    func fetchRoomList(token: String, buildingId: String, floorNum: String) async throws -> [PickerItem]
    {
        roomCalls.append("\(buildingId)|\(floorNum)")
        return try await rooms(buildingId, floorNum)
    }

    func fetchElectricityAccount(token: String, roomId: String) async throws -> [ElectricityRecord]
    {
        accountCalls.append(roomId)
        return try await account(roomId)
    }
}
