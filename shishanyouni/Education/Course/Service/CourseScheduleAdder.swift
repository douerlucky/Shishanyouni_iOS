import Foundation

/// 全校课程查询 → 课表 的纯逻辑：目标学期解析、重复判断与写入。
///
/// 目标学期始终来自查询结果自带的 `xnm` / `xqm`，与 `CurriculumStore.currentSemester` 无关；
/// 只有用户主动选择「添加并切换学期」时才会改动当前学期。
enum CourseScheduleAdder
{
    /// 把查询结果的学期字段解析成课表学期。
    ///
    /// 学校直连的 `xqm` 是 `3 / 12`，狮山有你是 `1 / 2`，`CurriculumSemester(legacyTerm:)` 两种都兼容。
    static func targetSemester(for course: CourseInfo) -> CurriculumSemester?
    {
        let year = course.xnm.trimmingCharacters(in: .whitespacesAndNewlines)
        let term = course.xqm.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !year.isEmpty, !term.isEmpty else { return nil }
        return CurriculumSemester(legacyTerm: "\(year)-\(term)")
    }

    static func isSameScheduleCourse(_ lhs: Course, _ rhs: Course) -> Bool
    {
        lhs.name == rhs.name
            && lhs.day == rhs.day
            && lhs.start == rhs.start
            && lhs.step == rhs.step
            && lhs.room == rhs.room
            && lhs.teacher == rhs.teacher
            && lhs.weekList == rhs.weekList
    }

    /// 过滤掉目标学期里已经存在的同一课程（同时间、同地点、同教师、同周次）。
    static func newCourses(_ parsed: [Course], existing: [Course]) -> [Course]
    {
        parsed.filter { candidate in
            !existing.contains(where: { isSameScheduleCourse($0, candidate) })
        }
    }

    /// 写入目标学期：优先走 `saveCourseGroup`（重复校验 + 保存失败回滚 + 提醒同步）。
    ///
    /// 全校课程可查询当前学年前 3 年，可能超出学制内的「可选学期」范围；
    /// 这类学期不在课表选择器里，但仍是查询结果自带的学期，仍按课程归属写入该学期。
    @MainActor
    static func add(_ courses: [Course], to semester: CurriculumSemester, in store: CurriculumStore) throws
    {
        if store.availableSemesters.contains(semester)
        {
            try store.saveCourseGroup(courses, replacing: nil, from: semester, to: semester)
        }
        else
        {
            let existing = store.timetable(for: semester)?.courses ?? []
            guard store.saveCourses(existing + courses, for: semester) else
            {
                throw CurriculumStore.CourseEditError.saveFailed
            }
        }
    }
}
