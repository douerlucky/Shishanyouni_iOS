import Foundation

// MARK: - 对话消息

struct AIChatMessage: Identifiable, Equatable
{
    /// 创建时固定，流式更新 content 时保持同一身份，避免每个 chunk 都重建整行视图。
    let id: UUID
    let role: String // "user" / "agent"
    var content: String

    init(id: UUID = UUID(), role: String, content: String)
    {
        self.id = id
        self.role = role
        self.content = content
    }
}
