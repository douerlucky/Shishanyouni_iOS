import Foundation

/// 首页、下节课、提醒与导出都从课程实际周次生成日期。浏览课表时的兜底周次不参与排课。
struct CourseOccurrence
{
    let course: Course
    let week: Int
    let startDate: Date
    let endDate: Date

    static func upcoming(
        for courses: [Course], semesterStart: Date, now: Date,
        through lastDay: Date? = nil, calendar: Calendar = .school
    ) -> [CourseOccurrence]
    {
        guard let monday = TeachingWeek.monday(of: semesterStart, calendar: calendar) else { return [] }
        let today = calendar.startOfDay(for: now)
        var result: [CourseOccurrence] = []
        for course in courses where course.hasScheduledTime
        {
            for week in course.parsedWeeks.sorted() where week > 0
            {
                guard week <= Int.max / 7,
                      let day = calendar.date(byAdding: .day, value: (week - 1) * 7 + course.day - 1, to: monday),
                      day >= today else { continue }
                if let lastDay, day > lastDay { break }
                guard let range = dateRange(for: course, on: day, calendar: calendar),
                      range.endDate > now else { continue }
                result.append(CourseOccurrence(
                    course: course, week: week, startDate: range.startDate, endDate: range.endDate
                ))
            }
        }
        return result
    }

    private static func dateRange(
        for course: Course,
        on classDate: Date,
        calendar: Calendar
    ) -> (startDate: Date, endDate: Date)?
    {
        guard let startPeriod = CurriculumClassSchedule.period(number: course.start),
              let endPeriod = CurriculumClassSchedule.period(number: course.endPeriod)
        else { return nil }

        guard let startDate = calendar.date(bySettingHour: startPeriod.startHour, minute: startPeriod.startMinute,
                                            second: 0, of: classDate),
              let endDate = calendar.date(bySettingHour: endPeriod.endHour, minute: endPeriod.endMinute,
                                          second: 0, of: classDate),
              endDate > startDate else { return nil }
        return (startDate, endDate)
    }
}
