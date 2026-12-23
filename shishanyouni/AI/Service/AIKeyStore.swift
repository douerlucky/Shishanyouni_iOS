//
//  AIKeyStore.swift
//  shishanyouni
//
//  AI 智学助手（beta）配置存储：API Key 存 Keychain，模型选择存 UserDefaults。
//

import Foundation
import Security

enum AIKeyStore
{
    private static let keychainService = "com.shishanyouni.aiApiKey"
    private static let keychainAccount = "ai_api_key"
    private static let modelKey = "ai_selected_model_id"

    static var apiKey: String
    {
        // 模型可以回退到 DeepSeek，但旧厂商的 Key 不能跟着回退。保留旧配置，等用户主动换 Key。
        if let savedModelID = UserDefaults.standard.string(forKey: modelKey),
           AIAPI.modelConfig(for: savedModelID) == nil
        {
            return ""
        }

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: keychainAccount,
            kSecAttrService as String: keychainService,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)

        guard status == errSecSuccess,
              let data = result as? Data,
              let key = String(data: data, encoding: .utf8),
              !key.isEmpty
        else
        {
            return ""
        }
        return key
    }

    static var hasAPIKey: Bool
    {
        !apiKey.isEmpty
    }

    /// 保存 API Key：先尝试更新已有条目，不存在时才新增；绝不先删旧值。
    /// 返回 OSStatus，调用方必须检查是否 `errSecSuccess` 并提示用户。
    @discardableResult
    static func saveAPIKey(_ key: String) -> OSStatus
    {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8) else { return errSecParam }

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: keychainAccount,
            kSecAttrService as String: keychainService,
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]

        let updateStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecSuccess { return errSecSuccess }
        guard updateStatus == errSecItemNotFound else { return updateStatus }

        var addQuery = query
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(addQuery as CFDictionary, nil)
    }

    /// 把 Keychain 的 OSStatus 转成用户能看懂的失败提示；成功时返回 nil。
    static func saveFailureMessage(for status: OSStatus) -> String?
    {
        guard status != errSecSuccess else { return nil }
        let detail = SecCopyErrorMessageString(status, nil) as String? ?? "OSStatus \(status)"
        return "保存失败：钥匙串写入失败（\(detail)）。请解锁设备后重试。"
    }

    static func deleteAPIKey()
    {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: keychainAccount,
            kSecAttrService as String: keychainService,
        ]
        SecItemDelete(query as CFDictionary)
    }

    static var selectedModelID: String
    {
        get
        {
            let saved = UserDefaults.standard.string(forKey: modelKey)
            if let saved, AIAPI.modelConfig(for: saved) != nil
            {
                return saved
            }
            return AIAPI.availableModels.first?.id ?? ""
        }
        set
        {
            UserDefaults.standard.set(newValue, forKey: modelKey)
        }
    }

    static var selectedModel: AIModelConfig?
    {
        AIAPI.modelConfig(for: selectedModelID) ?? AIAPI.availableModels.first
    }

    /// 用传入的 key / 模型测试连接，不读写全局配置。
    /// 「测试连接」不能覆盖已经保存的 Key 或模型，只有点「保存」才落盘。
    static func testConnection(apiKey: String, modelId: String) async -> String?
    {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return "请先填写 API Key" }
        guard let model = AIAPI.modelConfig(for: modelId) else { return "无效的模型配置" }

        do
        {
            let reply = try await AIAPI.sendMessageSync(
                modelId: model.id,
                apiKey: key,
                messages: [ChatAPIMessage(role: "user", content: "回复 ok 即可")],
                systemPrompt: "只回复 ok"
            )
            return reply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "连接成功" : "连接成功：\(reply)"
        }
        catch
        {
            return "连接失败：\(error.localizedDescription)"
        }
    }
}
