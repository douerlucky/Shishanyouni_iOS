//
//  CurriculumToSystemCalendar.swift
//  shishanyouni
//
//  Created by douer_lucky on 2026/9/11.
//

import EventKit
import Foundation

/// 课表导入系统日历时可能出现的业务错误。
enum CurriculumSystemCalendarError: LocalizedError
{
    case calendarAccessDenied
    case noWritableCalendarSource
    case noUpcomingCourses
    case calendarAlreadyImported(String)
    case noImportedCalendar
    case eventStoreError(String)

    var errorDescription: String?
    {
        switch self
        {
        case .calendarAccessDenied:
            return "没有获得系统日历权限。请在系统设置中允许访问日历后重试。"
        case .noWritableCalendarSource:
            return "没有找到可用于创建课表日历的系统日历账户。"
        case .noUpcomingCourses:
            return "从现在到学期结束没有可导入的课程安排。"
        case let .calendarAlreadyImported(title):
            return "本学期课程已经导入到“\(title)”。如需更新，请先删除旧的课表日历。"
        case .noImportedCalendar:
            return "没有找到由狮山有你创建的课表日历。"
        case let .eventStoreError(message):
            return message
        }
    }
}

/// 只负责课表与系统日历之间的读写。
/// IAP 判断和页面弹窗由 AllCurriculumSetting 负责。
enum CurriculumToSystemCalendar
{
    /// UserDefaults key 的前缀，不是用户在系统日历中看到的标题。
    private static let calendarIdentifierKeyPrefix = "curriculumSystemCalendarIdentifier"

    /// 旧日历按开学月份区分春秋季。保留 8 月的秋季键以便找回已有日历。
    private static func semesterInfo(for start: Date) -> (year: String, autumn: Bool)
    {
        let calendar = Calendar.school
        let autumn = calendar.component(.month, from: start) >= 8
        let first = calendar.component(.year, from: start) - (autumn ? 0 : 1)
        return ("\(first)-\(first + 1)", autumn)
    }

    static func calendarTitle(for semesterStartDate: Date) -> String
    {
        let semester = semesterInfo(for: semesterStartDate)
        return "狮山有你 · \(semester.year) \(semester.autumn ? "秋季" : "春季")课表"
    }

    private static func calendarIdentifierKey(for semesterStartDate: Date) -> String
    {
        let semester = semesterInfo(for: semesterStartDate)
        return "\(calendarIdentifierKeyPrefix).\(semester.year).\(semester.autumn ? "fall" : "spring")"
    }

    /// 取回当前学期由 App 创建的专属课表日历。
    static func savedCalendar(in store: EKEventStore, semesterStartDate: Date) -> EKCalendar?
    {
        guard let identifier = UserDefaults.standard.string(
            forKey: calendarIdentifierKey(for: semesterStartDate)
        ) else { return nil }
        return store.calendar(withIdentifier: identifier)
    }

    private static func saveCalendarIdentifier(_ identifier: String, semesterStartDate: Date)
    {
        UserDefaults.standard.set(
            identifier,
            forKey: calendarIdentifierKey(for: semesterStartDate)
        )
    }

    private static func clearSavedCalendarIdentifier(semesterStartDate: Date)
    {
        UserDefaults.standard.removeObject(forKey: calendarIdentifierKey(for: semesterStartDate))
    }

    /// 找回已创建的课表日历；第一次使用时创建一个新的专属日历。
    static func createOrGetCalendar(in store: EKEventStore, semesterStartDate: Date) throws -> EKCalendar
    {
        if let savedCalendar = savedCalendar(in: store, semesterStartDate: semesterStartDate)
        {
            return savedCalendar
        }

        guard let source = store.defaultCalendarForNewEvents?.source
            ?? store.calendars(for: .event)
                .first(where: { $0.allowsContentModifications })?.source
        else { throw CurriculumSystemCalendarError.noWritableCalendarSource }

        let calendar = EKCalendar(for: .event, eventStore: store)
        calendar.title = calendarTitle(for: semesterStartDate)
        calendar.source = source

        do { try store.saveCalendar(calendar, commit: true) }
        catch
        {
            throw CurriculumSystemCalendarError.eventStoreError(
                "创建课表日历失败：\(error.localizedDescription)"
            )
        }

        saveCalendarIdentifier(calendar.calendarIdentifier, semesterStartDate: semesterStartDate)
        return calendar
    }

    /// 把所有 Course 展开成每一次真实上课的事件草稿。
    /// now 允许测试传入固定时间；正式使用时默认取当前时间。
    static func eventDrafts(
        for courses: [Course],
        semesterStartDate: Date,
        now: Date = Date(),
        calendar: Calendar = .school
    ) -> [CourseOccurrence]
    {
        CourseOccurrence.upcoming(
            for: courses, semesterStart: semesterStartDate, now: now, calendar: calendar
        ).sorted
        {
            if $0.startDate != $1.startDate { return $0.startDate < $1.startDate }
            return $0.course.name.localizedStandardCompare($1.course.name) == .orderedAscending
        }
    }

    /// 请求权限后，将本学期尚未结束的课程写入专属系统日历。
    /// 已经导入过时拒绝再次写入，避免重复事件；如需更新，先删除旧日历。
    static func importCourses(
        in store: EKEventStore,
        courses: [Course],
        semesterStartDate: Date,
        now: Date = Date()
    ) async throws -> Int
    {
        guard try await store.requestFullAccessToEvents()
        else { throw CurriculumSystemCalendarError.calendarAccessDenied }

        let drafts = eventDrafts(
            for: courses,
            semesterStartDate: semesterStartDate,
            now: now
        )
        guard !drafts.isEmpty else { throw CurriculumSystemCalendarError.noUpcomingCourses }

        if let existingCalendar = savedCalendar(in: store, semesterStartDate: semesterStartDate)
        {
            throw CurriculumSystemCalendarError.calendarAlreadyImported(existingCalendar.title)
        }

        let calendar = try createOrGetCalendar(in: store, semesterStartDate: semesterStartDate)

        do
        {
            for draft in drafts
            {
                let event = EKEvent(eventStore: store)
                event.title = draft.course.displayName
                event.startDate = draft.startDate
                event.endDate = draft.endDate
                event.calendar = calendar
                event.location = draft.course.room
                event.notes = eventNotes(for: draft)
                event.alarms = []

                do { try store.save(event, span: .thisEvent, commit: false) }
                catch
                {
                    throw CurriculumSystemCalendarError.eventStoreError(
                        "保存“\(draft.course.name)”失败：\(error.localizedDescription)"
                    )
                }
            }

            do { try store.commit() }
            catch
            {
                throw CurriculumSystemCalendarError.eventStoreError(
                    "提交课程日历失败：\(error.localizedDescription)"
                )
            }
        }
        catch
        {
            // 中途失败时删除刚创建的专属日历，避免留下半套课表。
            try? store.removeCalendar(calendar, commit: true)
            clearSavedCalendarIdentifier(semesterStartDate: semesterStartDate)
            throw error
        }

        return drafts.count
    }

    /// 删除当前学期由 App 创建的专属课表日历。
    /// 不检查 IAP，会员到期后仍应允许用户删除自己的数据。
    static func deleteImportedCalendar(
        in store: EKEventStore,
        semesterStartDate: Date
    ) async throws -> String
    {
        guard try await store.requestFullAccessToEvents()
        else { throw CurriculumSystemCalendarError.calendarAccessDenied }

        guard let calendar = savedCalendar(in: store, semesterStartDate: semesterStartDate)
        else
        {
            clearSavedCalendarIdentifier(semesterStartDate: semesterStartDate)
            throw CurriculumSystemCalendarError.noImportedCalendar
        }

        let title = calendar.title
        do { try store.removeCalendar(calendar, commit: true) }
        catch
        {
            throw CurriculumSystemCalendarError.eventStoreError(
                "删除课表日历失败：\(error.localizedDescription)"
            )
        }

        clearSavedCalendarIdentifier(semesterStartDate: semesterStartDate)
        return title
    }

    private static func eventNotes(for draft: CourseOccurrence) -> String
    {
        var lines = [
            "由狮山有你导入",
            "第\(draft.week)周 · \(Weekday.title(for: draft.course.day) ?? "未排课") · \(CurriculumClassSchedule.periodText(start: draft.course.start, end: draft.course.endPeriod))"
        ]

        if let teacher = draft.course.teacher,
           !teacher.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        {
            lines.append("教师：\(teacher)")
        }

        return lines.joined(separator: "\n")
    }
}
