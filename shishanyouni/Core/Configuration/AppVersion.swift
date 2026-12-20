import Foundation

enum AppVersion
{
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    private static let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String

    /// 版本提示同一构建只展示一次。关于页只需要营销版本号。
    static let updateID = "\(version ?? "0")-\(build ?? "0")"
}
