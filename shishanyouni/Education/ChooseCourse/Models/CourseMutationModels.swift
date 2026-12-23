import Foundation

enum CourseMutationStatus
{
    case success
    case rejected
    case unknown
}

struct CourseMutationResult
{
    let status: CourseMutationStatus
    let message: String
    let verified: Bool?

    var succeeded: Bool { status == .success && verified == true }
}

/// 选课前的只读准备结果。单层课程直接进入确认；多层课程必须先让用户选择子教学班。
enum CourseSelectionPreparation
{
    case direct(CourseChildClass)
    case needsChildSelection([CourseChildClass])
}
/// 退选规则检查的结果。未知值一律拦截写请求。
enum DropCheckDecision: Equatable
{
    case allowed
    case denied
    case unknown

    var logName: String
    {
        switch self
        {
        case .allowed: return "允许（服务端标量/标记=真）"
        case .denied: return "拒绝（服务端标量/标记=假）"
        case .unknown: return "无法识别"
        }
    }
}
