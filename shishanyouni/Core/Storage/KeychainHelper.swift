//
//  KeychainHelper.swift
//  shishanyouni
//
//  Created by douer_lucky on 2026/2/9.
//

import Foundation
import Security

/// Keychain 读写失败的可区分原因。
/// `get(for:) -> String?` 为兼容旧调用把全部失败折叠成 nil，新代码请用 `read(for:)`。
enum KeychainError: Error, Equatable
{
    /// 该账号没有保存过密码。
    case notFound
    /// 设备已锁定（或 Keychain 暂不可交互），这次不是「没有保存」。
    case interactionNotAllowed
    /// Keychain 中的数据不是合法的 UTF-8 文本。
    case unexpectedData
    /// 密码无法编码成 UTF-8。
    case encodingFailed
    /// 其他 Keychain 错误（OSStatus 原值）。
    case osStatus(OSStatus)

    init(status: OSStatus)
    {
        switch status
        {
        case errSecItemNotFound: self = .notFound
        case errSecInteractionNotAllowed: self = .interactionNotAllowed
        default: self = .osStatus(status)
        }
    }
}

extension KeychainError: LocalizedError
{
    var errorDescription: String?
    {
        switch self
        {
        case .notFound: return "未找到已保存的密码"
        case .interactionNotAllowed: return "设备已锁定，暂时无法读取密码"
        case .unexpectedData: return "Keychain 中保存的密码格式无效"
        case .encodingFailed: return "密码无法保存"
        case .osStatus(let status): return "Keychain 操作失败（\(status)）"
        }
    }
}

/// Keychain item 的可访问等级。
enum KeychainAccessibility: Equatable
{
    /// 仅设备解锁时可读（旧行为）。
    case whenUnlockedThisDeviceOnly
    /// 首次解锁后可读，锁屏时后台任务仍能读取；仅本机、不参与备份。
    case afterFirstUnlockThisDeviceOnly

    var rawValue: CFString
    {
        switch self
        {
        case .whenUnlockedThisDeviceOnly: return kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        case .afterFirstUnlockThisDeviceOnly: return kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        }
    }
}

class KeychainHelper
{
    static let shared = KeychainHelper()

    /// 原先散落在 3 处的 service 字面量，现在集中在这里。
    static let defaultService = "com.shishanyouni.userPassword"

    let service: String

    /// `service` 可注入，便于测试使用独立命名空间，不碰真实密码。
    init(service: String = KeychainHelper.defaultService)
    {
        self.service = service
    }

    // MARK: - 兼容旧接口

    /// 兼容旧调用：成功返回 true；失败返回 false。新代码建议用 `savePassword` 获取具体错误。
    func save(password: String, for account: String) -> Bool
    {
        (try? savePassword(password, for: account)) != nil
    }

    /// 兼容旧调用：区分不了「没有」和「读失败」。需要区分时请用 `read(for:)`。
    func get(for account: String) -> String?
    {
        try? read(for: account)
    }

    /// 删除指定账号的密码。
    func delete(for account: String)
    {
        SecItemDelete(baseQuery(for: account) as CFDictionary)
    }

    // MARK: - 新接口（可区分错误）

    /// 原子写入密码：先 `SecItemUpdate`，仅在 item 不存在时 `SecItemAdd`，不会先删旧密码。
    /// 默认使用 `AfterFirstUnlockThisDeviceOnly`，让后台电费刷新在锁屏时也能读取。
    func savePassword(
        _ password: String,
        for account: String,
        accessible: KeychainAccessibility = .afterFirstUnlockThisDeviceOnly
    ) throws
    {
        guard let data = password.data(using: .utf8) else
        {
            throw KeychainError.encodingFailed
        }

        let query = baseQuery(for: account)
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: accessible.rawValue,
        ]

        let updateStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecSuccess { return }
        guard updateStatus == errSecItemNotFound else
        {
            throw KeychainError(status: updateStatus)
        }

        var addQuery = query
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = accessible.rawValue
        let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
        if addStatus == errSecDuplicateItem
        {
            // 查询与写入之间被其他调用抢先写入：再 update 一次即可收敛，旧值不会被删。
            let retryStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
            guard retryStatus == errSecSuccess else { throw KeychainError(status: retryStatus) }
            return
        }
        guard addStatus == errSecSuccess else
        {
            throw KeychainError(status: addStatus)
        }
    }

    /// 读取密码，并区分「没保存」(`.notFound`)、锁屏不可读 (`.interactionNotAllowed`) 与其他失败。
    func read(for account: String) throws -> String
    {
        var query = baseQuery(for: account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess else
        {
            throw KeychainError(status: status)
        }
        guard let data = result as? Data, let password = String(data: data, encoding: .utf8) else
        {
            throw KeychainError.unexpectedData
        }

        // 旧版 item 用 WhenUnlocked 保存，锁屏时后台读不到。读取成功（必然已解锁）时顺带升级，
        // 下一次后台刷新即可读取；这一步失败不影响本次读取。
        upgradeToBackgroundAccessibleIfNeeded(for: account)
        return password
    }

    // MARK: - 私有

    private func baseQuery(for account: String) -> [String: Any]
    {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    private func upgradeToBackgroundAccessibleIfNeeded(for account: String)
    {
        let attributes: [String: Any] = [
            kSecAttrAccessible as String: KeychainAccessibility.afterFirstUnlockThisDeviceOnly.rawValue,
        ]
        SecItemUpdate(baseQuery(for: account) as CFDictionary, attributes as CFDictionary)
    }
}
