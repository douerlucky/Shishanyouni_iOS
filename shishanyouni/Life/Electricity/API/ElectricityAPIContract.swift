import Foundation

/// `ElectricityView` 依赖的最小 API 面（只用于注入 fake 单测）。
/// 登录/MFA/缓存的实现仍在 `ElectricityAPI.swift`，这里不重复也不改动它。
protocol ElectricityAPIProtocol: AnyObject
{
    func loginAndGetToken(username: String, rsaPassword: String, mfaCodeProvider: MFACodeProvider?,
                          forceRefresh: Bool) async throws -> String
    func fetchBuildingList(token: String) async throws -> [PickerItem]
    func fetchFloorList(token: String, buildingId: String) async throws -> [PickerItem]
    func fetchRoomList(token: String, buildingId: String, floorNum: String) async throws -> [PickerItem]
    func fetchElectricityAccount(token: String, roomId: String) async throws -> [ElectricityRecord]
}

extension ElectricityAPI: ElectricityAPIProtocol {}
