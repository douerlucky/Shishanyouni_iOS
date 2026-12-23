import Foundation
import SwiftUI
import UIKit

/// 账号当前可用的凭据状态（AC-6）。
///
/// - `unbound`: 没有绑定学校账号
/// - `ready`: 有可用凭据（学校密码仍在内存中，或 V3 凭据仍有效）
/// - `passwordReentryRequired`: 曾经绑定过，但本次启动没有学校密码
///   （典型场景：关闭「记住密码」后重启）
enum AccountCredentialHealth: Equatable
{
    case unbound
    case ready
    case passwordReentryRequired
}

/// 账号状态与本地密码。V3 门户、子系统凭据由独立的 Keychain Store 管理。
final class Account: ObservableObject
{
    private enum StorageKey
    {
        static let rememberPassword = "remember_account_password"
        static func studyDuration(for username: String) -> String { "study_duration_\(username)" }
    }

    @Published var school_id = ""
    {
        didSet {
            guard school_id != oldValue else { return }
            let saved = UserDefaults.standard.integer(forKey: StorageKey.studyDuration(for: school_id))
            studyDuration = StudyPeriod.durations.contains(saved) ? saved : StudyPeriod.defaultDuration
        }
    }

    /// 学制按学号保留，退出账号时只恢复默认显示。
    @Published var studyDuration = StudyPeriod.defaultDuration
    {
        didSet {
            guard StudyPeriod.durations.contains(studyDuration) else {
                studyDuration = oldValue
                return
            }
            guard !school_id.isEmpty, studyDuration != oldValue else { return }
            let key = StorageKey.studyDuration(for: school_id)
            if UserDefaults.standard.integer(forKey: key) != studyDuration {
                UserDefaults.standard.set(studyDuration, forKey: key)
            }
        }
    }

    var studyPeriod: StudyPeriod { StudyPeriod(username: school_id, duration: studyDuration) }

    @Published var nickname = ""
    @Published private(set) var avatarImage: UIImage?
    @Published var plainPassword = ""
    @Published var encryptedPasswordSchool = ""
    @Published var encryptedPasswordShishanyouni = ""
    @Published var isCASBound = false
    @Published var isShishanyouniBound = false
    /// 最近一次把密码写入 Keychain 失败时的提示；成功写入后清空。
    @Published private(set) var credentialSaveError: String?
    /// 最近一次从 Keychain 读取密码失败（不是「没有保存」）的提示。
    @Published private(set) var credentialLoadError: String?
    @Published var showClock = true { didSet { UserDefaults.standard.set(showClock, forKey: PreferenceKey.prefShowClock) } }
    @Published var showEnrollmentDays = true { didSet { UserDefaults.standard.set(showEnrollmentDays, forKey: PreferenceKey.prefShowEnrollmentDays) } }
    @Published var showNextEvent = true { didSet { UserDefaults.standard.set(showNextEvent, forKey: PreferenceKey.prefShowNextEvent) } }
    @Published var defaultTab = 1 { didSet { UserDefaults.standard.set(defaultTab, forKey: PreferenceKey.prefDefaultTab) } }
    @Published var selectedTab = 1

    private var backendObserver: NSObjectProtocol?

    var remembersPassword: Bool
    {
        UserDefaults.standard.object(forKey: StorageKey.rememberPassword) as? Bool ?? true
    }

    // MARK: - 凭据健康（AC-6）

    /// 学校直连所需的加密密码是否仍可用（来自本次启动输入或 Keychain）。
    var hasSchoolPassword: Bool
    {
        !plainPassword.isEmpty && !encryptedPasswordSchool.isEmpty
    }

    /// V3 后端凭据独立存放在 Keychain，不依赖「记住密码」。
    var hasV3Credential: Bool
    {
        isShishanyouniBound
    }

    /// 已绑定过账号，但本次启动没有学校密码 → 各直连功能统一引导用户重新输入密码。
    var requiresPasswordReentry: Bool
    {
        !school_id.isEmpty && !hasSchoolPassword && (isCASBound || isShishanyouniBound)
    }

    var credentialHealth: AccountCredentialHealth
    {
        Self.credentialHealth(
            schoolID: school_id,
            hasSchoolPassword: hasSchoolPassword,
            hasV3Credential: hasV3Credential,
            isCASBound: isCASBound,
            isShishanyouniBound: isShishanyouniBound
        )
    }

    /// 纯函数版本，便于单测；实例属性 `credentialHealth` 用当前登录态调用它。
    nonisolated static func credentialHealth(
        schoolID: String,
        hasSchoolPassword: Bool,
        hasV3Credential: Bool,
        isCASBound: Bool,
        isShishanyouniBound: Bool
    ) -> AccountCredentialHealth
    {
        guard !schoolID.isEmpty else { return .unbound }
        if !hasSchoolPassword && (isCASBound || isShishanyouniBound) { return .passwordReentryRequired }
        if isCASBound || isShishanyouniBound || hasSchoolPassword || hasV3Credential { return .ready }
        return .unbound
    }

    /// 各直连页面在密码缺失时使用同一句提示，避免对已绑定用户说「请先绑定」。
    static let passwordReentryGuidance = "本次启动没有可用的学校密码。请前往「我的 → 账号设置 → 绑定与管理账号」重新输入密码后再试。"

    init()
    {
        nickname = UserDefaults.standard.string(forKey: PreferenceKey.savedNickname) ?? ""
        avatarImage = ProfileAvatarStore.load()
        load()
        showClock = UserDefaults.standard.object(forKey: PreferenceKey.prefShowClock) as? Bool ?? true
        showEnrollmentDays = UserDefaults.standard.object(forKey: PreferenceKey.prefShowEnrollmentDays) as? Bool ?? true
        showNextEvent = UserDefaults.standard.object(forKey: PreferenceKey.prefShowNextEvent) as? Bool ?? true
        defaultTab = UserDefaults.standard.object(forKey: PreferenceKey.prefDefaultTab) as? Int ?? 1
        selectedTab = defaultTab
        backendObserver = NotificationCenter.default.addObserver(
            forName: .shishanyouniV3CredentialsChanged, object: nil, queue: .main
        )
        { [weak self] notification in
            guard let self, notification.object as? String == self.school_id else { return }
            self.isShishanyouniBound = ShishanyouniV3CredentialStore().load(username: self.school_id) != nil
            if UserDefaults.standard.string(forKey: PreferenceKey.savedUsername) == self.school_id
            {
                UserDefaults.standard.set(self.isShishanyouniBound, forKey: PreferenceKey.savedBackendBound)
            }
        }
    }

    deinit
    {
        if let backendObserver { NotificationCenter.default.removeObserver(backendObserver) }
    }

    var daysSinceEnrollment: Int?
    {
        guard school_id.count >= 4, let year = Int(school_id.prefix(4)) else { return nil }
        var components = DateComponents()
        components.year = year
        components.month = 9
        components.day = 1
        guard let date = Calendar.current.date(from: components) else { return nil }
        return (Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: date), to: Calendar.current.startOfDay(for: Date())).day ?? 0) + 1
    }

    /// 冷启动只读取本地状态，不 bind，不用 expireAt 自行判定服务端凭据失效。
    func load()
    {
        #if DEBUG
        if let (devUser, devPassword) = loadDevConfig(), !devUser.isEmpty
        {
            school_id = devUser
            plainPassword = devPassword
            performSchoolEncryption()
            performShishanyouniEncryption()
            isCASBound = true
            isShishanyouniBound = ShishanyouniV3CredentialStore().load(username: school_id) != nil
            return
        }
        #endif
        guard let saved = UserDefaults.standard.string(forKey: PreferenceKey.savedUsername), !saved.isEmpty else { return }
        school_id = saved
        credentialLoadError = nil
        do
        {
            let password = try KeychainHelper.shared.read(for: saved)
            plainPassword = password
            performSchoolEncryption()
            performShishanyouniEncryption()
        }
        catch KeychainError.notFound
        {
            // 正常情况：没有保存密码（例如关闭「记住密码」后重启）。
            // 此时 isCASBound 仍为 true，由 credentialHealth 引导用户重新输入密码。
        }
        catch
        {
            // 设备锁定等读取失败不能当作「没有保存密码」；留给账号页显示可见状态。
            credentialLoadError = error.localizedDescription
        }
        nickname = UserDefaults.standard.string(forKey: PreferenceKey.savedNickname) ?? ""
        isCASBound = UserDefaults.standard.bool(forKey: PreferenceKey.savedCASBound)
        isShishanyouniBound = ShishanyouniV3CredentialStore().load(username: saved) != nil
    }

    /// “记住密码”只控制密码，不能顺带删除可继续使用的 V3 登录凭据。
    /// 返回值表示密码是否成功写入 Keychain；失败时 `credentialSaveError` 会给出用户可读提示。
    @discardableResult
    func save(rememberPassword: Bool? = nil) -> Bool
    {
        guard !school_id.isEmpty else { return true }
        let remember = rememberPassword ?? remembersPassword
        UserDefaults.standard.set(remember, forKey: StorageKey.rememberPassword)
        UserDefaults.standard.set(school_id, forKey: PreferenceKey.savedUsername)
        UserDefaults.standard.set(nickname, forKey: PreferenceKey.savedNickname)
        var didSavePassword = true
        if remember
        {
            if !plainPassword.isEmpty { didSavePassword = persistPasswordToKeychain() }
        }
        else
        {
            KeychainHelper.shared.delete(for: school_id)
            credentialSaveError = nil
        }
        persistBindingStatus()
        return didSavePassword
    }

    /// 已登录状态下切换「记住密码」立即生效：关闭时马上删除 Keychain 中的密码。
    @discardableResult
    func setRemembersPassword(_ remember: Bool) -> Bool
    {
        UserDefaults.standard.set(remember, forKey: StorageKey.rememberPassword)
        guard !school_id.isEmpty else { return true }
        if remember
        {
            // 关闭后重启再打开开关时内存里没有密码，需重新输入密码并绑定后才能写回。
            guard !plainPassword.isEmpty else { return true }
            return persistPasswordToKeychain()
        }
        KeychainHelper.shared.delete(for: school_id)
        credentialSaveError = nil
        return true
    }

    private func persistPasswordToKeychain() -> Bool
    {
        do
        {
            try KeychainHelper.shared.savePassword(plainPassword, for: school_id)
            credentialSaveError = nil
            return true
        }
        catch
        {
            credentialSaveError = "密码未能保存到系统钥匙串：\(error.localizedDescription) 请重试。"
            return false
        }
    }

    @MainActor
    func clear() async
    {
        let previousID = school_id
        _ = await ShishanyouniV3Session.shared.signOut(username: previousID)
        if !previousID.isEmpty { KeychainHelper.shared.delete(for: previousID) }
        for key in [
            PreferenceKey.savedUsername, PreferenceKey.savedNickname, PreferenceKey.savedCASBound,
            PreferenceKey.savedBackendBound, StorageKey.rememberPassword,
            "saved_shishanyouni_token", "encrypted_password_school",
            // LF-2：电费房间绑定跟账号走，退出/换号时不能留给下一位用户。
            PreferenceKey.electricityRoomID, PreferenceKey.electricityRoomName
        ]
        {
            UserDefaults.standard.removeObject(forKey: key)
        }
        // LF-2：life-fix 的电费绑定已按学号 scoped，退出登录时一并清掉所有学号绑定。
        ElectricityRoomBindingStore.clearAll()
        // 退出登录后不保留任何学校服务会话缓存（按用户名隔离，仍统一清理）。
        CASCookieCache.clearAll()
        school_id = ""
        nickname = ""
        clearProfileAvatar()
        plainPassword = ""
        encryptedPasswordSchool = ""
        encryptedPasswordShishanyouni = ""
        credentialSaveError = nil
        isCASBound = false
        isShishanyouniBound = false
    }

    /// 退出 / 切换账号时清空头像并删除本机文件（AC-7），避免下一位账号沿用上一位的头像。
    func clearProfileAvatar()
    {
        avatarImage = nil
        ProfileAvatarStore.delete()
    }

    func updateBindingStatus(casBound: Bool, shishanyouniBound: Bool)
    {
        isCASBound = casBound
        isShishanyouniBound = shishanyouniBound
    }

    func performSchoolEncryption()
    {
        encryptedPasswordSchool = encryptSchoolPassword(password: plainPassword) ?? ""
    }

    func performShishanyouniEncryption()
    {
        encryptedPasswordShishanyouni = encryptShishanyouniPassword(password: plainPassword) ?? ""
    }

    func loadUserNickname() { nickname = UserDefaults.standard.string(forKey: PreferenceKey.savedNickname) ?? "" }
    func saveUserNickname() { UserDefaults.standard.set(nickname, forKey: PreferenceKey.savedNickname) }

    func saveAvatar(_ image: UIImage) throws
    {
        avatarImage = try ProfileAvatarStore.save(image)
    }

    func debugprint()
    {
        #if DEBUG
        print("账号状态：已填写学号=\(!school_id.isEmpty)，已填写密码=\(!plainPassword.isEmpty)，已绑定学校=\(isCASBound)，已绑定后端=\(isShishanyouniBound)")
        #endif
    }

    private func persistBindingStatus()
    {
        UserDefaults.standard.set(isCASBound, forKey: PreferenceKey.savedCASBound)
        UserDefaults.standard.set(isShishanyouniBound, forKey: PreferenceKey.savedBackendBound)
    }

    #if DEBUG
    private func loadDevConfig() -> (String, String)?
    {
        var directory = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while !FileManager.default.fileExists(atPath: directory.appendingPathComponent("shishanyouni.xcodeproj").path)
        {
            let parent = directory.deletingLastPathComponent()
            guard parent != directory else { return nil }
            directory = parent
        }
        let configURL = directory.appendingPathComponent("DevConfig.json")
        guard let data = try? Data(contentsOf: configURL),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: String],
              let username = json["username"], let password = json["password"],
              !username.isEmpty, !password.isEmpty else { return nil }
        return (username, password)
    }
    #endif
}