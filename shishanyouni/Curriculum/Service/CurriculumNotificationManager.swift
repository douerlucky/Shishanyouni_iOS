//
//  CurriculumNotificationManager.swift
//  shishanyouni
//
//  上课提醒推送通知管理器
//

import Foundation
import UserNotifications
import UIKit

class CurriculumNotificationManager: NSObject, UNUserNotificationCenterDelegate
{
    static let shared = CurriculumNotificationManager()

    private let reminderMigrationKey = "schedule_reminder_semesters_migrated_v1"
    private let scheduledClassIdentifiersKey = "curriculum_scheduled_class_notification_ids"

    private override init()
    {
        super.init()
        UNUserNotificationCenter.current().delegate = self
    }

    var reminderMinutesBefore: Int
    {
        get { UserDefaults.standard.integer(forKey: PreferenceKey.scheduleNotificationMinutes).nonZero ?? 10 }
        set { UserDefaults.standard.set(newValue, forKey: PreferenceKey.scheduleNotificationMinutes) }
    }

    // MARK: - 按学期的提醒选择

    /// 把旧版全局提醒选择分配到已迁移的各学期。只对旧数据执行一次。
    func migrateLegacySelectionIfNeeded(
        timetables: [SemesterTimetable],
        defaults: UserDefaults = .standard
    )
    {
        guard !defaults.bool(forKey: reminderMigrationKey) else { return }

        let legacyIDs = Set(defaults.stringArray(forKey: PreferenceKey.scheduleReminderEnabledCourses) ?? [])
        if !legacyIDs.isEmpty
        {
            var selection = loadSelection(defaults: defaults)
            var legacyIdentifiers: [String] = []
            for timetable in timetables
            {
                let matching = legacyIDs.intersection(Set(timetable.courses.map(\.id)))
                guard !matching.isEmpty else { continue }
                selection[timetable.semester.storageString, default: []].formUnion(matching)
                legacyIdentifiers.append(contentsOf: notificationIdentifiers(
                    for: timetable.courses.filter { matching.contains($0.id) }
                ))
            }
            saveSelection(selection, defaults: defaults)
            // 旧版本没有记录过已排通知的 ID；用迁移出的课程直接清掉旧通知。
            if !legacyIdentifiers.isEmpty
            {
                UNUserNotificationCenter.current().removePendingNotificationRequests(
                    withIdentifiers: Array(Set(legacyIdentifiers))
                )
            }
        }
        defaults.set(true, forKey: reminderMigrationKey)
    }

    func isReminderEnabled(
        for courseID: String,
        in semester: CurriculumSemester,
        defaults: UserDefaults = .standard
    ) -> Bool
    {
        enabledCourseIDs(for: semester, defaults: defaults).contains(courseID)
    }

    func toggleReminder(
        for courseID: String,
        in semester: CurriculumSemester,
        enabled: Bool,
        defaults: UserDefaults = .standard
    )
    {
        var selection = loadSelection(defaults: defaults)
        var ids = selection[semester.storageString] ?? []
        if enabled
        {
            ids.insert(courseID)
        }
        else
        {
            ids.remove(courseID)
        }
        if ids.isEmpty
        {
            selection.removeValue(forKey: semester.storageString)
        }
        else
        {
            selection[semester.storageString] = ids
        }
        saveSelection(selection, defaults: defaults)
    }

    /// 课表写入成功后再移动已开启的提醒，保留两个学期的其他选择。
    func moveReminderPreferences(
        for courseIDs: Set<String>, from source: CurriculumSemester, to target: CurriculumSemester,
        defaults: UserDefaults = .standard
    )
    {
        var selection = loadSelection(defaults: defaults)
        let enabled = courseIDs.intersection(selection[source.storageString] ?? [])
        guard !enabled.isEmpty else { return }
        selection[source.storageString]?.subtract(enabled)
        selection[target.storageString, default: []].formUnion(enabled)
        saveSelection(selection, defaults: defaults)
    }

    /// 课程 ID 因更换导入来源而变化时，迁移唯一匹配课程的提醒偏好。
    func replaceReminderPreferences(
        _ mappings: [(old: String, new: String)],
        in semester: CurriculumSemester,
        defaults: UserDefaults = .standard
    )
    {
        guard !mappings.isEmpty else { return }
        var selection = loadSelection(defaults: defaults)
        var ids = selection[semester.storageString] ?? []
        var changed = false
        for mapping in mappings where ids.contains(mapping.old) && mapping.old != mapping.new
        {
            ids.remove(mapping.old)
            ids.insert(mapping.new)
            changed = true
        }
        guard changed else { return }
        selection[semester.storageString] = ids
        saveSelection(selection, defaults: defaults)
    }

    /// 删除课程或时间段前，移除它们保存的提醒偏好。
    ///
    /// 这里故意不立即重排通知：调用方会先更新并保存课表，再统一刷新当前学期提醒，
    /// 避免根据即将删除的旧课表重新创建通知。
    func removeReminderPreferences(
        for courseIDs: Set<String>,
        in semester: CurriculumSemester,
        defaults: UserDefaults = .standard
    )
    {
        guard !courseIDs.isEmpty else { return }

        var selection = loadSelection(defaults: defaults)
        guard var ids = selection[semester.storageString] else { return }
        ids.subtract(courseIDs)
        if ids.isEmpty
        {
            selection.removeValue(forKey: semester.storageString)
        }
        else
        {
            selection[semester.storageString] = ids
        }
        saveSelection(selection, defaults: defaults)
    }

    /// 清除所有学期的提醒选择，配合“清除所有上课提醒”使用。
    func clearAllReminderPreferences(defaults: UserDefaults = .standard)
    {
        saveSelection([:], defaults: defaults)
    }

    private func enabledCourseIDs(for semester: CurriculumSemester, defaults: UserDefaults = .standard) -> Set<String>
    {
        loadSelection(defaults: defaults)[semester.storageString] ?? []
    }

    private func loadSelection(defaults: UserDefaults = .standard) -> [String: Set<String>]
    {
        guard let data = defaults.data(forKey: PreferenceKey.scheduleReminderEnabledCoursesBySemester),
              let decoded = try? JSONDecoder().decode([String: [String]].self, from: data)
        else { return [:] }
        return decoded.mapValues(Set.init)
    }

    private func saveSelection(_ selection: [String: Set<String>], defaults: UserDefaults = .standard)
    {
        let encodable = selection.compactMapValues { $0.isEmpty ? nil : Array($0).sorted() }
        guard let data = try? JSONEncoder().encode(encodable) else { return }
        defaults.set(data, forKey: PreferenceKey.scheduleReminderEnabledCoursesBySemester)
    }

    // MARK: - 通知权限与调度

    func requestPermission()
    {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        { granted, error in
            if let error = error { print("❌ 通知权限请求失败: \(error)") }
            print(granted ? "✅ 通知权限已授权" : "⚠️ 通知权限被拒绝")
        }
    }

    /// iOS 对单个 App 的待触发本地通知有 64 条上限（系统保留最靠前的 64 条，其余静默丢弃）。
    /// 预留余量，只排最近 56 条；每次 App 回前台会重新滚动安排。
    static let maxPendingClassNotifications = 56

    private struct PlannedReminder
    {
        let notifyDate: Date
        let identifier: String
        let content: UNMutableNotificationContent
        let triggerComponents: DateComponents
    }

    /// 只安排当前学期的提醒（最多 56 条，按触发时间排序）。
    /// 切到空学期时不再保留上一学期的通知。
    func rescheduleAllNotifications(
        courses: [Course],
        semesterStart: Date?,
        semester: CurriculumSemester
    )
    {
        let previouslyScheduledIdentifiers = UserDefaults.standard
            .stringArray(forKey: scheduledClassIdentifiersKey) ?? []
        removePendingClassNotifications(previouslyScheduledIdentifiers)

        let enabledIDs = enabledCourseIDs(for: semester)
        guard !enabledIDs.isEmpty,
              let semesterStart,
              !courses.isEmpty
        else
        {
            saveScheduledClassIdentifiers([])
            print("📭 当前学期没有可安排的上课提醒")
            return
        }

        let now = Date()
        let planned = courses
            .filter { enabledIDs.contains($0.id) }
            .flatMap { planReminders(for: $0, semesterStart: semesterStart, now: now) }
            .sorted { $0.notifyDate < $1.notifyDate }
        let limited = Array(planned.prefix(Self.maxPendingClassNotifications))
        let center = UNUserNotificationCenter.current()
        var scheduledIdentifiers: [String] = []
        for reminder in limited
        {
            let trigger = UNCalendarNotificationTrigger(dateMatching: reminder.triggerComponents, repeats: false)
            center.add(UNNotificationRequest(
                identifier: reminder.identifier,
                content: reminder.content,
                trigger: trigger
            ))
            { error in
                if let error = error
                {
                    print("❌ 添加通知失败 [\(reminder.identifier)]: \(error)")
                }
            }
            scheduledIdentifiers.append(reminder.identifier)
        }
        saveScheduledClassIdentifiers(scheduledIdentifiers)
        if planned.count > limited.count
        {
            print("🔔 提醒调度完成：\(limited.count)/\(planned.count) 条（超过 64 条上限，按时间取最近 \(Self.maxPendingClassNotifications) 条）")
        }
        else
        {
            print("🔔 提醒调度完成：为 \(enabledIDs.count) 门当前学期课程安排了 \(limited.count) 条提醒")
        }
    }

    private func planReminders(
        for course: Course,
        semesterStart: Date,
        now: Date
    ) -> [PlannedReminder]
    {
        let calendar = Calendar.school
        var planned: [PlannedReminder] = []
        for item in CourseOccurrence.upcoming(for: [course], semesterStart: semesterStart, now: now)
        {
            let week = item.week
            guard let notifyDate = calendar.date(
                byAdding: .minute, value: -reminderMinutesBefore, to: item.startDate
            ), notifyDate > now else { continue }

            let content = UNMutableNotificationContent()
            content.title = "📚 上课提醒"
            content.body = "\(course.displayName) 即将开始"
            if let room = course.room { content.body += "\n教室：\(room)" }
            content.sound = .default
            content.badge = nil
            content.interruptionLevel = .timeSensitive

            let triggerComponents = calendar.dateComponents(
                [.calendar, .timeZone, .year, .month, .day, .hour, .minute], from: notifyDate
            )
            planned.append(PlannedReminder(
                notifyDate: notifyDate,
                identifier: notificationIdentifier(courseID: course.id, week: week),
                content: content,
                triggerComponents: triggerComponents
            ))
        }
        return planned
    }

    private func notificationIdentifier(courseID: String, week: Int) -> String
    {
        "class_\(courseID)_w\(week)"
    }

    private func notificationIdentifiers(for courses: [Course]) -> [String]
    {
        courses.flatMap { course in
            course.weekList.map { notificationIdentifier(courseID: course.id, week: $0) }
        }
    }

    private func removePendingClassNotifications(_ identifiers: [String])
    {
        guard !identifiers.isEmpty else { return }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: identifiers)
    }

    private func saveScheduledClassIdentifiers(_ identifiers: [String])
    {
        if identifiers.isEmpty
        {
            UserDefaults.standard.removeObject(forKey: scheduledClassIdentifiersKey)
        }
        else
        {
            UserDefaults.standard.set(identifiers, forKey: scheduledClassIdentifiersKey)
        }
    }

    func pendingNotificationCount(completion: @escaping (Int) -> Void)
    {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5)
        {
            UNUserNotificationCenter.current().getPendingNotificationRequests
            { requests in
                let count = requests.filter { $0.identifier.hasPrefix("class_") }.count
                completion(count)
            }
        }
    }

    func cancelAllClassReminders()
    {
        let scheduled = UserDefaults.standard.stringArray(forKey: scheduledClassIdentifiersKey) ?? []
        removePendingClassNotifications(scheduled)
        saveScheduledClassIdentifiers([])

        // 兜底清理由旧版本创建、尚未记录 ID 的课程通知。
        UNUserNotificationCenter.current().getPendingNotificationRequests
        { requests in
            let ids = requests.filter { $0.identifier.hasPrefix("class_") }.map(\.identifier)
            guard !ids.isEmpty else { return }
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ids)
        }
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    )
    {
        completionHandler([.banner, .sound])
    }
}

private extension Int
{
    var nonZero: Int? { self == 0 ? nil : self }
}