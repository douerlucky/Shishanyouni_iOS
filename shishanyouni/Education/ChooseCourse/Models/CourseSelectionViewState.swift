import Foundation

struct PendingSelection
{
    let course: CourseSearchResult
    let childClass: CourseChildClass
    let cookie: String
    let semester: SelectedCourseSemester
    let session: CourseSelectionSession
}

struct PendingParentSelection
{
    let course: CourseSearchResult
    let cookie: String
    let semester: SelectedCourseSemester
    let session: CourseSelectionSession
}

struct ParentSelectionState: Identifiable
{
    let id = UUID()
    let course: CourseSearchResult
    let parentClasses: [CourseSearchResult]
    let cookie: String
    let semester: SelectedCourseSemester
    let session: CourseSelectionSession
}

struct ChildSelectionState: Identifiable
{
    let id = UUID()
    let course: CourseSearchResult
    let childClasses: [CourseChildClass]
    let cookie: String
    let semester: SelectedCourseSemester
    let session: CourseSelectionSession
}

/// 只在内存中存在的“账号 + 目录版本”标识。它不包含 Cookie 或任何个人字段，
/// 仅用于丢弃过期异步结果，防止切换账号后旧教学班数据回写到新页面。
struct CourseSelectionSession: Equatable
{
    let accountIdentifier: String
    let catalogRequestID: UUID
}

struct CourseActionConfirmation: Identifiable
{
    enum Action
    {
        case drop(SelectedCourse)
    }

    let id = UUID()
    let action: Action

    static func drop(_ course: SelectedCourse) -> CourseActionConfirmation
    {
        CourseActionConfirmation(action: .drop(course))
    }
}

struct CourseActionFeedback: Identifiable
{
    enum Kind
    {
        case success
        case warning
        case error
    }

    let id = UUID()
    let title: String
    let message: String
    let kind: Kind
    /// unknown 回查后仍未确认时，Alert 上提供「重新核验」入口（只读回查，不重发写请求）。
    var followUp: CourseFeedbackFollowUp? = nil
}

/// unknown（服务端已受理但核验失败）后自动只读回查的结果。
enum CourseRecheckOutcome: Equatable
{
    case confirmed
    case notConfirmed
    case readFailed
}

/// 把“回查是否成功 + 目标是否出现在已选列表”翻译成回查结论（纯函数，便于单测）。
enum CourseRecheckDecision
{
    static func selection(readSucceeded: Bool, isSelected: Bool) -> CourseRecheckOutcome
    {
        guard readSucceeded else { return .readFailed }
        return isSelected ? .confirmed : .notConfirmed
    }

    static func drop(readSucceeded: Bool, isStillSelected: Bool) -> CourseRecheckOutcome
    {
        guard readSucceeded else { return .readFailed }
        return isStillSelected ? .notConfirmed : .confirmed
    }
}

/// 「重新核验」按钮对应的只读回查目标。
enum CourseFeedbackFollowUp
{
    case recheckSelection(CourseSearchResult)
    case recheckDrop(SelectedCourse)
}

/// 选课页只挂载一个 Alert；这样确认框和结果提示不会互相覆盖。
enum CourseActionAlert: Identifiable
{
    case confirmation(CourseActionConfirmation)
    case feedback(CourseActionFeedback)

    var id: UUID
    {
        switch self
        {
        case let .confirmation(value): return value.id
        case let .feedback(value): return value.id
        }
    }
}
