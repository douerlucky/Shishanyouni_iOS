import Foundation

enum LibrarySeatStatsError: LocalizedError
{
    case invalidPage

    var errorDescription: String? { "未能解析图书馆实时座位数据，请稍后重试。" }
}

class LibraryAPI
{
    static let shared = LibraryAPI()

    func fetchStats() async throws -> LibrarySeatStats
    {
        var request = URLRequest(url: URL(string: SchoolDirectAPI.librarySeatURL)!)
        request.httpMethod = "GET"
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_6 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")

        let (data, _) = try await NetworkService.perform(request: request)
        guard let html = String(data: data, encoding: .utf8), !html.isEmpty
        else { throw LibrarySeatStatsError.invalidPage }

        return try Self.parseStats(from: html)
    }

    /// 2026-12-23 的页面里，每个 `.imgdiv` 块都是「数字 `<p>` 在前、标签 `<p>` 在后」：
    /// `<p>1206</p>` … `<p>当前可用</p>`。旧实现在标签之后找数字，会读到后续卡片的
    /// CSS 数字（如 `#1278d5`、`margin-left: 20px`），三项全错。
    /// 这里按 `.imgdiv` 块配对数字与标签；三项任一缺失或不是纯数字就抛错，交给页面错误态。
    static func parseStats(from html: String) throws -> LibrarySeatStats
    {
        let labels = ["当前可用", "已使用", "未签到"]
        var parsed: [String: Int] = [:]

        for block in imgdivBlocks(in: html)
        {
            let texts = paragraphTexts(in: block)
            for label in labels where parsed[label] == nil
            {
                guard let labelIndex = texts.firstIndex(where: { normalizedText($0) == label })
                else { continue }
                // 数字必须在同一块的标签之前，且是纯数字。
                let number = texts[..<labelIndex].reversed().compactMap { text -> Int? in
                    let value = normalizedText(text).replacingOccurrences(of: ",", with: "")
                    guard !value.isEmpty, value.allSatisfy({ $0.isNumber }), let int = Int(value)
                    else { return nil }
                    return int
                }.first
                if let number { parsed[label] = number }
            }
        }

        guard let available = parsed["当前可用"],
              let inUse = parsed["已使用"],
              let notSignedIn = parsed["未签到"]
        else { throw LibrarySeatStatsError.invalidPage }

        return LibrarySeatStats(available: available, inUse: inUse, notSignedIn: notSignedIn)
    }

    // MARK: - HTML helpers

    private static func imgdivBlocks(in html: String) -> [String]
    {
        guard let regex = try? NSRegularExpression(
            pattern: #"<div\b[^>]*class\s*=\s*["'][^"']*\bimgdiv\b[^"']*["'][^>]*>"#,
            options: [.caseInsensitive]
        ) else { return [] }

        let ns = html as NSString
        let matches = regex.matches(in: html, options: [], range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return [] }

        return matches.enumerated().map { index, match in
            let start = match.range.location
            let end = index + 1 < matches.count ? matches[index + 1].range.location : ns.length
            return ns.substring(with: NSRange(location: start, length: end - start))
        }
    }

    private static func paragraphTexts(in block: String) -> [String]
    {
        guard let regex = try? NSRegularExpression(
            pattern: #"<p\b[^>]*>([\s\S]*?)</p>"#,
            options: [.caseInsensitive]
        ) else { return [] }

        let ns = block as NSString
        return regex.matches(in: block, options: [], range: NSRange(location: 0, length: ns.length)).map
        {
            ns.substring(with: $0.range(at: 1))
        }
    }

    private static func normalizedText(_ raw: String) -> String
    {
        let withoutTags = raw.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
        return withoutTags
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "\u{00A0}", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
