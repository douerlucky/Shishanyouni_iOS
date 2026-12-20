import Foundation

/// 成绩查询的数据来源。
///
/// 狮山有你接口适合快速查询；教务系统接口会额外返回 `xh_id`、`xnm`、`xqm`，
/// 这些字段正是“成绩明细”接口需要的上下文。
enum GradeQuerySource: String, QuerySourceOption, Codable
{
    case teachingSystem
    case shishanyouni

    var id: String { rawValue }
    var academicSource: AcademicSource { self == .shishanyouni ? .shishanyouni : .direct }

    var title: String
    {
        switch self
        {
        case .teachingSystem: return SchoolServiceName.teachingSystem
        case .shishanyouni: return SchoolServiceName.shishanyouni
        }
    }
}

// MARK: - 学校直连

struct DirectGradeResponse: Decodable
{
    let items: [Grade]
}

// MARK: - 狮山有你

struct ShishanyouniGradeResponse: Decodable
{
    // V3 会话已校验状态码和错误消息。
    let data: [Grade]?
    let success: Bool?
    let fail: Bool?
}

enum GradeQueryError: LocalizedError
{
    case invalidURL
    case invalidResponse
    case emptyResponse
    case httpStatus(Int)
    case sessionUnavailable
    case invalidDetailContext
    case invalidDetailHTML

    var errorDescription: String?
    {
        switch self
        {
        case .invalidURL:
            return "成绩查询地址无效。"
        case .invalidResponse:
            return "成绩接口返回了无法识别的响应。"
        case .emptyResponse:
            return "成绩接口返回了空数据。"
        case let .httpStatus(code):
            if code == 429 { return "成绩查询过于频繁，请稍后再试。" }
            return code == 901
                ? "教务系统登录状态已失效，请重新查询成绩后再试。"
                : "成绩查询失败，教务系统返回状态码 \(code)。"
        case .sessionUnavailable:
            return "当前没有可用的教务系统会话，请先用“教务系统”数据源查询一次成绩。"
        case .invalidDetailContext:
            return "这门课程缺少成绩明细查询参数。"
        case .invalidDetailHTML:
            return "没有从教务系统响应中解析到成绩明细。"
        }
    }
}
