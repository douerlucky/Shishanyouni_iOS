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

    /// 完整课表仍由 CurriculumStore 保存。学期、周次和课程写完再统一请求刷新。
    static func sync(semester: CurriculumSemester, timetable: SemesterTimetable?, resetWeek: Bool)
    {
        let courses = timetable?.courses ?? []
        CurriculumWidgetShared.saveCourses(courses.filter(\.hasScheduledTime).map(widgetCourse(from:)))
        CurriculumWidgetShared.saveSemesterLabel(semester.shortTitle)
        CurriculumWidgetShared.saveTotalWeeks(timetable?.selectableWeeks().upperBound ?? 0)

        // 校历仍会从主 App 的存储读取当前学期开学日期。
        let timestamp = timetable?.startDate?.timeIntervalSince1970
        UserDefaults.standard.set(timestamp, forKey: PreferenceKey.semesterStartDateTimestamp)
        if let timestamp
        {
            CurriculumWidgetShared.saveSemesterStartTimestamp(timestamp)
        }
        else
        {
            CurriculumWidgetShared.clearSemesterStartTimestamp()
        }
        if resetWeek
        {
            // 仅供课表 Widget 展示，不能用来推算「下节课」的实际上课日期。
            CurriculumWidgetShared.saveCurrentWeek(max(1, timetable?.currentWeek(includingBreaks: true) ?? 1))
        }
        reloadWidget()
    }

    static func saveCurrentWeek(_ week: Int)
    {
        CurriculumWidgetShared.saveCurrentWeek(week)
        reloadWidget()
    }

    static func saveBackgroundMetadata(filename: String, opacity: Double)
    {
        UserDefaults.standard.set(filename, forKey: PreferenceKey.scheduleBackgroundImageFilename)
        UserDefaults.standard.set(opacity, forKey: PreferenceKey.backgroundImageOpacity)
        CurriculumWidgetShared.saveBackgroundMetadata(filename: filename, opacity: opacity)
        reloadWidget()
    }

    static func clearBackgroundMetadata()
    {
        // 保持原有行为：主 App 清空文件名；App Group 同时清空文件名和透明度。
        UserDefaults.standard.removeObject(forKey: PreferenceKey.scheduleBackgroundImageFilename)
        CurriculumWidgetShared.clearBackgroundMetadata()
        reloadWidget()
    }

    static func reloadWidget()
    {
        WidgetCenter.shared.reloadTimelines(ofKind: widgetKind)
    }

    private static func widgetCourse(from course: Course) -> WidgetCourse
    {
        return WidgetCourse(
            id: course.id,
            name: course.displayName,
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
