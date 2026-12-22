import Foundation
import SwiftUI
import Testing
@testable import shishanyouni

struct SharedRulesTests
{
    private let calendar = Calendar.school

    private func date(_ day: Int, _ hour: Int = 0, _ minute: Int = 0, month: Int = 9, year: Int = 2026) -> Date
    {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    private func course(day: Int = 1, start: Int = 1, end: Int = 1, weeks: Set<Int> = [1]) -> Course
    {
        Course.createManualCourse(name: "高等数学", weekday: day, startPeriod: start, endPeriod: end, weeks: weeks)
    }

    @Test("开学前不能把第一周的课程排到本周，桌面和锁屏只展示 48 小时内的课")
    func firstWeekDoesNotRepeatBeforeSemester()
    {
        var math = course()
        math.shortName = " 高数 "
        let before = date(7, 7)
        let items = NextCourseSync.makeItems(courses: [math], semesterStart: date(14), now: before)
        #expect(items.map(\.startDate) == [date(14, 8)])
        #expect(items.first?.name == "高数")
        #expect(NextCourseWidgetShared.currentOrNextCourse(at: before, in: items) == nil)
        #expect(NextCourseWidgetShared.upcomingCourses(at: date(12, 7, 59), in: items).isEmpty)
        #expect(NextCourseWidgetShared.nextRefreshDate(after: before, in: items) == date(12, 8))
        #expect(NextCourseWidgetShared.upcomingCourses(at: date(12, 8), in: items) == items)
        #expect(NextCourseWidgetShared.nextRefreshDate(after: date(12, 8), in: items) == date(13))
        #expect(NextCourseWidgetShared.nextCountdownRefreshDate(after: date(12, 9), for: items.first) == date(13, 8))
        #expect(items.first?.timeText(relativeTo: date(12, 8)).hasPrefix("后天") == true)
        #expect(items.first?.timeText(relativeTo: date(13)).hasPrefix("明天") == true)
        #expect(items.first?.timeText(relativeTo: date(14)).hasPrefix("今天") == true)
        #expect(NextCourseSync.makeItems(courses: [math], semesterStart: date(14), now: date(14, 7)) == items)
        #expect(NextCourseSync.makeItems(courses: [math], semesterStart: date(14), now: date(21, 7)).isEmpty)
    }

    @Test("上课中仍显示当前课程，下课立即移除，预备铃不改变正式课时")
    func classBoundaries()
    {
        let math = course()
        let items = NextCourseSync.makeItems(courses: [math], semesterStart: date(14), now: date(14, 8, 20))
        #expect(items.first?.startDate == date(14, 8))
        #expect(items.first?.endDate == date(14, 8, 45))
        #expect(NextCourseWidgetShared.currentOrNextCourse(at: date(14, 8), in: items) == items.first)
        #expect(NextCourseWidgetShared.upcomingCourses(at: date(14, 8), in: items).isEmpty)
        #expect(NextCourseWidgetShared.nextRefreshDate(after: date(14, 8), in: items) == date(14, 8, 45))
        #expect(NextCourseWidgetShared.currentOrNextCourse(at: date(14, 8, 45), in: items) == nil)
        #expect(NextCourseSync.makeItems(courses: [math], semesterStart: date(14), now: date(14, 8, 45)).isEmpty)
        let drafts = CurriculumToSystemCalendar.eventDrafts(for: [math], semesterStartDate: date(14), now: date(7))
        #expect(drafts.map(\.startDate) == items.map(\.startDate))
        #expect(drafts.map(\.endDate) == items.map(\.endDate))
    }

    @Test("跳过未排课、重复及非正周次，保留周日和第 90 天")
    func validCourseDates()
    {
        var other = course(day: 0)
        other.shortName = "  "
        #expect(other.displayName == other.name)
        let duplicate = Course(id: "sample", name: "样例", day: 7, start: 1, step: 1, room: nil,
                               teacher: nil, weekList: [-1, 0, 1, 1, 13, 14], weeks: nil, term: nil,
                               colorRandom: 0, customColorHex: nil, isManual: false)
        let items = NextCourseSync.makeItems(courses: [duplicate, other, course(weeks: [])],
                                             semesterStart: date(14), now: date(14))
        #expect(items.map(\.startDate) == [date(20, 8), date(13, 8, month: 12)])
    }

    @Test("同一时段按用户优先级归并，前后相接的课仍分别显示")
    func widgetOverlaps()
    {
        func item(_ id: String, _ start: Int, _ end: Int, _ priority: Int = 0) -> WidgetNextCourse
        {
            WidgetNextCourse(id: id, name: id, startDate: date(14, start), endDate: date(14, end),
                             room: nil, periodText: "", priority: priority)
        }
        let items = [item("A", 8, 10), item("B", 9, 11, 1), item("C", 10, 12), item("D", 12, 13)]
        #expect(NextCourseWidgetShared.upcomingCourses(at: date(14), in: items).map(\.id) == ["B", "D"])
        #expect(NextCourseWidgetShared.currentOrNextCourse(at: date(14, 9), in: items)?.id == "B")
    }

    @Test("开学前可浏览零周和负周，周日到周一跨年也按学校日期换周")
    func weekAndWeekday()
    {
        let timetable = SemesterTimetable(year: 2026, term: 1, startDate: date(14))
        #expect(timetable.academicWeek(on: date(7)) == 0)
        #expect(timetable.academicWeek(on: date(6)) == -1)
        #expect(timetable.weekStartDate(for: 0) == date(7))
        #expect(timetable.currentWeek(on: date(7)) == nil)
        #expect(SemesterTimetable(year: 2026, term: 1).academicWeek(on: date(7)) == nil)
        let start = date(28, month: 12)
        let sunday = date(3, 23, 59, month: 1, year: 2027)
        let monday = sunday.addingTimeInterval(60)
        #expect(TeachingWeek.number(on: sunday, since: start) == 1)
        #expect(TeachingWeek.number(on: monday, since: start) == 2)
        #expect(Weekday.number(on: sunday, calendar: calendar) == 7)
        #expect(Weekday.number(on: monday, calendar: calendar) == 1)
        #expect(Weekday.title(for: 0) == nil)
        #expect(Weekday.title(for: 8) == nil)
        #expect(Weekday.title(for: 7, prefix: "星期") == "星期日")
        #expect(CurriculumSemester(legacyTerm: "2025-12") == CurriculumSemester(year: 2025, term: 2))
    }

    @Test("学期边界、课表迁移和学业查询按学校当地日期切换")
    func schoolTimeZone()
    {
        let start = date(15, month: 8)
        let yesterday = start.addingTimeInterval(-1)
        #expect(CurriculumSemester.inferred(on: yesterday) == CurriculumSemester(year: 2025, term: 2))
        #expect(CurriculumSemester.inferred(on: start) == CurriculumSemester(year: 2026, term: 1))
        #expect(AcademicPeriod.current(on: start).year == 2026)
        #expect(StudyPeriod(username: "20230000", date: start).latestTerm == 1)
        let spring = date(15, month: 1, year: 2027)
        #expect(AcademicPeriod.current(on: spring.addingTimeInterval(-1)).term == 1)
        #expect(AcademicPeriod.current(on: spring).term == 2)
        #expect(StudyPeriod(username: "20230000", date: spring).latestTerm == 2)
    }

    @Test("预备铃高亮与附加节次按可见行切换")
    func highlightedTime()
    {
        #expect(CurriculumClassSchedule.highlightedPeriod(at: date(14, 7, 29)) == nil)
        #expect(CurriculumClassSchedule.highlightedPeriod(at: date(14, 7, 30)) == 1)
        #expect(CurriculumClassSchedule.highlightedPeriod(at: date(14, 8)) == 1)
        #expect(CurriculumClassSchedule.highlightedPeriod(at: date(14, 8, 45)) == 2)
        #expect(CurriculumClassSchedule.highlightedPeriod(at: date(14, 12)) == 13)
        #expect(CurriculumClassSchedule.highlightedPeriod(at: date(14, 18, 15)) == 14)
        #expect(CurriculumClassSchedule.highlightedPeriod(at: date(14, 14), visible: Array(1...12)) == 5)
    }

    @Test("跨中午的连续冲突按用户优先级、节数和导入来源选择")
    func timetableConflicts()
    {
        let morning = course(start: 3, end: 4)
        let bridge = course(start: 4, end: 5)
        var noon = course(start: 13, end: 13)
        noon.priority = 1
        let groups = CurriculumClassSchedule.resolveConflicts(forDay: [noon, morning, bridge, course(start: 6, end: 6)])
        #expect(groups.count == 2)
        #expect(groups.first?.winner.id == noon.id)
        #expect(groups.first?.conflicts.count == 2)
        var imported = course()
        imported.isManual = false
        #expect(CurriculumClassSchedule.resolveConflicts(forDay: [course(), imported]).first?.winner == imported)
        let longer = course(end: 2)
        #expect(CurriculumClassSchedule.resolveConflicts(forDay: [longer, imported]).first?.winner == longer)
    }

    @Test("保留原有 32 色编号，单课自定义色优先于主题和默认配色")
    func palette()
    {
        let palette = "#112233,#445566,#778899"
        #expect(CoursePalette.colors.count == 32)
        #expect(CoursePalette.index(for: "高等数学") == 10)
        #expect(CoursePalette.color(index: 0, customHex: "#AABBCC", palette: palette) == Color(hex: "#AABBCC"))
        #expect(CoursePalette.color(index: -1, customHex: "invalid", palette: palette) == Color(hex: "#778899"))
        #expect(CoursePalette.color(index: -1, customHex: nil, palette: "") == CoursePalette.colors.last)
    }

    @Test("液态玻璃默认开启，注册默认值不会覆盖用户关闭的选择")
    func glassDefault() throws
    {
        let suite = "glass-test-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        PreferenceDefaults.register(in: defaults)
        #expect(defaults.bool(forKey: PreferenceKey.enableLiquidGlassEffect))
        defaults.set(false, forKey: PreferenceKey.enableLiquidGlassEffect)
        PreferenceDefaults.register(in: defaults)
        #expect(!defaults.bool(forKey: PreferenceKey.enableLiquidGlassEffect))
    }

    @Test("考试时间兼容长横线，查询时间按考试、成绩和来源隔离")
    func academicDates() throws
    {
        let json = #"{"kcmc":"高等数学","ksmc":"期末","kssj":"2026-09-14(08:00—10:00)"}"#
        let exam = try JSONDecoder().decode(Exam.self, from: Data(json.utf8))
        let start = try #require(exam.startTime)
        let end = try #require(exam.endTime)
        #expect(end.timeIntervalSince(start) == 7200)
        let academic = Academic(queries: [
            AcademicQuery(year: 2026, term: 1, kind: .exam, source: .direct, updatedAt: start)
        ])
        #expect(academic.lastQuery(kind: .exam, year: 2026, term: 1, source: .direct) == start)
        #expect(academic.lastQuery(kind: .exam, year: nil, term: nil, source: .direct) == start)
        #expect(academic.lastQuery(kind: .grade, year: nil, term: nil, source: .direct) == nil)
        #expect(academic.lastQuery(kind: .exam, year: nil, term: nil, source: .shishanyouni) == nil)
    }

    @Test("体测学年自动滚动，保留旧选择且不重复，年级在九月更新")
    func physicalTestYears()
    {
        let before = date(30, 12, month: 8)
        let after = date(2, 12)
        #expect(PhysicalTestYear.recent(on: before).first == "2025-2026")
        #expect(PhysicalTestYear.recent(on: after, including: "2026-2027").count == 5)
        #expect(PhysicalTestYear.recent(on: after, including: "2020-2021").last == "2020-2021")
        #expect(AccountGrade.title(for: "20230000", at: before, calendar: calendar) == "大三")
        #expect(AccountGrade.title(for: "20230000", at: after, calendar: calendar) == "大四")
    }

    @Test("学业恢复具体学期，选择全部后清除筛选，异常学期不会出现在菜单中")
    @MainActor func savedAcademicPeriod() throws
    {
        let suite = "academic-period.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let key = PreferenceKey.academicPeriod
        let selection = AppStorage<AcademicPeriod?>(key, store: defaults)
        #expect(selection.wrappedValue == nil)
        for term in 1...2 {
            let period = AcademicPeriod(year: 2025, term: term)
            selection.wrappedValue = period
            #expect(AppStorage<AcademicPeriod?>(key, store: defaults).wrappedValue == period)
        }
        selection.wrappedValue = nil
        #expect(AppStorage<AcademicPeriod?>(key, store: defaults).wrappedValue == nil)
        for invalid in ["", "2025", "2025--1", "2025-0", "2025-12", "bad-2"] {
            #expect(AcademicPeriod(rawValue: invalid) == nil)
        }
    }

    @Test("空教室恢复教学楼、栋号和楼层，不沿用旧日期或无效位置")
    func savedClassroomLocation() throws
    {
        let suite = "classroom-location.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(ClassroomQuery.withSavedLocation(from: defaults).siteName == "三教A1")
        for building in ClassroomQuery.buildings {
            var query = ClassroomQuery(selectedDate: .distantPast, selectedBuilding: building)
            for wing in query.availableWings {
                query.selectedWing = wing
                query.selectedFloor = query.maxFloor
                query.saveLocation(to: defaults)
                let restored = ClassroomQuery.withSavedLocation(from: defaults)
                #expect(restored.siteName == query.siteName)
                #expect(restored.displayLocation == query.displayLocation)
                #expect(restored.selectedDate != query.selectedDate)
            }
        }
        let invalid = ClassroomQuery(selectedBuilding: "四教", selectedWing: "Z", selectedFloor: 9)
        invalid.saveLocation(to: defaults)
        #expect(ClassroomQuery.withSavedLocation(from: defaults).siteName == "四教A4")
        ClassroomQuery(selectedBuilding: "无效位置").saveLocation(to: defaults)
        #expect(ClassroomQuery.withSavedLocation(from: defaults).siteName == "三教A1")
    }

    @Test("空教室切换教学楼后，楼栋和楼层随查询条件同步")
    func classroomLocation()
    {
        var query = ClassroomQuery(selectedDate: date(14), selectedFloor: 5)
        #expect(query.siteName == "三教A5")
        #expect(query.dateString == "2026-09-14")
        query.selectedBuilding = "襄阳校区二教"
        query.validateLocation()
        #expect(query.siteName == "襄阳校区二教2")
        query.selectedBuilding = "四教"
        query.validateLocation()
        #expect(query.displayLocation == "四教A栋2楼")
        #expect(query.maxFloor == 4)
    }

    @Test("表单编码保留顺序、重复键和原有转义规则")
    func formEncoding()
    {
        let body = HTTPForm.data([("a", "中 文+&"), ("a", "-_.~"), ("b=c", "")])
        #expect(String(decoding: body, as: UTF8.self) == "a=%E4%B8%AD%20%E6%96%87%2B%26&a=-_.~&b%3Dc=")
    }
}
