import Foundation
import Testing
@testable import shishanyouni

@MainActor
struct CurriculumSemesterTests
{
    // MARK: - 学期标识

    @Test("按日期推算学期，1 月仍属上一学年第一学期")
    func infersSemesterAtTermBoundaries()
    {
        let calendar = SemesterTimetable.schoolCalendar()

        #expect(CurriculumSemester.inferred(on: date(2025, 9, 1, calendar: calendar), calendar: calendar)
            == CurriculumSemester(year: 2025, term: 1))
        #expect(CurriculumSemester.inferred(on: date(2025, 12, 31, calendar: calendar), calendar: calendar)
            == CurriculumSemester(year: 2025, term: 1))
        #expect(CurriculumSemester.inferred(on: date(2026, 1, 15, calendar: calendar), calendar: calendar)
            == CurriculumSemester(year: 2025, term: 1))
        #expect(CurriculumSemester.inferred(on: date(2026, 2, 1, calendar: calendar), calendar: calendar)
            == CurriculumSemester(year: 2025, term: 2))
        #expect(CurriculumSemester.inferred(on: date(2026, 8, 31, calendar: calendar), calendar: calendar)
            == CurriculumSemester(year: 2025, term: 2))
        #expect(CurriculumSemester.inferred(on: date(2026, 9, 1, calendar: calendar), calendar: calendar)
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

    @Test("候选学期从入学学年起覆盖 5 个学年并包含当前学年")
    func buildsCandidateYearsFromEnrollment()
    {
        let calendar = SemesterTimetable.schoolCalendar()
        let years = CurriculumSemester.candidateYears(
            enrollmentYear: 2025,
            on: date(2026, 12, 18, calendar: calendar),
            calendar: calendar
        )

        #expect(years == [2025, 2026, 2027, 2028, 2029])
        #expect(CurriculumSemester.candidates(
            enrollmentYear: 2025,
            on: date(2026, 12, 18, calendar: calendar),
            calendar: calendar
        ).count == 10)

        let plan = CurriculumSemester.fiveYearPlan(
            enrollmentYear: 2025,
            on: date(2026, 12, 18, calendar: calendar),
            calendar: calendar
        )
        #expect(plan.count == 10)
        #expect(plan.first == CurriculumSemester(year: 2025, term: 1))
        #expect(plan.last == CurriculumSemester(year: 2029, term: 2))
    }

    @Test("学年候选以当前学年为中心，前后各两个学年")
    func buildsCandidateYearsAroundCurrentYear()
    {
        #expect(CurriculumSemester.nearbyYears(around: 2025) == [2023, 2024, 2025, 2026, 2027])

        let terms = CurriculumSemester.nearbyCandidates(around: 2025)
        #expect(terms.count == 10)
        #expect(terms.first == CurriculumSemester(year: 2023, term: 1))
        #expect(terms.last == CurriculumSemester(year: 2027, term: 2))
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
        let calendar = SemesterTimetable.schoolCalendar()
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
        defaults.set(try JSONEncoder().encode(legacyCourses), forKey: WidgetAppGroup.Key.savedCourses)
        defaults.set(date(2025, 9, 1, hour: 0).timeIntervalSince1970,
                     forKey: WidgetAppGroup.Key.semesterStartTimestamp)

        let firstStore = CurriculumStore(
            defaults: defaults,
            now: { [self] in date(2026, 1, 15) },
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
        #expect(defaults.data(forKey: WidgetAppGroup.Key.savedCourses) != nil)
        #expect(defaults.bool(forKey: CurriculumStore.legacyMigrationKey))

        let secondStore = CurriculumStore(
            defaults: defaults,
            now: { [self] in date(2026, 1, 15) },
            currentTimetableSync: { _, _, _ in }
        )
        #expect(secondStore.semesters.map(\.semester) == [fall, spring])
        #expect(secondStore.timetable(for: fall)?.courses.count == 3)
        #expect(secondStore.timetable(for: spring)?.courses.count == 1)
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
        defaults.set(originalData, forKey: WidgetAppGroup.Key.savedCourses)

        let store = CurriculumStore(
            defaults: defaults,
            now: { [self] in date(2026, 1, 15) },
            currentTimetableSync: { _, _, _ in }
        )

        #expect(store.semesters.isEmpty)
        #expect(!defaults.bool(forKey: CurriculumStore.legacyMigrationKey))
        #expect(defaults.data(forKey: WidgetAppGroup.Key.savedCourses) == originalData)
        #expect(store.pendingLegacyTimetable?.courseCount == 3)

        let confirmed = CurriculumSemester(year: 2025, term: 2)
        #expect(store.confirmPendingLegacyTimetable(in: confirmed))
        #expect(store.pendingLegacyTimetable == nil)
        #expect(store.timetable(for: confirmed)?.courses.count == 3)
        #expect(store.timetable(for: confirmed)?.year == 2025)
        #expect(store.timetable(for: confirmed)?.term == 2)
        #expect(defaults.bool(forKey: CurriculumStore.legacyMigrationKey))
    }

    @Test("旧版过时的手选当前学期升级后一次性恢复按日期自动")
    func rebasesStaleManualSemesterFromOldVersion() throws
    {
        let suite = "CurriculumSemesterTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        // 模拟旧版本留下的手选 2025-2026 第一学期，而日期已经进入 2026-2027 第一学期。
        defaults.set(2025, forKey: PreferenceKey.curriculumCurrentYear)
        defaults.set(1, forKey: PreferenceKey.curriculumCurrentTerm)

        let store = CurriculumStore(
            defaults: defaults,
            migrateLegacy: false,
            now: { [self] in date(2026, 12, 19) },
            currentTimetableSync: { _, _, _ in }
        )
        #expect(store.currentSemester == CurriculumSemester(year: 2026, term: 1))
        #expect(store.isUsingAutomaticSemester)
        #expect(defaults.object(forKey: PreferenceKey.curriculumCurrentYear) == nil)
        #expect(defaults.object(forKey: PreferenceKey.curriculumCurrentTerm) == nil)

        // 这次迁移只做一次；之后用户主动手选旧学期，重启仍会保留。
        #expect(store.setCurrentSemester(year: 2025, term: 1))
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
            now: { [self] in date(2025, 10, 1) },
            currentTimetableSync: { _, _, _ in }
        )
        #expect(store.currentSemester == fall)
        #expect(store.isUsingAutomaticSemester)

        store.saveCourses([makeCourse(id: "fall", name: "高等数学", term: "2025-3")], for: fall)
        store.saveCourses([makeCourse(id: "spring", name: "大学物理", term: "2025-12")], for: spring)
        #expect(store.setCurrentSemester(year: 2025, term: 2))

        let restoredStore = CurriculumStore(
            defaults: defaults,
            migrateLegacy: false,
            now: { [self] in date(2025, 10, 1) },
            currentTimetableSync: { _, _, _ in }
        )
        #expect(restoredStore.semesters == store.semesters)
        #expect(restoredStore.currentYear == 2025)
        #expect(restoredStore.currentTerm == 2)
        #expect(!restoredStore.isUsingAutomaticSemester)
        #expect(restoredStore.currentTimetable?.semester == spring)
        #expect(restoredStore.currentTimetable?.courses.map(\.id) == ["spring"])

        restoredStore.useAutomaticSemester()
        #expect(restoredStore.isUsingAutomaticSemester)
        #expect(restoredStore.currentSemester == fall)
        #expect(restoredStore.currentTimetable?.courses.map(\.id) == ["fall"])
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
            now: { [self] in date(2025, 10, 1) },
            currentTimetableSync: { semester, timetable, resetWeek in
                calls.append((semester, timetable, resetWeek))
            }
        )
        #expect(store.currentSemester == fall)

        store.saveCourses(
            [makeCourse(id: "fall-course", name: "高等数学", term: "2025-3")],
            for: fall
        )
        store.saveCourses(
            [makeCourse(id: "spring-course", name: "大学物理", term: "2025-12")],
            for: spring
        )
        calls.removeAll()

        #expect(store.setCurrentSemester(year: 2025, term: 2))
        let springCall = try #require(calls.last)
        #expect(springCall.semester == spring)
        #expect(springCall.timetable?.courses.map(\.id) == ["spring-course"])
        #expect(springCall.resetWeek)

        calls.removeAll()
        #expect(store.setCurrentSemester(year: 2026, term: 1))
        let emptyCall = try #require(calls.last)
        #expect(emptyCall.semester == empty)
        #expect(emptyCall.timetable == nil)
        #expect(emptyCall.resetWeek)

        // 学期只能是 1 或 2；非法切换不能改动当前学期或触发联动。
        calls.removeAll()
        #expect(store.setCurrentSemester(year: 2025, term: 3) == false)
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

    @Test("切换当前学年保留当前上下学期并立即刷新依赖项")
    func switchingCurrentYearPreservesTerm() throws
    {
        let suite = "CurriculumSemesterTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        var calls: [(semester: CurriculumSemester, timetable: SemesterTimetable?, resetWeek: Bool)] = []
        let store = CurriculumStore(
            defaults: defaults,
            migrateLegacy: false,
            now: { [self] in date(2025, 10, 1) },
            currentTimetableSync: { semester, timetable, resetWeek in
                calls.append((semester, timetable, resetWeek))
            }
        )
        #expect(store.currentSemester == CurriculumSemester(year: 2025, term: 1))
        #expect(store.setCurrentSemester(year: 2025, term: 2))

        calls.removeAll()
        let previousTerm = CurriculumSemester(year: 2024, term: 2)
        #expect(store.setCurrentYear(2024))
        #expect(store.currentSemester == previousTerm)
        #expect(store.currentYear == 2024)
        #expect(store.currentTerm == 2)
        #expect(!store.isUsingAutomaticSemester)

        let call = try #require(calls.last)
        #expect(call.semester == previousTerm)
        #expect(call.timetable == nil)
        #expect(call.resetWeek)

        calls.removeAll()
        #expect(store.setCurrentYear(1800) == false)
        #expect(store.currentSemester == previousTerm)
        #expect(calls.isEmpty)

        let restoredStore = CurriculumStore(
            defaults: defaults,
            migrateLegacy: false,
            now: { [self] in date(2025, 10, 1) },
            currentTimetableSync: { _, _, _ in }
        )
        #expect(restoredStore.currentSemester == previousTerm)
        #expect(!restoredStore.isUsingAutomaticSemester)
    }

    @Test("重导保留手动课程和可匹配的简称颜色优先级，已有开学日优先")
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
        #expect(timetable.startDate == date(2026, 2, 23, hour: 0))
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
        calendar: Calendar = SemesterTimetable.schoolCalendar()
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
