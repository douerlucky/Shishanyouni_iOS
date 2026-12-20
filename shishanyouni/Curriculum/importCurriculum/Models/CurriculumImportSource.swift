import Foundation

enum CurriculumImportSource: String, QuerySourceOption, Codable
{
    case shishanyouni
    case direct

    init(from decoder: Decoder) throws
    {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        // 旧版本把学校直连来源保存为 academic，迁移为 direct。
        if raw == "academic"
        {
            self = .direct
            return
        }
        guard let source = Self(rawValue: raw) else
        {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Unknown curriculum import source: \(raw)"
            )
        }
        self = source
    }

    func encode(to encoder: Encoder) throws
    {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    var id: Self { self }
    var title: String { self == .shishanyouni ? SchoolServiceName.shishanyouni : SchoolServiceName.academicPlatform }
}
