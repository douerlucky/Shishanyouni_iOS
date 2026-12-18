import Foundation

/// 第三方服务、网站及跳转入口。动态参数由调用方编码。
enum ExternalURLs
{
    static let deepSeekChat = "https://api.deepseek.com/chat/completions"
    static let website = "https://shishanyouni-ios.douerlucky.cn/"
    static let privacy = website + "privacy.html"
    static let zhitu = "https://zhitu.douerlucky.cn/"

    static let appleStandardEULA = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
    static let avatarCredits = URL(string: "https://github.com/Apprentice-Geo/AI-Fanworks/tree/main/ApprenTice/AI-Girls-and-Chibis")!

    static let alipayBrowserPrefix = "alipays://platformapi/startapp?appId=20000067&url="
    static let weChat = "weixin://"
}
