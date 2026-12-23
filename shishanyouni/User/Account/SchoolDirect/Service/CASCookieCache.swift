//
//  CASCookieCache.swift
//  shishanyouni
//
//  Created by Codex on 2026/5/16.
//

import Foundation

/// 学校 CAS 会话缓存：按 namespace（服务） + username 隔离，默认 30 分钟 TTL。
/// 过期条目在读取时自动删除；登录成功后再写入，失效后重新登录。
enum CASCookieCache
{
    struct Entry: Codable
    {
        let cookies: [String: String]
        /// 电费会话额外需要的 Bearer token；其它服务为 nil。
        let token: String?
        let savedAt: Date
        let ttl: TimeInterval

        init(cookies: [String: String], token: String? = nil, savedAt: Date = Date(), ttl: TimeInterval = CASCookieCache.defaultTTL)
        {
            self.cookies = cookies
            self.token = token
            self.savedAt = savedAt
            self.ttl = ttl
        }

        var isValid: Bool
        {
            Date().timeIntervalSince(savedAt) < ttl
        }
    }

    static let defaultTTL: TimeInterval = 30 * 60
    private static let prefix = PreferenceKey.casCookieCachePrefix

    static func loadEntry(namespace: String, username: String) -> Entry?
    {
        let cacheKey = key(namespace: namespace, username: username)
        guard let data = UserDefaults.standard.data(forKey: cacheKey),
              let entry = try? JSONDecoder().decode(Entry.self, from: data),
              entry.isValid
        else
        {
            // TTL 过期或内容损坏即删除，下一次调用会重新登录。
            UserDefaults.standard.removeObject(forKey: cacheKey)
            return nil
        }

        return entry
    }

    static func load(namespace: String, username: String) -> [String: String]?
    {
        loadEntry(namespace: namespace, username: username)?.cookies
    }

    static func save(_ cookies: [String: String], namespace: String, username: String, ttl: TimeInterval = defaultTTL)
    {
        saveEntry(Entry(cookies: cookies, token: nil, savedAt: Date(), ttl: ttl), namespace: namespace, username: username)
    }

    static func save(cookies: [String: String], token: String?, namespace: String, username: String, ttl: TimeInterval = defaultTTL)
    {
        saveEntry(Entry(cookies: cookies, token: token, savedAt: Date(), ttl: ttl), namespace: namespace, username: username)
    }

    static func saveEntry(_ entry: Entry, namespace: String, username: String)
    {
        guard !entry.cookies.isEmpty || entry.token != nil else { return }
        guard let data = try? JSONEncoder().encode(entry) else { return }
        UserDefaults.standard.set(data, forKey: key(namespace: namespace, username: username))
    }

    static func clear(namespace: String, username: String)
    {
        UserDefaults.standard.removeObject(forKey: key(namespace: namespace, username: username))
    }

    /// 退出登录 / 测试清理：删除本模块写入的全部会话缓存。
    static func clearAll()
    {
        let defaults = UserDefaults.standard
        for cacheKey in defaults.dictionaryRepresentation().keys where cacheKey.hasPrefix("\(prefix).")
        {
            defaults.removeObject(forKey: cacheKey)
        }
    }

    private static func key(namespace: String, username: String) -> String
    {
        "\(prefix).\(namespace).\(username)"
    }
}
