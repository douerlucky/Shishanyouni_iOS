import Foundation
import Testing
@testable import shishanyouni

@MainActor
struct CurriculumSemesterTests
{
    // MARK: - 学期标识

    @Test("课表和学业共用一、二学期简称，保留本地存储格式")
    func semesterTitles()
    {
        let first = CurriculumSemester(year: 2026, term: 1)
        let second = CurriculumSemester(year: 2026, term: 2)
        #expect(first.title == "2026-2027 第一学期")
        #expect(second.title == "2026-2027 第二学期")
        #expect(first.shortTitle == "26–27 一")
        #expect(second.shortTitle == "26–27 二")
        for semester in [first, second] {
            let period = AcademicPeriod(year: semester.year, term: semester.term)
            #expect(period.title == semester.shortTitle)
            #expect(period.rawValue == semester.storageString)
        }
    }

    @Test("按学校时区在 1 月 15 日和 8 月 15 日零点切换学期")
    func infersSemesterAtTermBoundaries()
    {
        let calendar = Calendar.school

        #expect(CurriculumSemester.inferred(on: date(2025, 9, 1, calendar: calendar), calendar: calendar)
            == CurriculumSemester(year: 2025, term: 1))
        #expect(CurriculumSemester.inferred(on: date(2025, 12, 31, calendar: calendar), calendar: calendar)
            == CurriculumSemester(year: 2025, term: 1))
        #expect(CurriculumSemester.inferred(on: date(2026, 1, 14, hour: 23, calendar: calendar), calendar: calendar)
            == CurriculumSemester(year: 2025, term: 1))
        #expect(CurriculumSemester.inferred(on: date(2026, 1, 15, hour: 0, calendar: calendar), calendar: calendar)
            == CurriculumSemester(year: 2025, term: 2))
        #expect(CurriculumSemester.inferred(on: date(2026, 8, 14, hour: 23, calendar: calendar), calendar: calendar)
            == CurriculumSemester(year: 2025, term: 2))
        #expect(CurriculumSemester.inferred(on: date(2026, 8, 15, hour: 0, calendar: calendar), calendar: calendar)
            == CurriculumSemester(year: 2026, term: 1))
    }

    @Test("旧版本地 term 值能映射到统一的 CurriculumSemester")
    func mapsLegacyTermValues()
    {
        #expect(CurriculumSemester(legacyTerm: "2025-1") == CurriculumSemester(year: 2025, term: 1))
        #expect(CurriculumSemester(legacyTerm: "2025-2") == CurriculumSemester(year: 2025, term: 2))
        #expect(CurriculumSemester(legacyTerm: "2025-3") == CurriculumSemester(year: 2025, term: 1))
        #expect(CurriculumSemester(legacyTerm: "2025-12") == CurriculumSemester(year: 2025, term: 2))
        #expect(CurriculumSemester(legacyTerm: nil) == nil)
        #expect(CurriculumSemester(legacyTerm: "unknown") == nil)
    }

    @Test("2023 级在 2026 年 12 月只能选择四个学年的前七个学期")
    func onlyStartedSemesters()
    {
        let calendar = Calendar.school
        func options(_ year: Int, _ month: Int, _ day: Int, duration: Int = 5) -> [String]
        {
            let period = StudyPeriod(username: "2023XXX", duration: duration,
                                     date: date(year, month, day, calendar: calendar), calendar: calendar)
            return CurriculumSemester.candidates(in: period).map(\.storageString)
        }
        let seven = ["2023-1", "2023-2", "2024-1", "2024-2", "2025-1", "2025-2", "2026-1"]
        #expect(options(2026, 12, 19) == seven)
        #expect(options(2027, 1, 14) == seven)
        #expect(options(2027, 1, 15) == seven + ["2026-2"])
        #expect(options(2027, 8, 14) == seven + ["2026-2"])
        #expect(options(2027, 8, 15) == seven + ["2026-2", "2027-1"])
        for length in 2...5
        {
            let all = options(2030, 9, 1, duration: length)
            #expect(all.count == 2 * length)
            #expect(all.last == "\(2023 + length - 1)-2")
        }
    }

    @Test("学号无效时按最近学年回退，学制异常不生成未来学期")
    func unknownEnrollment()
    {
        for id in ["", "guest", "2099XXX", "99"]
        {
            let period = StudyPeriod(username: id, duration: 0, date: date(2026, 12, 19))
            #expect(period.years == [2022, 2023, 2024, 2025, 2026])
            #expect(period.terms(in: 2026) == [1])
            #expect(period.terms(in: 2027).isEmpty)
            #expect(!period.contains(year: 2025, term: 3))
        }
    }

    @Test("变更学制只限制选择，自动模式等待新学期开学日，手选历史学期不随日期跳动")
    func studyDurationChanges() throws
    {
        let suite = "CurriculumSemesterTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let today = date(2026, 12, 19)
        defaults.set(2027, forKey: PreferenceKey.curriculumCurrentYear)
        defaults.set(1, forKey: PreferenceKey.curriculumCurrentTerm)
        let store = CurriculumStore(defaults: defaults, migrateLegacy: false, now: { today },
                                    currentTimetableSync: { _, _, _ in })
        let fall = CurriculumSemester(year: 2026, term: 1)
        let spring = CurriculumSemester(year: 2026, term: 2)
        #expect(store.currentSemester == fall)
        #expect(store.isUsingAutomaticSemester)
        store.updateStudyPeriod(StudyPeriod(username: "2023XXX", date: today))
        store.saveCourses([makeCourse(id: "cached", name: "数学", term: "2026-2")], for: spring)
        #expect(store.availableSemesters.count == 7)
        #expect(store.availableSemesters.first == fall)
        #expect(!store.setCurrentSemester(spring))
        #expect(!store.setCurrentSemester(.init(year: 2022, term: 1)))
        #expect(store.setCurrentSemester(.init(year: 2025, term: 2)))
        #expect(store.setCurrentSemester(fall))
        #expect(store.currentSemester == fall)
        store.updateStudyPeriod(StudyPeriod(username: "2023XXX", duration: 2, date: today))
        #expect(store.currentSemester == CurriculumSemester(year: 2024, term: 2))
        #expect(store.isUsingAutomaticSemester)
        #expect(store.availableSemesters.count == 4)
        // 自动模式不会只因日期进入新学期就切换，必须先导入并确认开学日期。
        store.updateStudyPeriod(StudyPeriod(username: "2023XXX", date: date(2027, 2, 1)))
        #expect(store.currentSemester == CurriculumSemester(year: 2024, term: 2))
        #expect(store.currentTimetable == nil)
        #expect(store.replaceImportedCourses(
            [makeCourse(id: "cached", name: "数学", term: "2026-12")],
            for: spring,
            semesterStart: date(2027, 2, 22),
            source: .direct
        ))
        #expect(store.currentSemester == spring)
        #expect(store.currentTimetable?.courses.first?.id == "cached")
        #expect(store.setCurrentSemester(fall))
        store.updateStudyPeriod(StudyPeriod(username: "2023XXX", date: date(2027, 9, 1)))
        #expect(store.currentSemester == fall)
        #expect(store.availableSemesters.first == CurriculumSemester(year: 2027, term: 1))
    }

    @Test("旧来源值 academic 解码为学校直连 direct")
    func decodesLegacyImportSource()
    {
        let legacy = try? JSONDecoder().decode(CurriculumImportSource.self, from: Data(#""academic""#.utf8))
        #expect(legacy == .direct)

        let current = try? JSONDecoder().decode(CurriculumImportSource.self, from: Data(#""direct""#.utf8))
        #expect(current == .direct)
        let encoded = try? JSONEncoder().encode(CurriculumImportSource.direct)
        #expect(encoded.flatMap { String(data: $0, encoding: .utf8) } == #""direct""#)
    }

    // MARK: - 教学周

    @Test("当前教学周按学校日历计算，缺开学日期或超范围时为空")
    func calculatesCurrentWeekWithinTeachingWeeks()
    {
        let calendar = Calendar.school
        let semesterStart = date(2025, 9, 1, hour: 0, calendar: calendar)
        let timetable = SemesterTimetable(
            semester: CurriculumSemester(year: 2025, term: 1),
            startDate: semesterStart,
            totalWeeks: 18
        )

        #expect(timetable.currentWeek(on: date(2025, 9, 1, calendar: calendar), calendar: calendar) == 1)
        #expect(timetable.currentWeek(on: date(2025, 9, 7, calendar: calendar), calendar: calendar) == 1)
        #expect(timetable.currentWeek(on: date(2025, 9, 8, calendar: calendar), calendar: calendar) == 2)
        #expect(timetable.currentWeek(on: date(2025, 8, 31, calendar: calendar), calendar: calendar) == nil)
        #expect(timetable.currentWeek(on: date(2026, 1, 5, calendar: calendar), calendar: calendar) == nil)

        #expect(timetable.weekStartDate(for: 1, calendar: calendar) == semesterStart)
        #expect(timetable.weekStartDate(for: 2, calendar: calendar)
            == date(2025, 9, 8, hour: 0, calendar: calendar))
        #expect(timetable.weekStartDate(for: 0, calendar: calendar)
            == date(2025, 8, 25, hour: 0, calendar: calendar))

        #expect(SemesterTimetable(semester: CurriculumSemester(year: 2025, term: 1)).currentWeek(on: Date()) == nil)
    }

    @Test("周菜单按整学期排课推算，重导可以变短，手动课可以临时延长")
    func weekRangeFollowsImportedSchedule() throws
    {
        let suite = "CurriculumSemesterTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = CurriculumStore(defaults: defaults, migrateLegacy: false, currentTimetableSync: { _, _, _ in })
        let semester = CurriculumSemester(year: 2025, term: 1)
        let short = makeCourse(id: "short", name: "数学", weeks: [1, 3, 16])
        let long = makeCourse(id: "long", name: "实习", weeks: [18, 22])
        let extra = makeCourse(id: "extra", name: "自习", weeks: [23], isManual: true)

        #expect(store.replaceImportedCourses([long, short], for: semester, semesterStart: date(2025, 9, 1), source: .direct))
        #expect(store.timetable(for: semester)?.effectiveTotalWeeks == 22)
        #expect(store.replaceImportedCourses([short], for: semester, semesterStart: nil, source: .shishanyouni))
        #expect(store.timetable(for: semester)?.effectiveTotalWeeks == 16)
        #expect(store.saveCourses([short, extra], for: semester))
        #expect(store.timetable(for: semester)?.effectiveTotalWeeks == 23)
        #expect(store.saveCourses([short], for: semester))
        let restored = CurriculumStore(defaults: defaults, migrateLegacy: false, currentTimetableSync: { _, _, _ in })
        let timetable = try #require(restored.timetable(for: semester))
        #expect(timetable.effectiveTotalWeeks == 16)
        #expect(timetable.currentWeek(on: date(2025, 12, 21)) == 16)
        #expect(timetable.currentWeek(on: date(2025, 12, 22)) == nil)
        #expect(timetable.currentWeek(on: date(2025, 12, 22), includingBreaks: true) == 17)
        #expect(timetable.selectableWeeks(on: date(2025, 12, 21)) == 1 ... 16)
        #expect(timetable.selectableWeeks(on: date(2025, 12, 22)) == 1 ... 17)
        #expect(timetable.selectableWeeks(on: date(2026, 3, 2)) == 1 ... 16)
    }

    @Test("旧导入的 20 周占位值可缩短，明确周数和没有整学期数据的课表保留原值")
    func handlesLegacyAndUnknownWeekCounts()
    {
        let semester = CurriculumSemester(year: 2025, term: 1)
        let course = makeCourse(id: "short", name: "英语", weeks: [1, 18])
        let manual = makeCourse(id: "manual", name: "自习", weeks: [1, 2], isManual: true)
        let legacy = SemesterTimetable(semester: semester, courses: [course], importSource: .direct)
        #expect(legacy.effectiveTotalWeeks == 18)
        #expect(SemesterTimetable(semester: semester, totalWeeks: 19, courses: [course]).effectiveTotalWeeks == 19)
        #expect(SemesterTimetable(semester: semester, courses: [manual]).effectiveTotalWeeks == SemesterTimetable.defaultTotalWeeks)
        #expect(SemesterTimetable(semester: semester).effectiveTotalWeeks == SemesterTimetable.defaultTotalWeeks)
        #expect(legacy.dates(forWeek: 1).isEmpty)
    }

    @Test("可浏览开学前十周以外、跨年和学期结束后的日期，本周只在对应学期标记")
    func browsesDatesOutsideTeachingWeeks()
    {
        let timetable = SemesterTimetable(year: 2025, term: 1, startDate: date(2025, 9, 1), totalWeeks: 18)
        let other = SemesterTimetable(year: 2024, term: 1, startDate: date(2024, 9, 2), totalWeeks: 18)
        let today = date(2025, 12, 31)
        #expect(timetable.currentWeek(on: today) == 18)
        #expect(other.currentWeek(on: today, includingBreaks: true) == nil)
        let spring = SemesterTimetable(year: 2025, term: 2, startDate: date(2026, 3, 2))
        #expect(spring.currentWeek(on: date(2026, 2, 16), includingBreaks: true) == -1)
        #expect(spring.currentWeek(on: date(2026, 2, 16)) == nil)
        #expect(timetable.dates(forWeek: 18).first == date(2025, 12, 29, hour: 0))
        #expect(timetable.dates(forWeek: 18).last == date(2026, 1, 4, hour: 0))
        for week in [-52, -10, 0, 1, 18, 19, 52]
        {
            let days = timetable.dates(forWeek: week)
            #expect(days.count == 7)
            #expect(days.allSatisfy { timetable.academicWeek(on: $0) == week })
        }
    }

    // MARK: - 存储与切换

    @Test("旧版单课表按学期迁移，连续启动不重复")
    func migratesLegacyTimetableOnce() throws
    {
        let suite = "CurriculumSemesterTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let fall = CurriculumSemester(year: 2025, term: 1)
        let spring = CurriculumSemester(year: 2025, term: 2)
        let legacyCourses = [
            makeCourse(id: "fall-direct", name: "高等数学", weeks: [1, 2, 3], term: "2025-3"),
            makeCourse(id: "fall-backend", name: "大学英语", day: 2, start: 3, term: "2025-1"),
            makeCourse(id: "legacy-manual", name: "自习", day: 3, start: 5, step: 1,
                       weeks: [1], term: nil, isManual: true),
            makeCourse(id: "spring", name: "大学物理", day: 4, start: 1, weeks: [1, 2], term: "2025-12"),
        ]
        defaults.set(try JSONEncoder().encode(legacyCourses), forKey: PreferenceKey.legacyCourses)
        defaults.set(date(2025, 9, 1, hour: 0).timeIntervalSince1970,
                     forKey: PreferenceKey.semesterStartDateTimestamp)

        let firstStore = CurriculumStore(
            defaults: defaults,
            now: { [self] in date(2026, 1, 14) },
            currentTimetableSync: { _, _, _ in }
        )

        #expect(firstStore.isUsingAutomaticSemester)
        #expect(firstStore.currentSemester == CurriculumSemester(year: 2025, term: 1))
        #expect(firstStore.semesters.map(\.semester) == [fall, spring])
        let migratedFall = try #require(firstStore.timetable(for: fall))
        #expect(migratedFall.year == 2025)
        #expect(migratedFall.term == 1)
        #expect(Set(migratedFall.courses.map(\.id))
            == ["fall-direct", "fall-backend", "legacy-manual"])
        #expect(migratedFall.startDate == date(2025, 9, 1, hour: 0))
        #expect(migratedFall.totalWeeks >= SemesterTimetable.defaultTotalWeeks)

        let migratedSpring = try #require(firstStore.timetable(for: spring))
        #expect(migratedSpring.year == 2025)
        #expect(migratedSpring.term == 2)
        #expect(migratedSpring.courses.map(\.id) == ["spring"])
        #expect(migratedSpring.startDate == nil)
        #expect(defaults.data(forKey: PreferenceKey.legacyCourses) != nil)
        #expect(defaults.bool(forKey: CurriculumStore.legacyMigrationKey))

        let secondStore = CurriculumStore(
            defaults: defaults,
            now: { [self] in date(2026, 1, 14) },
            currentTimetableSync: { _, _, _ in }
        )
        #expect(secondStore.semesters.map(\.semester) == [fall, spring])
        #expect(secondStore.timetable(for: fall)?.courses.count == 3)
        #expect(secondStore.timetable(for: spring)?.courses.count == 1)
    }

    @Test("首次迁移时手动课跟随唯一的学校学期，不由过早的开学日期拆开")
    func migratesManualCourseWithSchoolCourses() throws
    {
        let suite = "CurriculumSemesterTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let manual = makeCourse(id: "manual", name: "自习", isManual: true)
        let imported = makeCourse(id: "math", name: "数学", term: "2026-3")
        defaults.set(try JSONEncoder().encode([manual, imported]), forKey: PreferenceKey.legacyCourses)
        let start = date(2026, 8, 10, hour: 0)
        defaults.set(start.timeIntervalSince1970, forKey: PreferenceKey.semesterStartDateTimestamp)

        let store = CurriculumStore(defaults: defaults, now: { self.date(2026, 8, 31) },
                                    currentTimetableSync: { _, _, _ in })
        #expect(store.semesters.count == 1)
        #expect(store.currentTimetable?.courses == [imported, manual])
        #expect(store.currentTimetable?.startDate == start)
    }

    @Test("修正 1.8 八月底错归的手动课和开学日，保留编辑、其他课程、提醒和原始备份")
    func repairsAugustMigrationOnce() throws
    {
        let suite = "CurriculumSemesterTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let spring = CurriculumSemester(year: 2025, term: 2)
        let fall = CurriculumSemester(year: 2026, term: 1)
        let start = date(2026, 8, 31, hour: 0)
        let manual = makeCourse(id: "legacy", name: "手动课", isManual: true)
        let imported = makeCourse(id: "math", name: "数学", term: "2026-1")
        let removed = makeCourse(id: "removed", name: "已删除", isManual: true)
        let backup = try JSONEncoder().encode([manual, imported, removed])
        defaults.set(backup, forKey: PreferenceKey.legacyCourses)
        let edited = makeCourse(id: "legacy", name: "手动课", day: 4, weeks: [2, 4], isManual: true,
                                shortName: "自习", customColorHex: "#123456", priority: 1)
        let other = makeCourse(id: "later", name: "之前新加的课", isManual: true)
        let tables = [
            SemesterTimetable(semester: spring, startDate: start, courses: [edited, other]),
            SemesterTimetable(semester: fall, courses: [imported], importSource: .direct),
        ]
        defaults.set(try JSONEncoder().encode(tables), forKey: CurriculumStore.storageKey)
        defaults.set(true, forKey: CurriculumStore.legacyMigrationKey)
        let reminders = CurriculumNotificationManager.shared
        for id in [manual.id, other.id] {
            reminders.toggleReminder(for: id, in: spring, enabled: true, defaults: defaults)
        }

        let store = CurriculumStore(defaults: defaults, now: { self.date(2026, 12, 22) },
                                    currentTimetableSync: { _, _, _ in })
        #expect(store.timetable(for: spring)?.courses == [other])
        #expect(store.timetable(for: spring)?.startDate == nil)
        #expect(store.currentTimetable?.courses == [imported, edited])
        #expect(store.currentTimetable?.startDate == start)
        #expect(store.currentTimetable?.importSource == .direct)
        #expect(reminders.isReminderEnabled(for: manual.id, in: fall, defaults: defaults))
        #expect(!reminders.isReminderEnabled(for: manual.id, in: spring, defaults: defaults))
        #expect(reminders.isReminderEnabled(for: other.id, in: spring, defaults: defaults))
        #expect(defaults.data(forKey: PreferenceKey.legacyCourses) == backup)

        let restored = CurriculumStore(defaults: defaults, currentTimetableSync: { _, _, _ in })
        #expect(restored.semesters == store.semesters)
    }

    @Test("只有手动课程的旧表也能按一月开学日纠正，不覆盖目标学期已确认的日期")
    func repairsJanuaryMigrationWithoutImportedCourses() throws
    {
        let suite = "CurriculumSemesterTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let manual = makeCourse(id: "winter", name: "实验", isManual: true)
        let confirmed = date(2027, 2, 22, hour: 0)
        let tables = [
            SemesterTimetable(year: 2026, term: 1, startDate: date(2027, 1, 25, hour: 0), courses: [manual]),
            SemesterTimetable(year: 2026, term: 2, startDate: confirmed),
        ]
        defaults.set(try JSONEncoder().encode([manual]), forKey: PreferenceKey.legacyCourses)
        defaults.set(try JSONEncoder().encode(tables), forKey: CurriculumStore.storageKey)
        defaults.set(true, forKey: CurriculumStore.legacyMigrationKey)
        let store = CurriculumStore(defaults: defaults, now: { self.date(2027, 1, 25) },
                                    currentTimetableSync: { _, _, _ in })
        #expect(store.currentTimetable?.courses == [manual])
        #expect(store.currentTimetable?.startDate == confirmed)
        #expect(store.timetable(for: tables[0].semester)?.courses.isEmpty == true)
    }

    @Test("已补录同名同时段课程时保留双方记录，删除补录后重启也不再自动移动")
    func leavesRecreatedCourseAlone() throws
    {
        let suite = "CurriculumSemesterTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let original = makeCourse(id: "original", name: "实验", isManual: true)
        let recreated = makeCourse(id: "recreated", name: "实验", isManual: true)
        let tables = [
            SemesterTimetable(year: 2025, term: 2, startDate: date(2026, 8, 31), courses: [original]),
            SemesterTimetable(year: 2026, term: 1, courses: [recreated]),
        ]
        defaults.set(try JSONEncoder().encode([original]), forKey: PreferenceKey.legacyCourses)
        defaults.set(try JSONEncoder().encode(tables), forKey: CurriculumStore.storageKey)
        defaults.set(true, forKey: CurriculumStore.legacyMigrationKey)
        let store = CurriculumStore(defaults: defaults, now: { self.date(2026, 12, 22) },
                                    currentTimetableSync: { _, _, _ in })
        #expect(store.semesters == tables)
        let group = try #require([original].groupedForCourseManagement().first)
        #expect(throws: CurriculumStore.CourseEditError.duplicate) {
            try store.saveCourseGroup(group.courses, replacing: group, from: tables[0].semester, to: tables[1].semester)
        }
        #expect(store.semesters == tables)
        #expect(store.saveCourses([], for: tables[1].semester))
        let restored = CurriculumStore(defaults: defaults, currentTimetableSync: { _, _, _ in })
        #expect(restored.semesters == store.semesters)
    }

    @Test("无法自动判断时可手动移回整门课，其他学期和学校课程不受影响")
    func movesManualGroupWithReminders() throws
    {
        let suite = "CurriculumSemesterTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let spring = CurriculumSemester(year: 2025, term: 2)
        let fall = CurriculumSemester(year: 2026, term: 1)
        let a = makeCourse(id: "A", name: "实验", day: 1, isManual: true)
        let b = makeCourse(id: "B", name: "实验", day: 3, isManual: true)
        let school = makeCourse(id: "school", name: "英语", term: "2025-2")
        let original = [school, b, a]
        let saved = [SemesterTimetable(semester: spring, courses: original)]
        defaults.set(try JSONEncoder().encode(saved), forKey: CurriculumStore.storageKey)
        var syncCount = 0
        let store = CurriculumStore(defaults: defaults, now: { self.date(2026, 12, 22) },
                                    currentTimetableSync: { _, _, _ in syncCount += 1 })
        let reminders = CurriculumNotificationManager.shared
        reminders.toggleReminder(for: a.id, in: spring, enabled: true, defaults: defaults)
        let group = try #require([a, b].groupedForCourseManagement().first)
        let schoolGroup = try #require([school].groupedForCourseManagement().first)
        #expect(throws: CurriculumStore.CourseEditError.locked) {
            try store.saveCourseGroup(schoolGroup.courses, replacing: schoolGroup, from: spring, to: fall)
        }
        try store.saveCourseGroup(group.courses, replacing: group, from: spring, to: fall)
        #expect(throws: CurriculumStore.CourseEditError.changed) {
            try store.saveCourseGroup(group.courses, replacing: group, from: spring, to: fall)
        }
        #expect(store.timetable(for: spring)?.courses == [school])
        #expect(store.currentTimetable?.courses.map(\.id) == [a.id, b.id])
        #expect(store.currentTimetable?.courses.allSatisfy { $0.term == "2026-1" } == true)
        #expect(syncCount == 1)
        #expect(reminders.isReminderEnabled(for: a.id, in: fall, defaults: defaults))
        #expect(!reminders.isReminderEnabled(for: b.id, in: fall, defaults: defaults))
        #expect(!reminders.isReminderEnabled(for: a.id, in: spring, defaults: defaults))
        let restored = CurriculumStore(defaults: defaults, currentTimetableSync: { _, _, _ in })
        #expect(restored.semesters == store.semesters)
    }

    @Test("从当前学期新建到历史学期，写入对应学期码，校内同名课仍单独锁定")
    func createsManualCourseInChosenSemester() throws
    {
        let suite = "CurriculumSemesterTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var syncCount = 0
        let store = CurriculumStore(defaults: defaults, now: { self.date(2026, 12, 22) },
                                    currentTimetableSync: { _, _, _ in syncCount += 1 })
        let original = store.currentSemester
        let destination = CurriculumSemester(year: 2025, term: 2)
        let school = makeCourse(id: "school", name: "实验", term: "2025-12")
        let manual = makeCourse(id: "manual", name: "实验", day: 3, isManual: true)
        #expect(store.replaceImportedCourses([school], for: destination, semesterStart: date(2026, 2, 23), source: .direct))
        try store.saveCourseGroup([manual], replacing: nil, from: original, to: destination)
        let table = try #require(store.timetable(for: destination))
        #expect(table.courses.last?.term == "2025-2")
        #expect(table.courses.groupedForCourseManagement().count == 2)
        #expect(table.courses.first == school)
        #expect(table.importSource == .direct)
        #expect(table.startDate == date(2026, 2, 23, hour: 0))
        #expect(store.currentSemester == original)
        #expect(store.currentTimetable == nil)
        #expect(syncCount == 0)
        #expect(throws: CurriculumStore.CourseEditError.unavailable) {
            try store.saveCourseGroup([manual], replacing: nil, from: original, to: .init(year: 2027, term: 1))
        }
        let restored = CurriculumStore(defaults: defaults, currentTimetableSync: { _, _, _ in })
        #expect(restored.semesters == [table])
    }

    @Test("编辑时移动到另一历史学期，保存新周次和新增时段，提醒只随保留的时段移动")
    func editsAndMovesBetweenHistoricalSemesters() throws
    {
        let suite = "CurriculumSemesterTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = CurriculumStore(defaults: defaults, now: { self.date(2026, 12, 22) },
                                    currentTimetableSync: { _, _, _ in Issue.record("历史课表不应刷新当前课表") })
        let source = CurriculumSemester(year: 2025, term: 2)
        let target = CurriculumSemester(year: 2024, term: 1)
        let a = makeCourse(id: "keep", name: "实验", day: 1, term: "2025-2", isManual: true)
        let b = makeCourse(id: "drop", name: "实验", day: 2, term: "2025-2", isManual: true)
        let old = try #require([a, b].groupedForCourseManagement().first)
        let edited = makeCourse(id: "keep", name: "实验课", day: 4, weeks: [3, 5], term: "2025-2",
                                isManual: true, customColorHex: "#112233")
        let extra = makeCourse(id: "extra", name: "实验课", day: 6, weeks: [10], isManual: true)
        let reminder = CurriculumNotificationManager.shared
        #expect(store.saveCourses([a, b], for: source, semesterStart: date(2026, 2, 23)))
        for slot in [a, b] {
            reminder.toggleReminder(for: slot.id, in: source, enabled: true, defaults: defaults)
        }
        try store.saveCourseGroup([edited, extra], replacing: old, from: source, to: target)
        let moved = try #require(store.timetable(for: target))
        #expect(moved.courses.map(\.term) == ["2024-1", "2024-1"])
        #expect(moved.courses.first?.weekList == [3, 5])
        #expect(moved.courses.first?.customColorHex == "#112233")
        #expect(moved.startDate == nil)
        #expect(store.timetable(for: source)?.startDate == date(2026, 2, 23, hour: 0))
        #expect(store.timetable(for: source)?.courses.isEmpty == true)
        #expect(reminder.isReminderEnabled(for: a.id, in: target, defaults: defaults))
        #expect(!reminder.isReminderEnabled(for: b.id, in: source, defaults: defaults))
        #expect(!reminder.isReminderEnabled(for: b.id, in: target, defaults: defaults))
        #expect(!reminder.isReminderEnabled(for: extra.id, in: target, defaults: defaults))

        let group = try #require(moved.courses.groupedForCourseManagement().first)
        try store.saveCourseGroup([], replacing: group, from: target, to: target)
        #expect(store.timetable(for: target)?.courses.isEmpty == true)
        #expect(!reminder.isReminderEnabled(for: a.id, in: target, defaults: defaults))
    }

    @Test("旧课表学期无法确认时保留原数据，不猜测归档")
    func leavesAmbiguousLegacyTimetablePending() throws
    {
        let suite = "CurriculumSemesterTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let legacyCourses = [
            makeCourse(id: "fall", name: "高等数学", term: "2025-1"),
            makeCourse(id: "spring", name: "大学物理", day: 2, term: "2025-2"),
            makeCourse(id: "manual", name: "手动课", day: 3, term: nil, isManual: true),
        ]
        let originalData = try JSONEncoder().encode(legacyCourses)
        defaults.set(originalData, forKey: PreferenceKey.legacyCourses)

        let store = CurriculumStore(
            defaults: defaults,
            now: { [self] in date(2026, 1, 14) },
            currentTimetableSync: { _, _, _ in }
        )

        #expect(store.semesters.isEmpty)
        #expect(!defaults.bool(forKey: CurriculumStore.legacyMigrationKey))
        #expect(defaults.data(forKey: PreferenceKey.legacyCourses) == originalData)
        #expect(store.pendingLegacyTimetable?.courseCount == 3)

        let confirmed = CurriculumSemester(year: 2025, term: 2)
        #expect(store.confirmPendingLegacyTimetable(in: confirmed))
        #expect(store.pendingLegacyTimetable == nil)
        #expect(store.timetable(for: confirmed)?.courses.count == 3)
        #expect(store.timetable(for: confirmed)?.year == 2025)
        #expect(store.timetable(for: confirmed)?.term == 2)
        #expect(defaults.bool(forKey: CurriculumStore.legacyMigrationKey))
    }

    @Test("待确认旧课表在导入新课表后仍持久化，重启可继续归档")
    func persistsPendingLegacyTimetableAfterImport() throws
    {
        let suite = "CurriculumSemesterTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let old = makeCourse(id: "old", name: "旧课", isManual: true)
        defaults.set(try JSONEncoder().encode([old]), forKey: PreferenceKey.legacyCourses)

        let store = CurriculumStore(
            defaults: defaults,
            now: { self.date(2026, 12, 22) },
            currentTimetableSync: { _, _, _ in }
        )
        #expect(store.pendingLegacyTimetable?.courses == [old])

        let imported = makeCourse(id: "new", name: "新课", term: "2026-1")
        let fall = CurriculumSemester(year: 2026, term: 1)
        #expect(store.replaceImportedCourses([imported], for: fall, semesterStart: nil, source: .direct))

        let restored = CurriculumStore(
            defaults: defaults,
            now: { self.date(2026, 12, 22) },
            currentTimetableSync: { _, _, _ in }
        )
        #expect(restored.pendingLegacyTimetable?.courses == [old])
        #expect(restored.timetable(for: fall)?.courses == [imported])
        #expect(restored.confirmPendingLegacyTimetable(in: CurriculumSemester(year: 2025, term: 2)))
        #expect(restored.pendingLegacyTimetable == nil)
    }

    @Test("课表存档无法解码时，导入不会覆盖原始数据")
    func preservesUnreadableTimetableArchive() throws
    {
        let suite = "CurriculumSemesterTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let original = Data(#"[{"year":2026,"term":1,"courses":[]}]"#.utf8)
        defaults.set(original, forKey: CurriculumStore.storageKey)
        let store = CurriculumStore(
            defaults: defaults,
            migrateLegacy: false,
            now: { self.date(2026, 12, 22) },
            currentTimetableSync: { _, _, _ in }
        )

        #expect(!store.replaceImportedCourses(
            [makeCourse(id: "new", name: "新课", term: "2026-1")],
            for: CurriculumSemester(year: 2026, term: 1),
            semesterStart: nil,
            source: .direct
        ))
        #expect(defaults.data(forKey: CurriculumStore.storageKey) == original)
    }

    @Test("手动选择的历史学期重启后仍保持，不因日期自动改动")
    func keepsManuallySelectedSemesterAfterRestart() throws
    {
        let suite = "CurriculumSemesterTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        // 手动选择 2025-2026 第一学期，日期已经进入 2026-2027 第一学期。
        defaults.set(2025, forKey: PreferenceKey.curriculumCurrentYear)
        defaults.set(1, forKey: PreferenceKey.curriculumCurrentTerm)

        let store = CurriculumStore(
            defaults: defaults,
            migrateLegacy: false,
            now: { [self] in date(2026, 12, 19) },
            currentTimetableSync: { _, _, _ in }
        )
        #expect(store.currentSemester == CurriculumSemester(year: 2025, term: 1))
        #expect(!store.isUsingAutomaticSemester)
        #expect(defaults.object(forKey: PreferenceKey.curriculumCurrentYear) as? Int == 2025)
        #expect(defaults.object(forKey: PreferenceKey.curriculumCurrentTerm) as? Int == 1)

        // 用户主动选择旧学期后，重启仍会保留。
        #expect(store.setCurrentSemester(.init(year: 2025, term: 1)))
        let restoredStore = CurriculumStore(
            defaults: defaults,
            migrateLegacy: false,
            now: { [self] in date(2026, 12, 19) },
            currentTimetableSync: { _, _, _ in }
        )
        #expect(restoredStore.currentSemester == CurriculumSemester(year: 2025, term: 1))
        #expect(!restoredStore.isUsingAutomaticSemester)
    }

    @Test("多学期课表与手选学期持久化，重启后恢复")
    func persistsMultipleSemestersAndSelection() throws
    {
        let suite = "CurriculumSemesterTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let fall = CurriculumSemester(year: 2025, term: 1)
        let spring = CurriculumSemester(year: 2025, term: 2)
        let store = CurriculumStore(
            defaults: defaults,
            migrateLegacy: false,
            now: { [self] in date(2026, 10, 1) },
            currentTimetableSync: { _, _, _ in }
        )
        #expect(store.currentSemester == CurriculumSemester(year: 2026, term: 1))
        #expect(store.isUsingAutomaticSemester)

        store.saveCourses([makeCourse(id: "fall", name: "高等数学", term: "2025-3")], for: fall)
        store.saveCourses([makeCourse(id: "spring", name: "大学物理", term: "2025-12")], for: spring)
        #expect(store.setCurrentSemester(spring))

        let restoredStore = CurriculumStore(
            defaults: defaults,
            migrateLegacy: false,
            now: { [self] in date(2026, 10, 1) },
            currentTimetableSync: { _, _, _ in }
        )
        #expect(restoredStore.semesters == store.semesters)
        #expect(restoredStore.currentSemester == spring)
        #expect(!restoredStore.isUsingAutomaticSemester)
        #expect(restoredStore.currentTimetable?.semester == spring)
        #expect(restoredStore.currentTimetable?.courses.map(\.id) == ["spring"])

        restoredStore.useAutomaticSemester()
        #expect(restoredStore.isUsingAutomaticSemester)
        #expect(restoredStore.currentSemester == CurriculumSemester(year: 2026, term: 1))
        #expect(restoredStore.currentTimetable == nil)
        #expect(restoredStore.timetable(for: fall)?.courses.map(\.id) == ["fall"])
    }

    @Test("切换当前学期立即以新学期的课表刷新依赖项，空学期传空")
    func switchingCurrentSemesterRefreshesDependents() throws
    {
        let suite = "CurriculumSemesterTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let fall = CurriculumSemester(year: 2025, term: 1)
        let spring = CurriculumSemester(year: 2025, term: 2)
        let empty = CurriculumSemester(year: 2026, term: 1)
        var calls: [(semester: CurriculumSemester, timetable: SemesterTimetable?, resetWeek: Bool)] = []
        let store = CurriculumStore(
            defaults: defaults,
            migrateLegacy: false,
            now: { [self] in date(2026, 10, 1) },
            currentTimetableSync: { semester, timetable, resetWeek in
                calls.append((semester, timetable, resetWeek))
            }
        )
        #expect(store.currentSemester == CurriculumSemester(year: 2026, term: 1))

        store.saveCourses(
            [makeCourse(id: "fall-course", name: "高等数学", term: "2025-3")],
            for: fall
        )
        store.saveCourses(
            [makeCourse(id: "spring-course", name: "大学物理", term: "2025-12")],
            for: spring
        )
        calls.removeAll()

        #expect(store.setCurrentSemester(spring))
        let springCall = try #require(calls.last)
        #expect(springCall.semester == spring)
        #expect(springCall.timetable?.courses.map(\.id) == ["spring-course"])
        #expect(springCall.resetWeek)

        calls.removeAll()
        #expect(store.setCurrentSemester(empty))
        let emptyCall = try #require(calls.last)
        #expect(emptyCall.semester == empty)
        #expect(emptyCall.timetable == nil)
        #expect(emptyCall.resetWeek)

        // 学期只能是 1 或 2；非法切换不能改动当前学期或触发联动。
        calls.removeAll()
        #expect(store.setCurrentSemester(.init(year: 2025, term: 3)) == false)
        #expect(calls.isEmpty)
        #expect(store.currentSemester == empty)

        store.saveCourses([], for: fall)
        #expect(calls.isEmpty)

        store.saveCourses(
            [makeCourse(id: "fall-course", name: "高等数学", term: "2025-3")],
            for: empty
        )
        #expect(calls.last?.semester == empty)
        #expect(calls.last?.resetWeek == false)
    }

    @Test("设置一次选定完整学期，跨学年不沿用旧学期，联动只刷新一次")
    func selectsWholeSemester() throws
    {
        let suite = "CurriculumSemesterTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        var calls: [(semester: CurriculumSemester, timetable: SemesterTimetable?, resetWeek: Bool)] = []
        let store = CurriculumStore(
            defaults: defaults,
            migrateLegacy: false,
            now: { [self] in date(2026, 10, 1) },
            currentTimetableSync: { semester, timetable, resetWeek in
                calls.append((semester, timetable, resetWeek))
            }
        )
        #expect(store.currentSemester == CurriculumSemester(year: 2026, term: 1))
        #expect(store.setCurrentSemester(.init(year: 2025, term: 2)))

        calls.removeAll()
        let previousTerm = CurriculumSemester(year: 2024, term: 1)
        #expect(store.setCurrentSemester(previousTerm))
        #expect(store.currentSemester == previousTerm)
        #expect(store.manualSemester == previousTerm)
        #expect(calls.count == 1)
        #expect(!store.isUsingAutomaticSemester)

        let call = try #require(calls.last)
        #expect(call.semester == previousTerm)
        #expect(call.timetable == nil)
        #expect(call.resetWeek)

        calls.removeAll()
        #expect(!store.setCurrentSemester(.init(year: 1800, term: 1)))
        #expect(store.currentSemester == previousTerm)
        #expect(calls.isEmpty)

        let restoredStore = CurriculumStore(
            defaults: defaults,
            migrateLegacy: false,
            now: { [self] in date(2026, 10, 1) },
            currentTimetableSync: { _, _, _ in }
        )
        #expect(restoredStore.currentSemester == previousTerm)
        #expect(!restoredStore.isUsingAutomaticSemester)
    }

    @Test("补录和修改开学日期只更新管理学期，保留手选的当前学期")
    func editManagedStartDate() throws
    {
        let suite = "CurriculumSemesterTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = CurriculumStore(defaults: defaults, now: { self.date(2026, 10, 1) },
                                    currentTimetableSync: { _, _, _ in })
        let current = CurriculumSemester(year: 2026, term: 1)
        let managed = CurriculumSemester(year: 2025, term: 2)
        #expect(store.setCurrentSemester(current))
        #expect(store.saveSemesterStartDate(date(2026, 8, 31), for: current))
        #expect(store.timetable(for: managed)?.startDate == nil)
        #expect(store.saveSemesterStartDate(date(2026, 2, 23), for: managed))
        #expect(store.saveSemesterStartDate(date(2026, 3, 4), for: managed))
        #expect(store.timetable(for: managed)?.startDate == date(2026, 3, 2, hour: 0))
        #expect(store.currentSemester == current)
        #expect(store.currentTimetable?.startDate == date(2026, 8, 31, hour: 0))
    }

    @Test("开放新学期后恢复自动，尚未导入时沿用原学期，确认开学日后立即切换")
    func automaticSelectionNeedsTimetableAndDate() throws
    {
        let suite = "CurriculumSemesterTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let fall = CurriculumSemester(year: 2026, term: 1)
        let spring = CurriculumSemester(year: 2026, term: 2)
        var updates: [CurriculumSemester] = []
        let store = CurriculumStore(defaults: defaults, now: { self.date(2027, 1, 14) },
                                    currentTimetableSync: { semester, _, _ in updates.append(semester) })
        #expect(store.setCurrentSemester(.init(year: 2025, term: 1)))
        store.updateStudyPeriod(StudyPeriod(username: "2023XXX", date: date(2027, 1, 15)))
        #expect(store.availableSemesters.first == spring)
        #expect(store.automaticSemester == fall)
        store.useAutomaticSemester()
        #expect(store.manualSemester == nil)
        #expect(store.currentSemester == fall)
        updates.removeAll()
        #expect(store.saveSemesterStartDate(date(2027, 2, 22), for: spring))
        #expect(store.currentSemester == fall)
        #expect(updates.isEmpty)
        let math = makeCourse(id: "math", name: "数学", term: "2026-2")
        #expect(store.replaceImportedCourses([math], for: spring, semesterStart: nil, source: .direct))
        #expect(store.currentSemester == spring)
        #expect(updates == [spring])
    }

    @Test("手选学期时导入新课表不改变当前页联动，恢复自动后启用已准备好的学期")
    func manualSelectionSurvivesImport() throws
    {
        let suite = "CurriculumSemesterTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var updates: [CurriculumSemester] = []
        let store = CurriculumStore(defaults: defaults, now: { self.date(2026, 8, 14) },
                                    currentTimetableSync: { semester, _, _ in updates.append(semester) })
        let spring = CurriculumSemester(year: 2025, term: 2)
        let fall = CurriculumSemester(year: 2026, term: 1)
        #expect(store.setCurrentSemester(spring))
        updates.removeAll()
        store.updateStudyPeriod(StudyPeriod(username: "2023XXX", date: date(2026, 8, 15)))
        let math = makeCourse(id: "math", name: "数学", term: "2026-1")
        #expect(store.replaceImportedCourses([math], for: fall, semesterStart: nil, source: .direct))
        #expect(store.automaticSemester == spring)
        #expect(store.saveSemesterStartDate(date(2026, 8, 31), for: fall))
        #expect(store.currentSemester == spring)
        #expect(store.automaticSemester == fall)
        #expect(updates.isEmpty)
        let restored = CurriculumStore(defaults: defaults, now: { self.date(2026, 8, 16) },
                                       currentTimetableSync: { semester, _, _ in updates.append(semester) })
        #expect(restored.manualSemester == spring)
        restored.useAutomaticSemester()
        #expect(restored.currentSemester == fall)
        #expect(updates == [fall])
    }

    @Test("重导保留手动课程和可匹配的简称颜色优先级，学校最新开学日优先")
    func reimportPreservesManualAndMetadata() throws
    {
        let suite = "CurriculumSemesterTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let semester = CurriculumSemester(year: 2025, term: 2)
        let store = CurriculumStore(
            defaults: defaults,
            migrateLegacy: false,
            currentTimetableSync: { _, _, _ in }
        )

        let manual = makeCourse(
            id: "manual", name: "手动课", day: 5, start: 7, step: 1, weeks: [1], isManual: true
        )
        let oldImported = makeCourse(
            id: "old-imported",
            name: "大学英语",
            colorRandom: 7,
            shortName: "英语",
            customColorHex: "#123456",
            priority: 1,
            assessmentMethod: "考试"
        )
        store.saveCourses([manual, oldImported], for: semester)
        store.saveSemesterStartDate(date(2026, 2, 23), for: semester)

        let newImported = makeCourse(
            id: "new-imported",
            name: "大学英语",
            weeks: [1, 2, 3]
        )
        let didSave = store.replaceImportedCourses(
            [newImported],
            for: semester,
            semesterStart: date(2026, 3, 2),
            source: .direct
        )

        #expect(didSave)
        let timetable = try #require(store.timetable(for: semester))
        #expect(timetable.courses.map(\.id) == ["manual", "new-imported"])
        #expect(timetable.courses.first { $0.id == "new-imported" }?.shortName == "英语")
        #expect(timetable.courses.first { $0.id == "new-imported" }?.colorRandom == 7)
        #expect(timetable.courses.first { $0.id == "new-imported" }?.customColorHex == "#123456")
        #expect(timetable.courses.first { $0.id == "new-imported" }?.priority == 1)
        #expect(timetable.courses.first { $0.id == "new-imported" }?.assessmentMethod == "考试")
        #expect(timetable.startDate == date(2026, 3, 2, hour: 0))
        #expect(timetable.importSource == .direct)
        #expect(timetable.importedAt != nil)

        // 空导入结果不清空已有课表。
        #expect(store.replaceImportedCourses([], for: semester, semesterStart: nil, source: .shishanyouni) == false)
        #expect(store.timetable(for: semester)?.courses.count == 2)

        // 中断后重试同一学期不产生重复课程。
        #expect(store.replaceImportedCourses(
            [newImported],
            for: semester,
            semesterStart: nil,
            source: .shishanyouni
        ))
        let retried = try #require(store.timetable(for: semester))
        #expect(retried.courses.map(\.id) == ["manual", "new-imported"])
        #expect(retried.importSource == .shishanyouni)
        #expect(retried.courses.first { $0.id == "new-imported" }?.shortName == "英语")
    }

    @Test("课程提醒按学期保存，旧版全局提醒迁移到对应学期")
    func migratesAndStoresReminderSelectionPerSemester() throws
    {
        let suite = "CurriculumSemesterTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let fall = CurriculumSemester(year: 2025, term: 1)
        let spring = CurriculumSemester(year: 2025, term: 2)
        let fallCourse = makeCourse(id: "fall-course", name: "高等数学", term: "2025-3")
        let springCourse = makeCourse(id: "spring-course", name: "大学物理", term: "2025-12")
        let timetables = [
            SemesterTimetable(semester: fall, courses: [fallCourse]),
            SemesterTimetable(semester: spring, courses: [springCourse]),
        ]
        defaults.set(
            ["fall-course", "spring-course", "missing-course"],
            forKey: PreferenceKey.scheduleReminderEnabledCourses
        )

        let manager = CurriculumNotificationManager.shared
        manager.migrateLegacySelectionIfNeeded(timetables: timetables, defaults: defaults)

        #expect(manager.isReminderEnabled(for: "fall-course", in: fall, defaults: defaults))
        #expect(manager.isReminderEnabled(for: "spring-course", in: spring, defaults: defaults))
        #expect(!manager.isReminderEnabled(for: "missing-course", in: fall, defaults: defaults))

        manager.toggleReminder(for: "extra-fall", in: fall, enabled: true, defaults: defaults)
        #expect(manager.isReminderEnabled(for: "extra-fall", in: fall, defaults: defaults))
        #expect(!manager.isReminderEnabled(for: "extra-fall", in: spring, defaults: defaults))

        manager.toggleReminder(for: "fall-course", in: fall, enabled: false, defaults: defaults)
        #expect(!manager.isReminderEnabled(for: "fall-course", in: fall, defaults: defaults))
        #expect(manager.isReminderEnabled(for: "spring-course", in: spring, defaults: defaults))

        manager.removeReminderPreferences(for: ["spring-course"], in: spring, defaults: defaults)
        #expect(!manager.isReminderEnabled(for: "spring-course", in: spring, defaults: defaults))
    }

    // MARK: - 辅助

    private func date(
        _ year: Int,
        _ month: Int,
        _ day: Int,
        hour: Int = 12,
        calendar: Calendar = .school
    ) -> Date
    {
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        components.hour = hour
        return calendar.date(from: components) ?? Date(timeIntervalSince1970: 0)
    }

    private func makeCourse(
        id: String,
        name: String,
        day: Int = 1,
        start: Int = 1,
        step: Int = 2,
        weeks: [Int] = [1, 2],
        term: String? = nil,
        isManual: Bool = false,
        colorRandom: Int = 0,
        shortName: String? = nil,
        customColorHex: String? = nil,
        priority: Int? = nil,
        assessmentMethod: String? = nil
    ) -> Course
    {
        Course(
            id: id,
            name: name,
            shortName: shortName,
            day: day,
            start: start,
            step: step,
            room: nil,
            teacher: nil,
            weekList: weeks,
            weeks: weeks.map(String.init).joined(separator: ",") + "周",
            term: term,
            colorRandom: colorRandom,
            customColorHex: customColorHex,
            isManual: isManual,
            assessmentMethod: assessmentMethod,
            priority: priority
        )
    }
}
