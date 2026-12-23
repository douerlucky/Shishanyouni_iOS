import Foundation
import SwiftUI
import UIKit

/// 电费页的一类错误提示；`retry` 对应导致这次失败的同一个请求（LF-4）。
struct ElectricityAlert: Identifiable
{
    let id = UUID()
    let title: String
    let message: String
    let retry: (() -> Void)?
}

/// 电费页的全部状态机：余额查询、绑定选择（楼栋 → 楼层 → 房间）、错误重试与 MFA 弹窗。
///
/// 并发安全：余额查询与绑定请求各有一个 generation，旧响应返回时如果 generation 已经变了就直接丢弃；
/// 请求 Task 在新请求前 cancel（LF-7 同款做法）。
@MainActor
final class ElectricityViewModel: ObservableObject
{
    // MARK: - 主页面状态

    @Published private(set) var records: [ElectricityRecord] = []
    @Published private(set) var isLoading = false
    @Published private(set) var savedRoomId = ""
    @Published private(set) var savedRoomName = ""
    @Published var alert: ElectricityAlert?
    @Published var showBindingSheet = false

    // MARK: - 绑定流程状态

    @Published private(set) var buildings: [PickerItem] = []
    @Published private(set) var floors: [PickerItem] = []
    @Published private(set) var rooms: [PickerItem] = []
    @Published private(set) var selectedBuildingId = ""
    @Published private(set) var selectedFloorId = ""
    @Published private(set) var selectedRoomId = ""
    @Published private(set) var isBindingLoading = false
    @Published var bindingAlert: ElectricityAlert?

    // MARK: - MFA 弹窗状态

    @Published var showMFASheet = false
    @Published var mfaMaskedPhone = ""
    @Published var mfaCode = ""
    @Published var mfaSendCodeAction: (() async -> String?)?
    private var mfaContinuation: CheckedContinuation<String?, Never>?

    // MARK: - 账号与依赖

    private(set) var account = ""
    private(set) var password = ""
    private(set) var requiresPasswordReentry = false

    private let api: ElectricityAPIProtocol
    private let defaults: UserDefaults
    private let scheduleBackgroundRefresh: () -> Void

    private var fetchGeneration = 0
    private var fetchTask: Task<Void, Never>?
    private var bindingGeneration = 0
    private var bindingTask: Task<Void, Never>?
    private var token = ""
    private var tokenTask: Task<String, Error>?
    private var tokenGeneration = 0

    init(
        api: ElectricityAPIProtocol = ElectricityAPI(),
        defaults: UserDefaults = .standard,
        scheduleBackgroundRefresh: @escaping () -> Void = { ElectricityBGTaskManager.shared.scheduleNext() }
    )
    {
        self.api = api
        self.defaults = defaults
        self.scheduleBackgroundRefresh = scheduleBackgroundRefresh
    }

    // MARK: - 账号生命周期（LF-2）

    /// 账号 / 密码变化时重置全部账号相关状态；同一账号再次出现则刷新余额。
    func activate(account: String, password: String, requiresPasswordReentry: Bool)
    {
        if account == self.account, password == self.password
        {
            self.requiresPasswordReentry = requiresPasswordReentry
            if !savedRoomId.isEmpty, !isLoading { refresh() }
            return
        }

        cancelTasks()
        self.account = account
        self.password = password
        self.requiresPasswordReentry = requiresPasswordReentry
        tokenGeneration += 1
        token = ""
        tokenTask?.cancel()
        tokenTask = nil
        records = []
        alert = nil
        bindingAlert = nil
        showBindingSheet = false
        showMFASheet = false
        resolveMFACode(nil)
        resetBindingState()

        let binding = ElectricityRoomBindingStore.binding(for: account, defaults: defaults)
        savedRoomId = binding.roomID
        savedRoomName = binding.roomName
        if !savedRoomId.isEmpty { refresh() }
    }

    private func cancelTasks()
    {
        fetchGeneration += 1
        fetchTask?.cancel()
        fetchTask = nil
        bindingGeneration += 1
        bindingTask?.cancel()
        bindingTask = nil
        isLoading = false
        isBindingLoading = false
    }

    // MARK: - 余额查询（LF-5）

    func refresh()
    {
        guard !savedRoomId.isEmpty else { return }
        fetchGeneration += 1
        let generation = fetchGeneration
        let roomID = savedRoomId
        fetchTask?.cancel()
        isLoading = true
        alert = nil
        fetchTask = Task { [weak self] in await self?.loadRecords(roomID: roomID, generation: generation) }
    }

    func refreshAndWait() async
    {
        refresh()
        await fetchTask?.value
    }

    private func loadRecords(roomID: String, generation: Int) async
    {
        do
        {
            let token = try await requestToken()
            guard isCurrentFetch(generation), savedRoomId == roomID else { return }
            let list = try await api.fetchElectricityAccount(token: token, roomId: roomID)
            guard isCurrentFetch(generation), savedRoomId == roomID else { return }
            // 只接受当前绑定房间的记录；旧房间 / 错房间的响应不写进页面。
            records = list.filter { $0.roomId == roomID }
            isLoading = false
            scheduleBackgroundRefresh()
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
        catch
        {
            guard isCurrentFetch(generation), savedRoomId == roomID else { return }
            guard !(error is CancellationError) else { return }
            isLoading = false
            handleAuthFailure(error)
            alert = makeAlert(error, retry: { [weak self] in self?.refresh() })
        }
    }

    private func isCurrentFetch(_ generation: Int) -> Bool
    {
        !Task.isCancelled && fetchGeneration == generation
    }

    // MARK: - 绑定（LF-8 / LF-14）

    func prepareBinding()
    {
        guard !isBindingLoading else { return }
        showBindingSheet = true
        startBuildingsLoad()
    }

    func selectBuilding(_ id: String)
    {
        guard id != selectedBuildingId else { return }
        selectedBuildingId = id
        floors = []
        rooms = []
        selectedFloorId = ""
        selectedRoomId = ""
        startFloorsLoad(buildingId: id)
    }

    func selectFloor(_ id: String)
    {
        guard id != selectedFloorId else { return }
        selectedFloorId = id
        selectedRoomId = ""
        rooms = []
        startRoomsLoad(buildingId: selectedBuildingId, floorValue: id)
    }

    func selectRoom(_ id: String)
    {
        selectedRoomId = id
    }

    func bindingDidDismiss()
    {
        bindingGeneration += 1
        bindingTask?.cancel()
        bindingTask = nil
        isBindingLoading = false
        bindingAlert = nil
    }

    /// 完成绑定：先校验选中的房间仍属于当前 rooms，再写入学号作用域存储并清空旧余额（LF-5）。
    func confirmBinding()
    {
        guard let room = rooms.first(where: { $0.value == selectedRoomId }),
              !room.value.isEmpty else { return }
        let binding = ElectricityRoomBindingStore.Binding(roomID: room.value, roomName: room.label)
        ElectricityRoomBindingStore.save(binding, for: account, defaults: defaults)
        savedRoomId = binding.roomID
        savedRoomName = binding.roomName
        showBindingSheet = false
        records = []
        alert = nil
        refresh()
    }

    /// 当前选择路径（绑定 sheet 的预览文案）。
    var currentSelectionPath: String
    {
        let building = buildings.first(where: { $0.value == selectedBuildingId })?.label ?? ""
        let floor = floors.first(where: { $0.value == selectedFloorId })?.label ?? ""
        let room = rooms.first(where: { $0.value == selectedRoomId })?.label ?? ""
        return "\(building) \(floor) \(room)".trimmingCharacters(in: .whitespaces)
    }

    private func resetBindingState()
    {
        buildings = []
        floors = []
        rooms = []
        selectedBuildingId = ""
        selectedFloorId = ""
        selectedRoomId = ""
    }

    private func startBuildingsLoad()
    {
        bindingGeneration += 1
        let generation = bindingGeneration
        bindingTask?.cancel()
        bindingTask = nil
        isBindingLoading = true
        bindingAlert = nil
        resetBindingState()
        bindingTask = Task { [weak self] in await self?.loadBuildings(generation: generation) }
    }

    private func loadBuildings(generation: Int) async
    {
        do
        {
            let token = try await requestToken()
            guard isCurrentBinding(generation) else { return }
            let list = try await api.fetchBuildingList(token: token)
            guard isCurrentBinding(generation) else { return }
            buildings = list
            guard let first = list.first else
            {
                isBindingLoading = false
                return
            }
            selectedBuildingId = first.value
            await loadFloorsAndRooms(buildingId: first.value, generation: generation)
        }
        catch
        {
            guard isCurrentBinding(generation), !(error is CancellationError) else { return }
            isBindingLoading = false
            handleAuthFailure(error)
            bindingAlert = makeAlert(error, retry: { [weak self] in self?.startBuildingsLoad() })
        }
    }

    private func startFloorsLoad(buildingId: String)
    {
        bindingGeneration += 1
        let generation = bindingGeneration
        bindingTask?.cancel()
        bindingTask = nil
        isBindingLoading = true
        bindingAlert = nil
        bindingTask = Task { [weak self] in
            await self?.loadFloorsAndRooms(buildingId: buildingId, generation: generation)
        }
    }

    private func loadFloorsAndRooms(buildingId: String, generation: Int) async
    {
        do
        {
            let token = try await requestToken()
            guard isCurrentBinding(generation), selectedBuildingId == buildingId else { return }
            let list = try await api.fetchFloorList(token: token, buildingId: buildingId)
            guard isCurrentBinding(generation), selectedBuildingId == buildingId else { return }
            floors = list
            selectedFloorId = list.first?.value ?? ""
            rooms = []
            selectedRoomId = ""
            guard let firstFloor = list.first else
            {
                isBindingLoading = false
                return
            }
            await loadRoomsForSelectedFloor(buildingId: buildingId, floorValue: firstFloor.value, generation: generation)
        }
        catch
        {
            guard isCurrentBinding(generation), !(error is CancellationError) else { return }
            isBindingLoading = false
            handleAuthFailure(error)
            bindingAlert = makeAlert(error, retry: { [weak self] in self?.startFloorsLoad(buildingId: buildingId) })
        }
    }

    private func startRoomsLoad(buildingId: String, floorValue: String)
    {
        bindingGeneration += 1
        let generation = bindingGeneration
        bindingTask?.cancel()
        bindingTask = nil
        isBindingLoading = true
        bindingAlert = nil
        bindingTask = Task { [weak self] in
            await self?.loadRoomsForSelectedFloor(buildingId: buildingId, floorValue: floorValue, generation: generation)
        }
    }

    private func loadRoomsForSelectedFloor(buildingId: String, floorValue: String, generation: Int) async
    {
        do
        {
            let token = try await requestToken()
            guard isCurrentBinding(generation),
                  selectedBuildingId == buildingId,
                  selectedFloorId == floorValue else { return }
            let floorNum = Self.floorNumber(from: floorValue)
            let list = try await api.fetchRoomList(token: token, buildingId: buildingId, floorNum: floorNum)
            guard isCurrentBinding(generation),
                  selectedBuildingId == buildingId,
                  selectedFloorId == floorValue else { return }
            rooms = list
            selectedRoomId = list.first?.value ?? ""
            isBindingLoading = false
        }
        catch
        {
            guard isCurrentBinding(generation), !(error is CancellationError) else { return }
            isBindingLoading = false
            handleAuthFailure(error)
            bindingAlert = makeAlert(error, retry: { [weak self] in
                self?.startRoomsLoad(buildingId: buildingId, floorValue: floorValue)
            })
        }
    }

    private func isCurrentBinding(_ generation: Int) -> Bool
    {
        !Task.isCancelled && bindingGeneration == generation
    }

    /// 楼层 value 形如 "1-1770..."，接口需要前面的楼层号 "1"。
    static func floorNumber(from floorValue: String) -> String
    {
        floorValue.components(separatedBy: "-").first ?? floorValue
    }

    // MARK: - 登录 token（LF-15，view 层 single-flight）

    /// 同一个 view model 内只有一个登录 Task；在 await 之前就写入 `tokenTask`，
    /// 不会出现旧实现里 `await MainActor.run { loginTask = task }` 的重入窗口。
    private func requestToken() async throws -> String
    {
        if !token.isEmpty { return token }
        if let tokenTask { return try await tokenTask.value }

        tokenGeneration += 1
        let generation = tokenGeneration
        let account = account
        let password = password
        let task = Task<String, Error> { [api] in
            try await api.loginAndGetToken(
                username: account,
                rsaPassword: password,
                mfaCodeProvider: { [weak self] phone in
                    guard let self else { return nil }
                    return await self.requestMFACode(maskedPhone: phone)
                },
                forceRefresh: false
            )
        }
        tokenTask = task
        do
        {
            let value = try await task.value
            // 账号已切换 / 已 401 失效：旧登录返回的结果不能写进当前账号的 token。
            guard generation == tokenGeneration else { return value }
            token = value
            tokenTask = nil
            return value
        }
        catch
        {
            if generation == tokenGeneration { tokenTask = nil }
            throw error
        }
    }

    private func handleAuthFailure(_ error: Error)
    {
        let code = (error as NSError).code
        guard code == 401 || code == 403 else { return }
        tokenGeneration += 1
        token = ""
        tokenTask?.cancel()
        tokenTask = nil
        ElectricityAPI.clearCachedToken(username: account)
    }

    // MARK: - 错误文案（LF-4 / AC-6）

    private func makeAlert(_ error: Error, retry: (() -> Void)?) -> ElectricityAlert
    {
        UINotificationFeedbackGenerator().notificationOccurred(.error)
        let message: String
        if requiresPasswordReentry
        {
            message = Account.passwordReentryGuidance
        }
        else if account.isEmpty
        {
            message = "好像忘记了登录，请先去登录吧！"
        }
        else if let nsError = error as NSError?,
                let serverMessage = nsError.userInfo["msg"] as? String,
                !serverMessage.isEmpty
        {
            message = "\(serverMessage)（code: \(nsError.code)）"
        }
        else
        {
            message = error.localizedDescription
        }
        return ElectricityAlert(title: "错误", message: message, retry: retry)
    }

    // MARK: - MFA

    private func requestMFACode(maskedPhone: String?) async -> String?
    {
        mfaMaskedPhone = maskedPhone ?? ""
        mfaCode = ""
        mfaSendCodeAction = MFACodeContext.activeSendCodeAction
        await Task.yield()
        showMFASheet = true
        return await withCheckedContinuation { continuation in
            mfaContinuation = continuation
        }
    }

    func resolveMFACode(_ code: String?)
    {
        showMFASheet = false
        if let continuation = mfaContinuation
        {
            mfaContinuation = nil
            continuation.resume(returning: code)
        }
        mfaSendCodeAction = nil
    }
}