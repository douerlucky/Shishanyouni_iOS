import Foundation

/// 使用有序键值对，保留同名字段和请求参数顺序。
enum HTTPForm
{
    private static let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))

    static func encode(_ value: String) -> String
    {
        value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    static func data(_ fields: [(String, String)]) -> Data
    {
        let body = fields.map { "\(encode($0.0))=\(encode($0.1))" }.joined(separator: "&")
        return Data(body.utf8)
    }
}
