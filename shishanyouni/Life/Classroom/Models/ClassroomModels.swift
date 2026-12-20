import Foundation

// 空教室接口响应位于 Classroom/Models/ClassroomAPIModels.swift。

// MARK: - 渲染模型

struct RoomStatus: Identifiable
{
    let id = UUID()
    /// 0-based 数组下标（与 API 返回的 data 数组对应）
    let arrayIndex: Int
    let slots: [Int]        // 长度为5：1-2节, 3-4节, 5-6节, 7-8节, 9-12节 (0空闲/1占用)
}

/// 查询栏、教室网格和关注列表共用一份查询条件。
struct ClassroomQuery
{
    var selectedDate = Date()
    var selectedBuilding = "三教"
    var selectedWing = "A"
    var selectedFloor = 1

    static let buildings = ["一教", "二教", "三教", "四教", "襄阳校区二教"]

    /// 首次请求前恢复上次的位置，日期仍从今天开始。
    static func withSavedLocation(from defaults: UserDefaults = .standard) -> Self
    {
        var query = Self()
        guard let location = defaults.dictionary(forKey: PreferenceKey.classroomLocation),
              let building = location["building"] as? String, buildings.contains(building)
        else { return query }
        query.selectedBuilding = building
        query.selectedWing = location["wing"] as? String ?? query.selectedWing
        query.selectedFloor = location["floor"] as? Int ?? query.selectedFloor
        query.validateLocation()
        return query
    }

    func saveLocation(to defaults: UserDefaults = .standard)
    {
        defaults.set(["building": selectedBuilding, "wing": selectedWing, "floor": selectedFloor],
                     forKey: PreferenceKey.classroomLocation)
    }

    var availableWings: [String]
    {
        if selectedBuilding == "一教" || selectedBuilding == "二教" || selectedBuilding == "襄阳校区二教" { return ["无"] }
        return ["A", "B", "C"]
    }

    var maxFloor: Int
    {
        if selectedBuilding == "一教" || selectedBuilding == "三教" { return 5 }
        if selectedBuilding == "二教" { return 4 }
        if selectedBuilding == "四教" { return selectedWing == "A" ? 4 : 5 }
        if selectedBuilding == "襄阳校区二教" { return 2 }
        return 5
    }

    mutating func validateLocation()
    {
        if !availableWings.contains(selectedWing) { selectedWing = availableWings[0] }
        selectedFloor = min(max(1, selectedFloor), maxFloor)
    }

    var siteName: String
    {
        let wingStr = selectedWing == "无" ? "" : selectedWing
        return "\(selectedBuilding)\(wingStr)\(selectedFloor)"
    }

    var displayLocation: String
    {
        let wingStr = selectedWing == "无" ? "" : "\(selectedWing)栋"
        return "\(selectedBuilding)\(wingStr)\(selectedFloor)楼"
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = Calendar.school.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    var dateString: String { Self.dateFormatter.string(from: selectedDate) }
}
