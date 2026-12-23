import Foundation

/// 已选课程 ↔ 目录教学班的匹配规则（纯函数，便于单测）。
///
/// 选课规则是“一门课程最多可选 1 个教学班/志愿”：
/// - 精确匹配（`exactMatch`）只认教学班 ID 或本次会话的选择 token，用于“退选”入口；
/// - 同课程其它教学班（`otherClassMatch`）按课程 ID 或课程号判断，用于禁用按钮并提示先退选。
enum SelectedCourseMatching
{
    static func normalizedIdentifier(_ value: String) -> String
    {
        value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// 精确到教学班：教学班 ID 或本次会话的选择 token 任一相同即视为同一个班。
    static func exactMatch(for course: CourseSearchResult, in selectedCourses: [SelectedCourse]) -> SelectedCourse?
    {
        let classID = normalizedIdentifier(course.teachingClassID)
        let selectionToken = normalizedIdentifier(course.selectionToken)
        guard !classID.isEmpty || !selectionToken.isEmpty else { return nil }

        return selectedCourses.first
        { selected in
            if !classID.isEmpty,
               normalizedIdentifier(selected.teachingClassID) == classID
            {
                return true
            }
            guard !selectionToken.isEmpty else { return false }
            return selected.selectionTokens.contains
            { normalizedIdentifier($0) == selectionToken }
        }
    }

    /// 同一门课程（课程 ID 或课程号相同）的另一个已选教学班；已精确命中本班时返回 nil。
    static func otherClassMatch(for course: CourseSearchResult, in selectedCourses: [SelectedCourse]) -> SelectedCourse?
    {
        guard exactMatch(for: course, in: selectedCourses) == nil else { return nil }
        return selectedCourses.first { isSameCourse($0, as: course) }
    }

    /// 与 CourseMutationService 的选课预检同一口径：课程 ID 或课程号相同即同一门课。
    static func isSameCourse(_ selected: SelectedCourse, as course: CourseSearchResult) -> Bool
    {
        (!selected.courseID.isEmpty && selected.courseID == course.courseID)
            || (!(selected.courseCode ?? "").isEmpty && selected.courseCode == course.courseCode)
    }

    static func sameCourse(_ lhs: SelectedCourse, _ rhs: SelectedCourse) -> Bool
    {
        (!lhs.courseID.isEmpty && lhs.courseID == rhs.courseID)
            || (!(lhs.courseCode ?? "").isEmpty && lhs.courseCode == rhs.courseCode)
    }

    static func contains(course: CourseSearchResult, in selectedCourses: [SelectedCourse]) -> Bool
    {
        selectedCourses.contains { isSameCourse($0, as: course) }
    }

    static func contains(course: SelectedCourse, in selectedCourses: [SelectedCourse]) -> Bool
    {
        selectedCourses.contains { sameCourse($0, course) }
    }
}
