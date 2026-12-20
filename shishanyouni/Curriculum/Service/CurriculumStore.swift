import Combine
import Foundation

/// 学期归属无法从旧课表字段确认的课程，等待用户选择学期后再归档。
struct PendingLegacyTimetable: Equatable
{
    let courses: [Course]
    let startDate: Date?

    var courseCount: Int { courses.count }
}

/// 课表的唯一数据入口：按学期保存课表，并把“当前学期”的课表同步给 Widget、提醒与首页。
@MainActor
final class CurriculumStore: ObservableObject
{
    static let shared = CurriculumStore()

    /// UserDefaults 中的多学期课表存储键。
    static let storageKey = "curriculum_semesters_v2"
    /// 旧版单课表迁移是否已经完成。
    static let legacyMigrationKey = "curriculum_semesters_migrated_v1"
    /// 一次性纠正旧版残留的、早于当前日期学期的“手选当前学期”。
    private static let currentSemesterRebaseKey = "curriculum_current_semester_rebase_v1"

    typealias CurrentTimetableSync = @MainActor (CurriculumSemester, SemesterTimetable?, Bool) -> Void

    @Published private(set) var semesters: [SemesterTimetable] = []
    @Published private(set) var studyPeriod: StudyPeriod
    /// 旧版课表学期无法确认时暂存的课程，等待用户确认归档学期。
    @Published private(set) var pendingLegacyTimetable: PendingLegacyTimetable?
    /// 课表自己的当前学期（与学业筛选、全局偏好解耦）。
    @Published private(set) var currentYear: Int
    @Published private(set) var currentTerm: Int
    /// 未手选时为 true，按日期推算；系统切到新学期时自动跟随。
    @Published private(set) var isUsingAutomaticSemester: Bool

    private let defaults: UserDefaults
    private let now: () -> Date
    private let currentTimetableSync: CurrentTimetableSync
    private let lastUpdatedKey = "curriculum_last_updated"
    private var didBootstrap = false
    private var hasUnmigratedLegacyData = false

    init(
        defaults: UserDefaults = .standard,
        migrateLegacy: Bool = true,
        now: @escaping () -> Date = { Date() },
        currentTimetableSync: CurrentTimetableSync? = nil
    )
    {
        self.defaults = defaults
        self.now = now
        self.currentTimetableSync = currentTimetableSync
            ?? { semester, timetable, resetSharedWeek in
                CurriculumStore.syncSystemState(
                    semester: semester,
                    timetable: timetable,
                    resetSharedWeek: resetSharedWeek
                )
            }

        let date = now()
        studyPeriod = StudyPeriod(username: "", date: date)
        let inferred = CurriculumSemester.inferred(on: date)
        let manuallySelected = Self.loadManualSemester(defaults: defaults)
        // 旧版本可能把手选的旧学年一直当作“当前学期”，导致日期已经进入新学期后
        // 仍停留在过去。升级后首次启动时纠正一次，之后用户的手选仍按原逻辑保留。
        let shouldRebaseStaleManualSemester = manuallySelected.map {
            $0 > inferred || ($0 < inferred && !defaults.bool(forKey: Self.currentSemesterRebaseKey))
        } ?? false

        if let manuallySelected, !shouldRebaseStaleManualSemester
        {
            currentYear = manuallySelected.year
            currentTerm = manuallySelected.term
            isUsingAutomaticSemester = false
        }
        else
        {
            currentYear = inferred.year
            currentTerm = inferred.term
            isUsingAutomaticSemester = true
            if shouldRebaseStaleManualSemester
            {
                defaults.removeObject(forKey: PreferenceKey.curriculumCurrentYear)
                defaults.removeObject(forKey: PreferenceKey.curriculumCurrentTerm)
            }
        }
        defaults.set(true, forKey: Self.currentSemesterRebaseKey)

        loadFromStorage()
        if migrateLegacy { migrateLegacyDataIfNeeded() }
    }

    // MARK: - 读取

    /// 选择器的范围只取决于账号与日期，切换当前学年或读取旧缓存不扩大范围。
    var availableSemesters: [CurriculumSemester]
    {
        CurriculumSemester.candidates(in: studyPeriod).reversed()
    }

    var automaticSemester: CurriculumSemester
    {
        CurriculumSemester(year: studyPeriod.latestYear, term: studyPeriod.latestTerm)
    }

    /// 学制缩短或日期变化时只校正选择，不修改存档。有效的手选学期继续保留。
    func updateStudyPeriod(_ period: StudyPeriod)
    {
        if studyPeriod != period { studyPeriod = period }
        if !isUsingAutomaticSemester && period.contains(year: currentYear, term: currentTerm) { return }
        guard !isUsingAutomaticSemester || currentSemester != automaticSemester else { return }
        useAutomaticSemester()
    }

    /// 当前课表学期。设置页切换后与 currentYear/currentTerm 成对变化。
    var currentSemester: CurriculumSemester
    {
        CurriculumSemester(year: currentYear, term: currentTerm)
    }

    /// 当前课表学期对应的课表；当前学期没有课表时为空。
    var currentTimetable: SemesterTimetable?
    {
        timetable(for: currentSemester)
    }

    func timetable(for semester: CurriculumSemester) -> SemesterTimetable?
    {
        semesters.first { $0.semester == semester }
    }

    func isCurrent(_ semester: CurriculumSemester) -> Bool
    {
        semester == currentSemester
    }

    /// 设置页切换当前课表学期：校验 1/2 后成对保存学年、学期，并立即刷新所有课表联动。
    @discardableResult
    func setCurrentSemester(year: Int, term: Int) -> Bool
    {
        guard studyPeriod.contains(year: year, term: term),
              let semester = CurriculumSemester(validatingYear: year, term: term) else { return false }

        currentYear = semester.year
        currentTerm = semester.term
        isUsingAutomaticSemester = false
        defaults.set(semester.year, forKey: PreferenceKey.curriculumCurrentYear)
        defaults.set(semester.term, forKey: PreferenceKey.curriculumCurrentTerm)
        refreshCurrentTimetableDependents(resetSharedWeek: true)
        return true
    }

    @discardableResult
    func setCurrentSemester(_ semester: CurriculumSemester) -> Bool
    {
        setCurrentSemester(year: semester.year, term: semester.term)
    }

    /// 切换学年尽量保留上/下学期。新学年下学期尚未开始时改用上学期。
    @discardableResult
    func setCurrentYear(_ year: Int) -> Bool
    {
        guard let lastTerm = studyPeriod.terms(in: year).last else { return false }
        return setCurrentSemester(year: year, term: min(currentTerm, lastTerm))
    }

    /// 恢复按日期自动推算当前学期。
    func useAutomaticSemester()
    {
        let inferred = automaticSemester
        isUsingAutomaticSemester = true
        defaults.removeObject(forKey: PreferenceKey.curriculumCurrentYear)
        defaults.removeObject(forKey: PreferenceKey.curriculumCurrentTerm)
        currentYear = inferred.year
        currentTerm = inferred.term
        if !hasUnmigratedLegacyData { refreshCurrentTimetableDependents(resetSharedWeek: true) }
    }

    private static func loadManualSemester(defaults: UserDefaults) -> CurriculumSemester?
    {
        guard let year = defaults.object(forKey: PreferenceKey.curriculumCurrentYear) as? Int,
              let term = defaults.object(forKey: PreferenceKey.curriculumCurrentTerm) as? Int
        else { return nil }
        return CurriculumSemester(validatingYear: year, term: term)
    }

    func lastUpdatedAt() -> Date?
    {
        defaults.object(forKey: lastUpdatedKey) as? Date
    }

    // MARK: - 写入

    /// 保存某学期的完整课程列表；不会清除该学期的导入元数据。
    @discardableResult
    func saveCourses(
        _ courses: [Course],
        for semester: CurriculumSemester,
        semesterStart: Date? = nil,
        importSource: CurriculumImportSource? = nil,
        importedAt: Date? = nil
    ) -> Bool
    {
        var timetable = timetable(for: semester) ?? SemesterTimetable(semester: semester)
        timetable.courses = courses
        if let semesterStart
        {
            timetable.startDate = SemesterTimetable.normalizedStartDate(semesterStart)
        }
        if let importSource { timetable.importSource = importSource }
        if let importedAt { timetable.importedAt = importedAt }

        guard writeTimetable(timetable) else { return false }
        refreshIfCurrent(semester)
        return true
    }

    /// 保存某学期的开学日期；传 nil 表示清除日期。
    @discardableResult
    func saveSemesterStartDate(_ date: Date?, for semester: CurriculumSemester) -> Bool
    {
        var timetable = timetable(for: semester) ?? SemesterTimetable(semester: semester)
        timetable.startDate = date.map { SemesterTimetable.normalizedStartDate($0) }

        guard writeTimetable(timetable) else { return false }
        refreshIfCurrent(semester)
        return true
    }

    /// 只替换某学期的导入课程，保留手动课程以及可匹配课程的简称、颜色和优先级。
    /// 目标学期由调用方在发起请求时固定，不自动切换当前学期。
    @discardableResult
    func replaceImportedCourses(
        _ imported: [Course],
        for semester: CurriculumSemester,
        semesterStart: Date?,
        source: CurriculumImportSource,
        importedAt: Date? = nil
    ) -> Bool
    {
        // 空结果不清空历史课表。
        guard !imported.isEmpty else { return false }

        let existing = timetable(for: semester)
        let manual = existing?.courses.filter(\.isManual) ?? []
        let previousImported = existing?.courses.filter { !$0.isManual } ?? []
        let merged = manual + Self.preservingMetadata(in: imported, from: previousImported)

        var timetable = existing ?? SemesterTimetable(semester: semester)
        timetable.courses = merged
        if timetable.startDate == nil, let semesterStart
        {
            // 已确认过的开学日期优先于后续导入结果。
            timetable.startDate = SemesterTimetable.normalizedStartDate(semesterStart)
        }
        // 两个来源都只给排课周次。每次整学期重导都重新估算，避免沿用上次的较大值。
        timetable.totalWeeks = imported.lazy.flatMap(\.weekList).max() ?? SemesterTimetable.defaultTotalWeeks
        timetable.importSource = source
        timetable.importedAt = importedAt ?? now()

        guard writeTimetable(timetable) else { return false }
        refreshIfCurrent(semester)
        return true
    }

    /// 补写考核方式，只有指定导入课程会更新。
    @discardableResult
    func supplementAssessmentMethods(
        _ methodsByName: [String: String],
        for semester: CurriculumSemester,
        importedCourseIDs: Set<String>
    ) -> Int
    {
        guard var timetable = timetable(for: semester) else { return 0 }
        var matched = 0
        timetable.courses = timetable.courses.map
        { course in
            guard importedCourseIDs.contains(course.id),
                  let method = methodsByName[course.name]
            else { return course }
            matched += 1
            guard course.assessmentMethod != method else { return course }
            var updated = course
            updated.assessmentMethod = method
            return updated
        }

        guard matched > 0, writeTimetable(timetable) else { return 0 }
        refreshIfCurrent(semester)
        return matched
    }

    // MARK: - 当前学期联动

    /// 首次进入 App、完成旧数据与提醒偏好迁移后，发布一次当前学期。
    func bootstrap()
    {
        guard !didBootstrap else { return }
        didBootstrap = true
        guard !hasUnmigratedLegacyData else { return }

        CurriculumNotificationManager.shared.migrateLegacySelectionIfNeeded(
            timetables: semesters,
            defaults: defaults
        )
        refreshCurrentTimetableDependents(resetSharedWeek: true)
    }

    /// 重新把当前学期的课表发布给 Widget、下节课组件、课程提醒和首页。
    func refreshCurrentTimetableDependents(resetSharedWeek: Bool = false)
    {
        let semester = currentSemester
        let timetable = timetable(for: semester)
        currentTimetableSync(semester, timetable, resetSharedWeek)
        defaults.set(now(), forKey: lastUpdatedKey)
        NotificationCenter.default.post(name: .homeNextEventsDidChange, object: nil)
        NotificationCenter.default.post(name: .curriculumCurrentTimetableDidChange, object: nil)
    }

    /// 用户确认旧课表所属学期后归档，并完成此前因待确认而延后的提醒迁移与同步。
    @discardableResult
    func confirmPendingLegacyTimetable(in semester: CurriculumSemester) -> Bool
    {
        guard let pending = pendingLegacyTimetable, semester.isValid else { return false }

        var timetable = timetable(for: semester) ?? SemesterTimetable(semester: semester)
        let existingIDs = Set(timetable.courses.map(\.id))
        let additions = pending.courses.filter { !existingIDs.contains($0.id) }
        timetable.courses.append(contentsOf: additions)
        if timetable.startDate == nil, let startDate = pending.startDate
        {
            timetable.startDate = SemesterTimetable.normalizedStartDate(startDate)
        }
        timetable.totalWeeks = max(
            timetable.totalWeeks,
            timetable.courses.flatMap(\.weekList).max() ?? 0
        )

        guard writeTimetable(timetable) else { return false }
        pendingLegacyTimetable = nil
        hasUnmigratedLegacyData = false
        defaults.set(true, forKey: Self.legacyMigrationKey)
        CurriculumNotificationManager.shared.migrateLegacySelectionIfNeeded(
            timetables: semesters,
            defaults: defaults
        )
        refreshCurrentTimetableDependents(resetSharedWeek: true)
        return true
    }

    private func refreshIfCurrent(_ semester: CurriculumSemester)
    {
        guard semester == currentSemester else { return }
        refreshCurrentTimetableDependents()
    }

    /// 把当前学期真正写入 Widget、提醒与首页依赖的系统存储。
    private static func syncSystemState(
        semester: CurriculumSemester,
        timetable: SemesterTimetable?,
        resetSharedWeek: Bool
    )
    {
        let courses = timetable?.courses ?? []

        CurriculumWidgetSync.sync(semester: semester, timetable: timetable, resetWeek: resetSharedWeek)
        NextCourseSync.sync(courses: courses, semesterStart: timetable?.startDate)
        CurriculumNotificationManager.shared.rescheduleAllNotifications(
            courses: courses,
            semesterStart: timetable?.startDate,
            semester: semester
        )
    }

    // MARK: - 存储

    private func loadFromStorage()
    {
        guard let data = defaults.data(forKey: Self.storageKey) else { return }
        do
        {
            let decoded = try JSONDecoder().decode([SemesterTimetable].self, from: data)
            semesters = decoded.sorted { $0.semester < $1.semester }
        }
        catch
        {
            // 已有存储损坏时保留现场，不触发旧数据迁移或 Widget 覆盖。
            hasUnmigratedLegacyData = true
            print("❌ 多学期课表读取失败: \(error)")
        }
    }

    private func migrateLegacyDataIfNeeded()
    {
        guard !defaults.bool(forKey: Self.legacyMigrationKey) else { return }
        guard !hasUnmigratedLegacyData else { return }

        // 新结构已经存在过数据（包括用户主动清空后的空数组）时不再迁移。
        if defaults.data(forKey: Self.storageKey) != nil
        {
            defaults.set(true, forKey: Self.legacyMigrationKey)
            return
        }

        let legacyData = defaults.data(forKey: PreferenceKey.legacyCourses)
        var legacyCourses: [Course] = []
        if let legacyData
        {
            guard let decoded = try? JSONDecoder().decode([Course].self, from: legacyData) else
            {
                // 只有 Widget 精简数据时绝不覆盖完整课表；等待用户重新导入。
                hasUnmigratedLegacyData = true
                return
            }
            legacyCourses = decoded
        }

        let legacyStartDate = legacySemesterStartDate()
        guard !legacyCourses.isEmpty || legacyStartDate != nil else
        {
            defaults.set(true, forKey: Self.legacyMigrationKey)
            return
        }

        guard let migrated = makeLegacyTimetables(courses: legacyCourses, startDate: legacyStartDate)
        else
        {
            // 旧课表的学期无法确认时保留原表和旧学期时间戳，等待用户确认，不猜测归档。
            pendingLegacyTimetable = PendingLegacyTimetable(courses: legacyCourses, startDate: legacyStartDate)
            hasUnmigratedLegacyData = true
            return
        }
        guard !migrated.isEmpty, writeSemesters(migrated) else
        {
            hasUnmigratedLegacyData = true
            return
        }

        // 写入并回读成功后才标记迁移完成；旧的 saved_courses / 时间戳仍保留。
        defaults.set(true, forKey: Self.legacyMigrationKey)
    }

    private func legacySemesterStartDate() -> Date?
    {
        let timestamp = defaults.double(forKey: PreferenceKey.semesterStartDateTimestamp)
        guard timestamp > 0 else { return nil }
        return Date(timeIntervalSince1970: timestamp)
    }

    /// 返回 nil 表示无法确认旧课表的归属，需保留旧数据等待确认。
    private func makeLegacyTimetables(courses: [Course], startDate: Date?) -> [SemesterTimetable]?
    {
        var grouped: [CurriculumSemester: [Course]] = [:]
        var unassigned: [Course] = []

        for course in courses
        {
            if let semester = CurriculumSemester(legacyTerm: course.term)
            {
                grouped[semester, default: []].append(course)
            }
            else
            {
                unassigned.append(course)
            }
        }

        // 开学日期能确定旧表学期；没日期时，只有已识别的学期唯一时才能接收无 term 的手动课。
        let fallbackSemester: CurriculumSemester?
        if let startDate
        {
            fallbackSemester = CurriculumSemester.inferred(on: startDate)
        }
        else if grouped.count == 1
        {
            fallbackSemester = grouped.keys.first
        }
        else
        {
            fallbackSemester = nil
        }

        if !unassigned.isEmpty
        {
            guard let fallbackSemester else { return nil }
            grouped[fallbackSemester, default: []].append(contentsOf: unassigned)
        }
        if startDate != nil, let fallbackSemester, grouped[fallbackSemester] == nil
        {
            grouped[fallbackSemester] = []
        }

        return grouped.map
        { semester, courses in
            let maxWeek = courses.flatMap(\.weekList).max() ?? 0
            let normalizedStart = semester == fallbackSemester
                ? startDate.map { SemesterTimetable.normalizedStartDate($0) }
                : nil
            return SemesterTimetable(
                semester: semester,
                startDate: normalizedStart,
                totalWeeks: max(SemesterTimetable.defaultTotalWeeks, maxWeek),
                courses: courses
            )
        }
        .sorted { $0.semester < $1.semester }
    }

    private func writeTimetable(_ timetable: SemesterTimetable) -> Bool
    {
        var updated = semesters
        if let index = updated.firstIndex(where: { $0.semester == timetable.semester })
        {
            updated[index] = timetable
        }
        else
        {
            updated.append(timetable)
        }
        return writeSemesters(updated)
    }

    /// 编码写入并回读校验；失败时恢复原存储，保证内存与磁盘一致。
    private func writeSemesters(_ updated: [SemesterTimetable]) -> Bool
    {
        let sorted = updated.sorted { $0.semester < $1.semester }
        guard let data = try? JSONEncoder().encode(sorted) else { return false }

        let previous = defaults.data(forKey: Self.storageKey)
        defaults.set(data, forKey: Self.storageKey)
        guard let readBack = defaults.data(forKey: Self.storageKey),
              let decoded = try? JSONDecoder().decode([SemesterTimetable].self, from: readBack),
              decoded == sorted
        else
        {
            if let previous
            {
                defaults.set(previous, forKey: Self.storageKey)
            }
            else
            {
                defaults.removeObject(forKey: Self.storageKey)
            }
            return false
        }

        semesters = sorted
        return true
    }

    /// 重导时按课程名称和时间段匹配旧课程，沿用用户调整过的展示信息。
    private static func preservingMetadata(
        in imported: [Course],
        from previous: [Course]
    ) -> [Course]
    {
        var remaining = previous
        return imported.map
        { course in
            let exactIDIndex = remaining.firstIndex { $0.id == course.id }
            let key = metadataKey(for: course)
            let matchIndex = exactIDIndex
                ?? remaining.firstIndex { metadataKey(for: $0) == key }
            guard let index = matchIndex else { return course }

            let old = remaining.remove(at: index)
            var updated = course
            updated.shortName = old.shortName
            updated.colorRandom = old.colorRandom
            updated.customColorHex = old.customColorHex
            updated.priority = old.priority
            if updated.assessmentMethod == nil { updated.assessmentMethod = old.assessmentMethod }
            return updated
        }
    }

    private static func metadataKey(for course: Course) -> String
    {
        [
            course.name,
            String(course.day),
            String(course.start),
            String(course.step),
            course.courseType.rawValue,
        ].joined(separator: "|")
    }
}
