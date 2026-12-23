// 校历数据的本地存储和日期计算。

import Foundation
import SwiftUI

struct SchoolCalendarStore {
    private let userDefaultsKey = PreferenceKey.schoolCalendarEvents

    static let shared = SchoolCalendarStore()

    private init() {}

    func saveEvents(_ events: [SchoolCalendarEvent]) {
        do {
            let data = try JSONEncoder().encode(events)
            UserDefaults.standard.set(data, forKey: userDefaultsKey)
            // 校历同步完成后，日程 Widget 也要重新挑选下一条安排。
            PersonalScheduleWidgetSync.sync()
            NotificationCenter.default.post(name: .homeNextEventsDidChange, object: nil)
        } catch {
            print("❌ 校历保存失败: \(error)")
        }
    }

    /// 校历只来自学校同步。未同步时返回空数组，不再用 buildDefaults 生成看似真实的估算日期。
    func loadEvents() -> [SchoolCalendarEvent] {
        guard let data = UserDefaults.standard.data(forKey: userDefaultsKey) else { return [] }
        do {
            return try JSONDecoder().decode([SchoolCalendarEvent].self, from: data)
        } catch {
            print("❌ 校历加载失败: \(error)")
            return []
        }
    }

    /// 学期第一周周一（来自当前学期设置，由课表同步写入）；没有时返回 nil。
    func semesterStartDate() -> Date? {
        let ts = UserDefaults.standard.double(forKey: PreferenceKey.semesterStartDateTimestamp)
        guard ts > 0 else { return nil }
        return Date(timeIntervalSince1970: ts)
    }

}
