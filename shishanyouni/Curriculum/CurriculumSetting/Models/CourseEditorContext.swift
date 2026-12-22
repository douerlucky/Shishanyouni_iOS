import Foundation

/// 打开编辑页时固定来源学期和课程，避免页面刷新后误改另一张课表。
struct CourseEditorContext: Identifiable
{
    let id = UUID()
    let semester: CurriculumSemester
    var group: CourseGroup?
    var day = 1
    var period = 1
}
