import Foundation

struct TeachingEvaluation: Equatable
{
    let teachingClassID: String
    let teacherID: String
    let courseName: String
    let teacherName: String
    let className: String
    let status: String
    let statusName: String

    var isSubmitted: Bool { status == "1" }
    var isSaved: Bool { status == "0" }

    var displayStatus: String
    {
        if !statusName.isEmpty { return statusName }
        if isSubmitted { return "已提交" }
        if isSaved { return "已保存" }
        return status.isEmpty || status == "-1" ? "未评" : "状态待确认"
    }
}

struct TeachingEvaluationSummary
{
    let pendingCount: Int?
    let savedCount: Int?
    let submittedCount: Int?
    let notice: String
}

struct TeachingEvaluationSnapshot
{
    let summary: TeachingEvaluationSummary
    let evaluations: [TeachingEvaluation]
}
