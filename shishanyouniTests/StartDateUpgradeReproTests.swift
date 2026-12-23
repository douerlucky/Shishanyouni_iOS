import Foundation
import Testing
@testable import shishanyouni

// 1.8.1「更新后要重新设置开学日期」复现用例（当前行为断言）。
// 见 docs/开学日期更新复现.md；修复后请把这些 #expect 改为期望正确行为。
// 验证 1.8→1.8.1 的 repairLegacySemester 两个缺口：
//   B. legacy saved_courses 里有 2 个可识别 term → guard terms.count <= 1 直接 return true
//      → finishLegacyMigration 仍把 legacySemesterRepairKey 置 true（一次性机会被消耗掉）。
//   T2. legacy startDate 归一化后 < 8/15（e.g. 8/10）→ inferred181(date) != next → misplacedDate=nil
//      → 只搬手动课不搬日期。
@MainActor
struct StartDateUpgradeReproTests
{
    private func day(_ y: Int, _ m: Int, _ d: Int, hour: Int = 0) -> Date
    {
        var c = DateComponents()
        c.year = y; c.month = m; c.day = d; c.hour = hour
        return Calendar.school.date(from: c) ?? Date(timeIntervalSince1970: 0)
    }

    private func makeCourse(
        id: String, name: String, day: Int = 1, term: String? = nil, isManual: Bool = false
    ) -> Course
    {
        Course(id: id, name: name, shortName: nil, day: day, start: 1, step: 2,
               room: nil, teacher: nil, weekList: [1, 2], weeks: "1,2周",
               term: term, colorRandom: 0, customColorHex: nil,
               isManual: isManual, assessmentMethod: nil, priority: nil)
    }

    private let repairKey = "curriculum_legacy_semester_repaired_v1"

    // (B) 1.7.4 的「课程详情 → 加入课表」手动课带 term（isManual=true, term=\"2025-12\"，e807ec0
    // CourseDetailView.swift:239；或编辑导入课新增时段时 source=nil → isManual=true 且 term=原导入课 term）。
    // 之后 1.7.4 导入另一 term 并选「保留手动课程」→ saved_courses 里有 {2025-2, 2026-1} 两个 term。
    @Test("B: legacy 快照含 2 个 term 时 repair 整段跳过，2026-1 startDate 仍为 nil，repaired key 仍被置 true")
    func termsCountGreaterThanOneSkipsRepair() throws
    {
        let suite = "StartDateUpgradeReproTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let fall = CurriculumSemester(year: 2026, term: 1)
        let spring = CurriculumSemester(year: 2025, term: 2)
        let start = day(2026, 8, 31) // HZAU 2026-27 秋季开学周周一（校历 8/31 报到）

        let imported1 = makeCourse(id: "imp-1", name: "机器学习", term: "2026-3")
        let imported2 = makeCourse(id: "imp-2", name: "数据库原理", day: 2, term: "2026-3")
        // 1.7.4 课程详情“加入课表”产生的手动课：term 指向上一学期
        let detail = makeCourse(id: "sel-1", name: "形势与政策", day: 3, term: "2025-12", isManual: true)
        let manual = makeCourse(id: "manual-1", name: "自习", day: 4, isManual: true)

        // 1.7.4 的 saved_courses 原始快照
        defaults.set(try JSONEncoder().encode([detail, imported1, imported2, manual]),
                     forKey: PreferenceKey.legacyCourses)
        defaults.set(start.timeIntervalSince1970, forKey: PreferenceKey.semesterStartDateTimestamp)

        // 1.8 首启迁移后的 curriculum_semesters_v2（完全按 1.8 makeLegacyTimetables 的结果）：
        //   fallback = inferred18(2026-08-31) = 2025-2；无 term 的手动课 + 开学日 → 2025-2；
        //   2026-1 只有导入课、startDate=nil。
        let tables = [
            SemesterTimetable(semester: spring, startDate: start, courses: [detail, manual]),
            SemesterTimetable(semester: fall, courses: [imported1, imported2], importSource: .direct),
        ]
        defaults.set(try JSONEncoder().encode(tables), forKey: CurriculumStore.storageKey)
        defaults.set(true, forKey: CurriculumStore.legacyMigrationKey)
        defaults.set(true, forKey: "curriculum_current_semester_rebase_v1")

        #expect(defaults.bool(forKey: repairKey) == false)

        let store = CurriculumStore(defaults: defaults, now: { self.day(2026, 12, 23) },
                                    currentTimetableSync: { _, _, _ in })
        print("GAP-B after-init current=\(store.currentSemester) fall.date=\(String(describing: store.timetable(for: fall)?.startDate)) spring.date=\(String(describing: store.timetable(for: spring)?.startDate)) spring.n=\(store.timetable(for: spring)?.courses.count ?? -1) fall.n=\(store.timetable(for: fall)?.courses.count ?? -1) repairKey=\(defaults.bool(forKey: repairKey))")

        // 1.8 的错放原样保留：当前学期 2026-1 有导入课、startDate=nil → CurriculumView 显示「未设置开学日期，点击补录」
        #expect(store.currentSemester == fall)
        #expect(store.timetable(for: fall)?.startDate == nil)
        #expect(store.timetable(for: spring)?.startDate == start)
        #expect(store.timetable(for: spring)?.courses.count == 2)   // 一门没搬
        #expect(store.timetable(for: fall)?.courses.count == 2)     // 只有导入课
        #expect(store.currentTimetable?.courses.contains { $0.id == manual.id } == false)

        // 一次性的 repair 已“完成”并写死 key → 之后重启永远不会再修
        #expect(defaults.bool(forKey: repairKey))
        let restored = CurriculumStore(defaults: defaults, now: { self.day(2026, 12, 23) },
                                       currentTimetableSync: { _, _, _ in })
        #expect(restored.timetable(for: fall)?.startDate == nil)
        #expect(restored.timetable(for: spring)?.startDate == start)
        #expect(restored.timetable(for: spring)?.courses.count == 2)
    }

    @Test("B 对照: terms=1（无 2025-12 手动课）时 repair 正常把日期与手动课搬到 2026-1")
    func singleTermControlRepairs() throws
    {
        let suite = "StartDateUpgradeReproTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let fall = CurriculumSemester(year: 2026, term: 1)
        let spring = CurriculumSemester(year: 2025, term: 2)
        let start = day(2026, 8, 31)
        let imported1 = makeCourse(id: "imp-1", name: "机器学习", term: "2026-3")
        let imported2 = makeCourse(id: "imp-2", name: "数据库原理", day: 2, term: "2026-3")
        let manual = makeCourse(id: "manual-1", name: "自习", day: 4, isManual: true)

        defaults.set(try JSONEncoder().encode([imported1, imported2, manual]),
                     forKey: PreferenceKey.legacyCourses)
        defaults.set(start.timeIntervalSince1970, forKey: PreferenceKey.semesterStartDateTimestamp)
        let tables = [
            SemesterTimetable(semester: spring, startDate: start, courses: [manual]),
            SemesterTimetable(semester: fall, courses: [imported1, imported2], importSource: .direct),
        ]
        defaults.set(try JSONEncoder().encode(tables), forKey: CurriculumStore.storageKey)
        defaults.set(true, forKey: CurriculumStore.legacyMigrationKey)

        let store = CurriculumStore(defaults: defaults, now: { self.day(2026, 12, 23) },
                                    currentTimetableSync: { _, _, _ in })
        print("GAP-B control fall.date=\(String(describing: store.timetable(for: fall)?.startDate)) spring.date=\(String(describing: store.timetable(for: spring)?.startDate)) spring.n=\(store.timetable(for: spring)?.courses.count ?? -1) fall.n=\(store.timetable(for: fall)?.courses.count ?? -1)")
        #expect(store.timetable(for: fall)?.startDate == start)
        #expect(store.timetable(for: spring)?.startDate == nil)
        #expect(store.timetable(for: spring)?.courses.isEmpty == true)
        #expect(store.timetable(for: fall)?.courses.count == 3)
        #expect(store.currentTimetable?.startDate == start)
    }

    // (T2) 归一化后的周一 < 8/15 时（例：8/16 周日选完 → 归一化 8/10 周一），
    // inferred181(2026-08-10) = 2025-2 != next(2026-1)，misplacedDate=nil；
    // 走 terms.first == next 分支只搬手动课，日期留在 2025-2。
    @Test("T2: 归一化到 8/10 的 legacy 开学日 inferred!=next → 只搬课不搬日期")
    func earlyAugustNormalizedDateIsNotMisplaced() throws
    {
        let suite = "StartDateUpgradeReproTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let fall = CurriculumSemester(year: 2026, term: 1)
        let spring = CurriculumSemester(year: 2025, term: 2)
        let normalized = day(2026, 8, 10) // 8/16(日) 选 → SemesterTimetable.normalizedStartDate 得 8/10(一)

        let imported1 = makeCourse(id: "imp-1", name: "机器学习", term: "2026-3")
        let imported2 = makeCourse(id: "imp-2", name: "数据库原理", day: 2, term: "2026-3")
        let manual = makeCourse(id: "manual-1", name: "自习", day: 4, isManual: true)

        defaults.set(try JSONEncoder().encode([imported1, imported2, manual]),
                     forKey: PreferenceKey.legacyCourses)
        defaults.set(normalized.timeIntervalSince1970, forKey: PreferenceKey.semesterStartDateTimestamp)
        let tables = [
            SemesterTimetable(semester: spring, startDate: normalized, courses: [manual]),
            SemesterTimetable(semester: fall, courses: [imported1, imported2], importSource: .direct),
        ]
        defaults.set(try JSONEncoder().encode(tables), forKey: CurriculumStore.storageKey)
        defaults.set(true, forKey: CurriculumStore.legacyMigrationKey)

        let store = CurriculumStore(defaults: defaults, now: { self.day(2026, 12, 23) },
                                    currentTimetableSync: { _, _, _ in })
        print("GAP-T2 fall.date=\(String(describing: store.timetable(for: fall)?.startDate)) spring.date=\(String(describing: store.timetable(for: spring)?.startDate)) spring.n=\(store.timetable(for: spring)?.courses.count ?? -1) fall.n=\(store.timetable(for: fall)?.courses.count ?? -1)")

        // 手动课被搬到 2026-1，但日期没动 → 2026-1 仍无 startDate
        #expect(store.timetable(for: fall)?.startDate == nil)
        #expect(store.timetable(for: spring)?.startDate == normalized)
        #expect(store.timetable(for: spring)?.courses.isEmpty == true)
        #expect(store.timetable(for: fall)?.courses.count == 3)
        #expect(store.currentTimetable?.startDate == nil)
    }
}
