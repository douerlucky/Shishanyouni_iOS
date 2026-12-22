import Combine
import Foundation

/// 学期归属无法从旧课表字段确认的课程，等待用户选择学期后再归档。
struct PendingLegacyTimetable: Codable, Equatable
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
    private static let pendingLegacyTimetableKey = "curriculum_pending_legacy_timetable_v1"
    private static let legacySemesterRepairKey = "curriculum_legacy_semester_repaired_v1"
    /// 自动选择单独保存，方便用户取消手选后回到原来的课表。
    private static let automaticSemesterYearKey = "curriculum_automatic_year_v1"
    private static let automaticSemesterTermKey = "curriculum_automatic_term_v1"

    typealias CurrentTimetableSync = @MainActor (CurriculumSemester, SemesterTimetable?, Bool) -> Void

    @Published private(set) var semesters: [SemesterTimetable] = []
    @Published private(set) var studyPeriod: StudyPeriod
    /// 旧版课表学期无法确认时暂存的课程，等待用户确认归档学期。
    @Published private(set) var pendingLegacyTimetable: PendingLegacyTimetable?
    /// 手动指定优先，选“自动”时清空手选值。
    @Published private(set) var manualSemester: CurriculumSemester?
    @Published private(set) var automaticSemester: CurriculumSemester

    var currentSemester: CurriculumSemester { manualSemester ?? automaticSemester }
    var isUsingAutomaticSemester: Bool { manualSemester == nil }

    private let defaults: UserDefaults
    private let now: () -> Date
    private let currentTimetableSync: CurrentTimetableSync
    private let lastUpdatedKey = "curriculum_last_updated"
    private var didBootstrap = false
    private var hasUnmigratedLegacyData = false
    private var storageReadFailed = false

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
        let period = StudyPeriod(username: "", date: date)
        studyPeriod = period
        if let manual = Self.loadManualSemester(defaults: defaults),
           period.contains(year: manual.year, term: manual.term) {
            manualSemester = manual
        }
        if let saved = Self.loadAutomaticSemester(defaults: defaults),
           period.contains(year: saved.year, term: saved.term) {
            automaticSemester = saved
        } else {
            automaticSemester = CurriculumSemester.inferred(on: date)
            saveAutomaticSemester(automaticSemester)
        }
        loadFromStorage()
        restorePendingLegacyTimetable()
        if migrateLegacy { migrateLegacyDataIfNeeded() }
    }

    // MARK: - 读取

    /// 选择器的范围只取决于账号与日期，切换当前学年或读取旧缓存不扩大范围。
    var availableSemesters: [CurriculumSemester]
    {
        CurriculumSemester.candidates(in: studyPeriod).reversed()
    }

    /// 开放新学期只扩大可选范围。只有新课表和开学日都已就绪，自动学期才会前进。
    func updateStudyPeriod(_ period: StudyPeriod)
    {
        if studyPeriod != period { studyPeriod = period }
        let latest = CurriculumSemester(year: period.latestYear, term: period.latestTerm)
        if !period.contains(year: automaticSemester.year, term: automaticSemester.term) {
            updateAutomaticSemester(latest)
        } else if let timetable = timetable(for: latest) {
            advanceAutomaticSemesterIfReady(timetable)
        }
        if let manualSemester, !period.contains(year: manualSemester.year, term: manualSemester.term) {
            useAutomaticSemester()
        }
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

    func weeks(for semester: CurriculumSemester) -> ClosedRange<Int>
    {
        timetable(for: semester)?.selectableWeeks(on: now()) ?? 1 ... SemesterTimetable.defaultTotalWeeks
    }

    /// 设置页选定完整学期后，保存并刷新课表联动。
    @discardableResult
    func setCurrentSemester(_ semester: CurriculumSemester) -> Bool
    {
        guard semester.isValid, studyPeriod.contains(year: semester.year, term: semester.term) else { return false }

        manualSemester = semester
        defaults.set(semester.year, forKey: PreferenceKey.curriculumCurrentYear)
        defaults.set(semester.term, forKey: PreferenceKey.curriculumCurrentTerm)
        refreshCurrentTimetableDependents(resetSharedWeek: true)
        return true
    }

    func useAutomaticSemester()
    {
        guard manualSemester != nil else { return }
        manualSemester = nil
        defaults.removeObject(forKey: PreferenceKey.curriculumCurrentYear)
        defaults.removeObject(forKey: PreferenceKey.curriculumCurrentTerm)
        if !hasUnmigratedLegacyData { refreshCurrentTimetableDependents(resetSharedWeek: true) }
    }

    private func advanceAutomaticSemesterIfReady(_ timetable: SemesterTimetable)
    {
        guard timetable.semester > automaticSemester,
              studyPeriod.contains(year: timetable.year, term: timetable.term),
              timetable.startDate != nil, timetable.courses.contains(where: { !$0.isManual })
        else { return }
        updateAutomaticSemester(timetable.semester)
    }

    private func updateAutomaticSemester(_ semester: CurriculumSemester)
    {
        automaticSemester = semester
        saveAutomaticSemester(semester)
        if isUsingAutomaticSemester && !hasUnmigratedLegacyData {
            refreshCurrentTimetableDependents(resetSharedWeek: true)
        }
    }

    private func saveAutomaticSemester(_ semester: CurriculumSemester)
    {
        defaults.set(semester.year, forKey: Self.automaticSemesterYearKey)
        defaults.set(semester.term, forKey: Self.automaticSemesterTermKey)
    }

    private static func loadAutomaticSemester(defaults: UserDefaults) -> CurriculumSemester?
    {
        guard let year = defaults.object(forKey: automaticSemesterYearKey) as? Int,
              let term = defaults.object(forKey: automaticSemesterTermKey) as? Int
        else { return nil }
        return CurriculumSemester(validatingYear: year, term: term)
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

    enum CourseEditError: String, LocalizedError
    {
        case unavailable = "所选学期已不可用，请重新选择。"
        case locked = "学校导入的课程不能更改所属学期。"
        case changed = "课程已发生变化，请重新打开编辑页。"
        case duplicate = "所选学期已有相同课程，请检查课程和上课时间。"
        case saveFailed = "课表保存失败，原课程已保留。"

        var errorDescription: String? { rawValue }
    }

    /// 新增、编辑和右滑移动共用一次保存。用打开表单时的课程核对原表，避免覆盖后来的修改。
    func saveCourseGroup(_ courses: [Course], replacing group: CourseGroup?,
                         from original: CurriculumSemester, to semester: CurriculumSemester) throws
    {
        guard availableSemesters.contains(semester) else { throw CourseEditError.unavailable }
        let target = timetable(for: semester) ?? SemesterTimetable(semester: semester)
        var source = target
        if let group
        {
            guard original == semester || group.isManual else { throw CourseEditError.locked }
            guard let stored = timetable(for: original) else { throw CourseEditError.changed }
            let slots = stored.courses.filter { CourseGroupKey(course: $0) == group.id }
            guard !slots.isEmpty, CourseGroup(id: group.id, courses: slots).courses == group.courses
            else { throw CourseEditError.changed }
            source = stored
        }

        let old = group?.courses ?? []
        let moving = source.semester != semester
        let slotKeys = courses.map(Self.slotKey)
        guard Set(slotKeys).count == slotKeys.count else { throw CourseEditError.duplicate }
        if (group == nil || moving), courses.contains(where: { Self.alreadyScheduled($0, in: target) })
        {
            throw CourseEditError.duplicate
        }

        var updated = courses
        for index in updated.indices where updated[index].isManual {
            updated[index].term = semester.storageString
        }
        guard writeCourseChange(removing: old, from: source, adding: updated, to: target)
        else { throw CourseEditError.saveFailed }
        if source.semester == currentSemester || semester == currentSemester {
            refreshCurrentTimetableDependents()
        }
    }

    private static func slotKey(_ course: Course) -> String
    {
        [
            String(course.day), String(course.start), String(course.step),
            course.parsedWeeks.sorted().map(String.init).joined(separator: ","),
            course.courseType.rawValue
        ].joined(separator: "|")
    }

    /// 用户可能已在目标学期手动补录。同一时段的同名课保留原记录，不自动合并或覆盖。
    private static func alreadyScheduled(_ course: Course, in target: SemesterTimetable) -> Bool
    {
        target.courses.contains {
            $0.id == course.id || ($0.name == course.name && $0.day == course.day &&
                $0.start == course.start && $0.step == course.step && $0.parsedWeeks == course.parsedWeeks)
        }
    }

    /// 先一次写入受影响的课表，回读成功后再处理保留和删除的时段提醒。
    private func writeCourseChange(removing old: [Course], from source: SemesterTimetable,
                                   adding new: [Course], to target: SemesterTimetable) -> Bool
    {
        let moving = source.semester != target.semester
        var from = source
        from.courses.removeAll { old.contains($0) }
        var to = moving ? target : from
        // 仅在原学期编辑时同步同名课程的颜色，移入时保留目标课表原有配色。
        if !moving, let first = new.first {
            for index in to.courses.indices where to.courses[index].name == first.name {
                to.courses[index].colorRandom = first.colorRandom
                to.courses[index].customColorHex = first.customColorHex
            }
        }
        to.courses.append(contentsOf: new)

        var updated = semesters.filter { $0.semester != from.semester && $0.semester != to.semester }
        if moving { updated.append(from) }
        updated.append(to)
        guard writeSemesters(updated) else { return false }

        let removed = Set(old.map(\.id)).subtracting(from.courses.map(\.id))
        let retained = Set(new.map(\.id))
        let reminders = CurriculumNotificationManager.shared
        if moving {
            reminders.moveReminderPreferences(for: removed.intersection(retained), from: source.semester,
                                              to: target.semester, defaults: defaults)
        }
        reminders.removeReminderPreferences(for: removed.subtracting(retained), in: source.semester, defaults: defaults)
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
        advanceAutomaticSemesterIfReady(timetable)
        return true
    }

    /// 只替换某学期的导入课程，保留手动课程以及可匹配课程的简称、颜色和优先级。
    /// 手动指定的当前学期保持不变。自动模式下，导入带开学日期的新学期会立即切换。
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
        let reminderMappings = Self.reminderMappings(from: previousImported, to: imported)
        let merged = manual + Self.preservingMetadata(in: imported, from: previousImported)

        var timetable = existing ?? SemesterTimetable(semester: semester)
        timetable.courses = merged
        if let semesterStart
        {
            // 学校最新返回的开学日期优先。用户可在设置中再次调整。
            timetable.startDate = SemesterTimetable.normalizedStartDate(semesterStart)
        }
        // 两个来源都只给排课周次。每次整学期重导都重新估算，避免沿用上次的较大值。
        timetable.totalWeeks = imported.lazy.flatMap(\.weekList).max() ?? SemesterTimetable.defaultTotalWeeks
        timetable.importSource = source
        timetable.importedAt = importedAt ?? now()

        guard writeTimetable(timetable) else { return false }
        CurriculumNotificationManager.shared.replaceReminderPreferences(
            reminderMappings, in: semester, defaults: defaults
        )
        refreshIfCurrent(semester)
        advanceAutomaticSemesterIfReady(timetable)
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
        defaults.removeObject(forKey: Self.pendingLegacyTimetableKey)
        hasUnmigratedLegacyData = false
        finishLegacyMigration()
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
            storageReadFailed = true
            print("❌ 多学期课表读取失败: \(error)")
        }
    }

    private func migrateLegacyDataIfNeeded()
    {
        guard !hasUnmigratedLegacyData, !defaults.bool(forKey: Self.legacySemesterRepairKey) else { return }
        if defaults.bool(forKey: Self.legacyMigrationKey)
        {
            if repairLegacySemester() { finishLegacyMigration() }
            return
        }

        // 新结构已经存在过数据（包括用户主动清空后的空数组）时不再迁移。
        if defaults.data(forKey: Self.storageKey) != nil
        {
            finishLegacyMigration()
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
            finishLegacyMigration()
            return
        }

        guard let migrated = makeLegacyTimetables(courses: legacyCourses, startDate: legacyStartDate)
        else
        {
            // 旧课表的学期无法确认时保留原表和旧学期时间戳，等待用户确认，不猜测归档。
            pendingLegacyTimetable = PendingLegacyTimetable(courses: legacyCourses, startDate: legacyStartDate)
            persistPendingLegacyTimetable()
            hasUnmigratedLegacyData = true
            return
        }
        guard !migrated.isEmpty, writeSemesters(migrated) else
        {
            hasUnmigratedLegacyData = true
            return
        }

        // 写入并回读成功后才标记迁移完成；旧的 saved_courses / 时间戳仍保留。
        finishLegacyMigration()
    }

    private func finishLegacyMigration()
    {
        defaults.set(true, forKey: Self.legacyMigrationKey)
        defaults.set(true, forKey: Self.legacySemesterRepairKey)
        defaults.removeObject(forKey: Self.pendingLegacyTimetableKey)
    }

    private func persistPendingLegacyTimetable()
    {
        guard let pendingLegacyTimetable,
              let data = try? JSONEncoder().encode(pendingLegacyTimetable)
        else { return }
        defaults.set(data, forKey: Self.pendingLegacyTimetableKey)
    }

    private func restorePendingLegacyTimetable()
    {
        guard let data = defaults.data(forKey: Self.pendingLegacyTimetableKey),
              let pending = try? JSONDecoder().decode(PendingLegacyTimetable.self, from: data)
        else { return }
        pendingLegacyTimetable = pending
        hasUnmigratedLegacyData = true
    }

    /// 1.8 可能把无学期的手动课和开学日留在前一学期。旧快照仅用来核对归属，
    /// 移动的是现在仍存在的记录，避免恢复已删除的课或覆盖升级后的编辑。
    private func repairLegacySemester() -> Bool
    {
        guard !semesters.isEmpty, let data = defaults.data(forKey: PreferenceKey.legacyCourses),
              let legacy = try? JSONDecoder().decode([Course].self, from: data), !legacy.isEmpty
        else { return true }

        let terms = Set(legacy.compactMap { CurriculumSemester(legacyTerm: $0.term) })
        guard terms.count <= 1 else { return true }
        let manualIDs = Set(legacy.filter {
            $0.isManual && CurriculumSemester(legacyTerm: $0.term) == nil
        }.map(\.id))

        for var source in semesters
        {
            let next = source.term == 1 ? CurriculumSemester(year: source.year, term: 2)
                                        : CurriculumSemester(year: source.year + 1, term: 1)
            if let known = terms.first, known != next { continue }

            // 全局开学时间戳会被 Widget 同步改写，必须查看 1.8 已存入各学期的日期。
            let misplacedDate = source.startDate.flatMap { date -> Date? in
                let month = Calendar.school.component(.month, from: date)
                guard month == (source.term == 1 ? 1 : 8), CurriculumSemester.inferred(on: date) == next
                else { return nil }
                return date
            }
            guard terms.first == next || misplacedDate != nil else { continue }

            var target = timetable(for: next) ?? SemesterTimetable(semester: next)
            let moving = source.courses.filter {
                $0.isManual && manualIDs.contains($0.id) && CurriculumSemester(legacyTerm: $0.term) == nil
                    && !Self.alreadyScheduled($0, in: target)
            }
            // 即使用户已经手动重建了同一门课，也要把旧版误存的开学日期移到正确学期。
            guard !moving.isEmpty || (misplacedDate != nil && terms.first == next)
            else { continue }
            if let misplacedDate
            {
                if target.startDate == nil { target.startDate = misplacedDate }
                source.startDate = nil
            }
            return writeCourseChange(removing: moving, from: source, adding: moving, to: target)
        }
        return true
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

        // 单学期课表以课程自带的学期为准。只有无法唯一确定时才用开学日期推算。
        let fallbackSemester = grouped.count == 1
            ? grouped.keys.first
            : startDate.map { CurriculumSemester.inferred(on: $0) }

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
        // 读取失败时不能用一次导入覆盖无法解码的原始存档，先保留现场等待修复。
        guard !storageReadFailed else { return false }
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

    private static func reminderMappings(from old: [Course], to new: [Course]) -> [(old: String, new: String)]
    {
        var remaining = old
        var mappings: [(old: String, new: String)] = []
        for course in new
        {
            guard let index = remaining.firstIndex(where: { $0.id == course.id })
                    ?? remaining.firstIndex(where: { metadataKey(for: $0) == metadataKey(for: course) })
            else { continue }
            let previous = remaining.remove(at: index)
            if previous.id != course.id { mappings.append((previous.id, course.id)) }
        }
        return mappings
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
