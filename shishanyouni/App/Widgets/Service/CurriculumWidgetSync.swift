//
//  CurriculumWidgetSync.swift
//  shishanyouni
//
//  主 App 到课表 Widget 的同步器。
//

import Foundation
import WidgetKit

/// 只属于主 App Target 的课表 Widget 同步入口。
///
/// `Course` 是 App 的完整业务模型，`WidgetCourse` 是 Widget 的精简展示模型。
/// 这个类型负责两者之间的转换、历史本地数据兼容，以及刷新 Widget；
/// 不把这些 App 专属职责放入 `SharedWidget`。
enum CurriculumWidgetSync
{
    private static let widgetKind = WidgetAppGroup.Kind.curriculum

    /// 只把当前学期的精简课表写入 App Group，供 Widget Extension 展示。
    ///
    /// 完整业务数据以主 App 的 CurriculumStore 为准；旧版本存在
    /// `UserDefaults.standard["saved_courses"]` 的完整课表保留给迁移逻辑读取，
    /// 这里不再写回，避免迁移失败时覆盖旧数据。
    static func saveCourses(_ courses: [Course])
    {
        CurriculumWidgetShared.saveCourses(courses.filter(\.hasScheduledTime).map(widgetCourse(from:)))
        reloadWidget() //刷新课表 Widget
    }

    static func saveSemesterStartTimestamp(_ timestamp: Double)
    {
        UserDefaults.standard.set(timestamp, forKey: WidgetAppGroup.Key.semesterStartTimestamp)
        CurriculumWidgetShared.saveSemesterStartTimestamp(timestamp)
        reloadWidget()
    }

    static func clearSemesterStartTimestamp()
    {
        UserDefaults.standard.removeObject(forKey: WidgetAppGroup.Key.semesterStartTimestamp)
        CurriculumWidgetShared.clearSemesterStartTimestamp()
        reloadWidget()
    }

    static func saveSemesterLabel(_ label: String)
    {
        UserDefaults.standard.set(label, forKey: WidgetAppGroup.Key.semesterLabel)
        CurriculumWidgetShared.saveSemesterLabel(label)
        reloadWidget()
    }

    static func saveTotalWeeks(_ weeks: Int)
    {
        if weeks > 0
        {
            UserDefaults.standard.set(weeks, forKey: WidgetAppGroup.Key.totalWeeks)
        }
        else
        {
            UserDefaults.standard.removeObject(forKey: WidgetAppGroup.Key.totalWeeks)
        }
        CurriculumWidgetShared.saveTotalWeeks(weeks)
        reloadWidget()
    }

    static func loadSemesterStartTimestamp() -> Double?
    {
        if let timestamp = CurriculumWidgetShared.semesterStartTimestamp()
        {
            return timestamp
        }

        if let timestamp = UserDefaults.standard.object(forKey: WidgetAppGroup.Key.semesterStartTimestamp) as? Double
        {
            CurriculumWidgetShared.saveSemesterStartTimestamp(timestamp)
            return timestamp
        }

        return nil
    }

    static func saveCurrentWeek(_ week: Int)
    {
        UserDefaults.standard.set(week, forKey: WidgetAppGroup.Key.currentWeek)
        CurriculumWidgetShared.saveCurrentWeek(week)
        reloadWidget()
    }

    /// 背景图片本体放在 App Group 容器；元数据仍通过共享 DTO 存储。
    static func appGroupContainerURL() -> URL?
    {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: WidgetAppGroup.identifier)
    }

    static func saveBackgroundMetadata(filename: String, opacity: Double)
    {
        UserDefaults.standard.set(filename, forKey: WidgetAppGroup.Key.backgroundImageFilename)
        UserDefaults.standard.set(opacity, forKey: WidgetAppGroup.Key.backgroundOpacity)
        CurriculumWidgetShared.saveBackgroundMetadata(filename: filename, opacity: opacity)
        reloadWidget()
    }

    static func clearBackgroundMetadata()
    {
        // 保持原有行为：主 App 清空文件名；App Group 同时清空文件名和透明度。
        UserDefaults.standard.removeObject(forKey: WidgetAppGroup.Key.backgroundImageFilename)
        CurriculumWidgetShared.clearBackgroundMetadata()
        reloadWidget()
    }

    static func reloadWidget()
    {
        WidgetCenter.shared.reloadTimelines(ofKind: widgetKind)
    }

    private static func widgetCourse(from course: Course) -> WidgetCourse
    {
        let shortName = course.shortName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        return WidgetCourse(
            id: course.id,
            name: shortName.isEmpty ? course.name : shortName,
            day: course.day,
            start: course.start,
            step: course.step,
            room: course.room,
            weekList: course.weekList,
            colorRandom: course.colorRandom,
            customColorHex: course.customColorHex,
            isManual: course.isManual,
            // Widget 需要同 App 课表使用同一套“优先显示”结果。
            priority: course.priority
        )
    }
}
