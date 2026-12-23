import Foundation
import Testing
@testable import shishanyouni

/// AC-12：按版本维护的新功能内容表。
struct AppAccountWhatsNewTests
{
    @Test("当前 1.8.1 有独立的新功能内容，不再沿用 1.8 的文案")
    func currentReleaseIsPatched() throws
    {
        let release = try #require(WhatsNewCatalog.release(for: "1.8.1"))
        #expect(release.id == "1.8.1")
        #expect(!release.subtitle.contains("全新「学业」上线"))
        #expect(release.items.count > 0)
        #expect(release.items.contains { $0.message.contains("课表") || $0.title.contains("课表") })
    }

    @Test("没有该版本内容时不弹窗：release(for:) 返回 nil")
    func unknownVersionHasNoRelease()
    {
        #expect(WhatsNewCatalog.release(for: "1.8.2") == nil)
        #expect(WhatsNewCatalog.release(for: "9.9.9") == nil)
        #expect(WhatsNewCatalog.release(for: "") == nil)
        #expect(WhatsNewCatalog.release(for: nil) == nil)
    }

    @Test("旧的 updateID（含 build）不会命中新内容表，升级后只弹一次 1.8.1")
    func legacyUpdateIDDoesNotMatch()
    {
        #expect(WhatsNewCatalog.release(for: "1.8-1") == nil)
        #expect(WhatsNewCatalog.release(for: "1.8.0-1") == nil)
    }

    @Test("latest 与「查看新功能」的回退")
    func latestAndFallback()
    {
        #expect(WhatsNewCatalog.latest.version == "1.8.1")
        #expect(WhatsNewCatalog.releaseForDisplay(version: "1.8.1").id == "1.8.1")
        #expect(WhatsNewCatalog.releaseForDisplay(version: "9.9.9").id == WhatsNewCatalog.latest.id)
        #expect(WhatsNewCatalog.releaseForDisplay(version: nil).id == WhatsNewCatalog.latest.id)
    }
}
