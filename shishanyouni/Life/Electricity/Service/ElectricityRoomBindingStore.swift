import Foundation

/// 电费房间绑定按学号作用域持久化。
///
/// 旧版把 `hzau_room_id` / `hzau_room_name` 当全局 key 存：退出登录、换账号后，新账号仍会读到
/// 上一个账号的房间并用新账号 token 去查询。这里改为 `hzau_room_id.<学号>` / `hzau_room_name.<学号>`，
/// 并只在升级后首次遇到当前登录账号时把旧全局 key 迁移进来（随后删除）。
enum ElectricityRoomBindingStore
{
    struct Binding: Equatable
    {
        let roomID: String
        let roomName: String

        static let empty = Binding(roomID: "", roomName: "")
        var isBound: Bool { !roomID.isEmpty }
    }

    static func roomIDKey(for account: String) -> String
    {
        "\(PreferenceKey.electricityRoomID).\(account)"
    }

    static func roomNameKey(for account: String) -> String
    {
        "\(PreferenceKey.electricityRoomName).\(account)"
    }

    /// 读取指定学号的绑定；首次读取时顺带迁移旧版全局 key。
    static func binding(for account: String, defaults: UserDefaults = .standard) -> Binding
    {
        guard !account.isEmpty else { return .empty }

        var roomID = defaults.string(forKey: roomIDKey(for: account)) ?? ""
        var roomName = defaults.string(forKey: roomNameKey(for: account)) ?? ""

        let isCurrentAccount = defaults.string(forKey: PreferenceKey.savedUsername) == account
        if roomID.isEmpty, isCurrentAccount,
           let legacyID = defaults.string(forKey: PreferenceKey.electricityRoomID), !legacyID.isEmpty
        {
            roomID = legacyID
            roomName = defaults.string(forKey: PreferenceKey.electricityRoomName) ?? ""
            defaults.set(roomID, forKey: roomIDKey(for: account))
            defaults.set(roomName, forKey: roomNameKey(for: account))
        }

        // 旧全局 key 已经迁移（或不属于当前账号）后不再保留，避免退出登录后残留。
        if isCurrentAccount
        {
            defaults.removeObject(forKey: PreferenceKey.electricityRoomID)
            defaults.removeObject(forKey: PreferenceKey.electricityRoomName)
        }

        return Binding(roomID: roomID, roomName: roomName)
    }

    static func save(_ binding: Binding, for account: String, defaults: UserDefaults = .standard)
    {
        guard !account.isEmpty else { return }
        defaults.set(binding.roomID, forKey: roomIDKey(for: account))
        defaults.set(binding.roomName, forKey: roomNameKey(for: account))
    }

    /// 清理某个学号的绑定。
    static func clear(for account: String, defaults: UserDefaults = .standard)
    {
        guard !account.isEmpty else { return }
        defaults.removeObject(forKey: roomIDKey(for: account))
        defaults.removeObject(forKey: roomNameKey(for: account))
    }

    /// 退出登录时调用：清掉所有学号的 scoped 绑定与旧版全局 key。
    static func clearAll(defaults: UserDefaults = .standard)
    {
        for key in defaults.dictionaryRepresentation().keys
        {
            if key.hasPrefix(PreferenceKey.electricityRoomID + ".") || key.hasPrefix(PreferenceKey.electricityRoomName + ".")
            {
                defaults.removeObject(forKey: key)
            }
        }
        defaults.removeObject(forKey: PreferenceKey.electricityRoomID)
        defaults.removeObject(forKey: PreferenceKey.electricityRoomName)
    }
}
