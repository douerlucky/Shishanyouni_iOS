import Foundation
import SwiftUI
import UIKit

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
        if let password = KeychainHelper.shared.get(for: saved)
        {
            plainPassword = password
            performSchoolEncryption()
            performShishanyouniEncryption()
        }
        nickname = UserDefaults.standard.string(forKey: PreferenceKey.savedNickname) ?? ""
        isCASBound = UserDefaults.standard.bool(forKey: PreferenceKey.savedCASBound)
        isShishanyouniBound = ShishanyouniV3CredentialStore().load(username: saved) != nil
    }

    /// “记住密码”只控制密码，不能顺带删除可继续使用的 V3 登录凭据。
    func save(rememberPassword: Bool? = nil)
    {
        guard !school_id.isEmpty else { return }
        let remember = rememberPassword ?? remembersPassword
        UserDefaults.standard.set(remember, forKey: StorageKey.rememberPassword)
        UserDefaults.standard.set(school_id, forKey: PreferenceKey.savedUsername)
        UserDefaults.standard.set(nickname, forKey: PreferenceKey.savedNickname)
        if remember
        {
            if !plainPassword.isEmpty { _ = KeychainHelper.shared.save(password: plainPassword, for: school_id) }
        }
        else
        {
            KeychainHelper.shared.delete(for: school_id)
        }
        persistBindingStatus()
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
            "saved_shishanyouni_token", "encrypted_password_school"
        ]
        {
            UserDefaults.standard.removeObject(forKey: key)
        }
        school_id = ""
        nickname = ""
        plainPassword = ""
        encryptedPasswordSchool = ""
        encryptedPasswordShishanyouni = ""
        isCASBound = false
        isShishanyouniBound = false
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
