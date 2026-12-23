import Foundation

// MARK: - 智学助手数据发送同意

/// 智学助手会把成绩、课表等学业数据发送给第三方大模型服务 DeepSeek。
/// 首次发送前必须由用户明确同意；同意按账号记录，切换账号或文案版本变化后需要重新确认。
enum AIUsageConsent
{
    /// 数据范围 / 文案变化时递增，旧版本同意自动失效。
    static let version = 1
    private static let keyPrefix = "ai_usage_consent.v\(version)."

    static func hasConsented(account: String, defaults: UserDefaults = .standard) -> Bool
    {
        defaults.bool(forKey: key(account: account))
    }

    static func recordConsent(account: String, defaults: UserDefaults = .standard)
    {
        defaults.set(true, forKey: key(account: account))
    }

    static func revoke(account: String, defaults: UserDefaults = .standard)
    {
        defaults.removeObject(forKey: key(account: account))
    }

    static func revokeAll(defaults: UserDefaults = .standard)
    {
        defaults.dictionaryRepresentation().keys
            .filter { $0.hasPrefix(keyPrefix) }
            .forEach { defaults.removeObject(forKey: $0) }
    }

    static func key(account: String) -> String
    {
        let trimmed = account.trimmingCharacters(in: .whitespacesAndNewlines)
        return keyPrefix + (trimmed.isEmpty ? "anonymous" : trimmed)
    }
}

/// 「首次发送前确认」与「数据范围与隐私」共用同一份文案，避免两处说法不一致。
enum AIDataConsentText
{
    struct Item: Identifiable, Equatable
    {
        let id: String
        let detail: String
    }

    static let recipient = "DeepSeek（api.deepseek.com）"

    static let items: [Item] = [
        Item(id: "绩点分析", detail: "各学期绩点、总学分，以及课程名称、课程性质、学分和成绩。"),
        Item(id: "课程分析", detail: "当前课表的课程名、教师、教室、上课时间与周次，以及各学期绩点。"),
        Item(id: "自由对话", detail: "绩点、学分、最近学期部分课程成绩，以及最近 20 条对话内容。"),
    ]

    static let notSent = "不会发送学号、姓名、密码或证件号等身份信息。API Key 仅保存在本机钥匙串，只用于向 DeepSeek 发起请求。"
    static let hint = "你可以随时在「数据范围与隐私」中撤回同意；撤回后再次发送会重新询问。"
}
