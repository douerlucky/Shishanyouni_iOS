import Foundation

enum ExamQuerySource: String, QuerySourceOption, Codable {
    case cas
    case shishanyouni

    var id: String { rawValue }
    var academicSource: AcademicSource { self == .shishanyouni ? .shishanyouni : .direct }

    var title: String {
        switch self {
        case .cas: return SchoolServiceName.academicPlatform
        case .shishanyouni: return SchoolServiceName.shishanyouni
        }
    }
}

// MARK: - 学校直连

/// 直连的 items 可以直接解码为 Exam，保留座位号等教务字段。
struct DirectExamResponse: Decodable
{
    let items: [Exam]
}

// MARK: - 狮山有你

/// 狮山有你的 data 由 Exam(from:) 转换为本地考试记录。
struct ShishanyouniExamResponse: Decodable
{
    private let header: ShishanyouniV3Header
    var msg: String { header.msg }
    let fail: Bool?
    let data: [ShishanyouniExamItem]?
    let success: Bool?

    private enum CodingKeys: String, CodingKey { case fail, data, success }

    init(from decoder: Decoder) throws
    {
        header = try ShishanyouniV3Header(from: decoder)
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        fail = try fields.decodeIfPresent(Bool.self, forKey: .fail)
        success = try fields.decodeIfPresent(Bool.self, forKey: .success)
        data = try fields.decodeIfPresent([ShishanyouniExamItem].self, forKey: .data)
    }

    var isSuccess: Bool
    {
        fail != true && success != false && (success == true || header.code == 2 || header.code == 200)
    }
}

struct ShishanyouniExamItem: Decodable
{
    let kch: String?
    let jxb_id: String?
    let xf: String?
    let kcmc: String
    let ksmc: String
    let kssj: String
    let cdmc: String?
    let bj: String?
}

enum ExamQueryError: LocalizedError {
    case invalidURL
    case invalidResponse
    case apiError(String)
    case httpStatus(Int)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "考试查询地址无效。"
        case .invalidResponse:
            return "考试查询返回了无法识别的响应。"
        case let .httpStatus(code):
            return code == 429 ? "考试查询过于频繁，请稍后再试。" : "考试查询失败，学校返回状态码 \(code)。"
        case let .apiError(message):
            return message
        }
    }
}
