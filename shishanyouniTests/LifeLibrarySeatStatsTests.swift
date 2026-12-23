import Foundation
import Testing
@testable import shishanyouni

@Suite("Life · 图书馆实时座位统计解析")
struct LifeLibrarySeatStatsTests
{
    @Test("数字在标签前：按 .imgdiv 块配对读出 1206 / 56 / 1")
    func parsesCurrentPageStructure() throws
    {
        let stats = try LibraryAPI.parseStats(from: Self.seatPageHTML)
        #expect(stats.available == 1206)
        #expect(stats.inUse == 56)
        #expect(stats.notSignedIn == 1)
    }

    @Test("页面 CSS 里的 1278 / 20px 等数字不会被当成座位数")
    func ignoresCSSNumbers() throws
    {
        let stats = try LibraryAPI.parseStats(from: Self.seatPageHTML)
        #expect(stats.available != 1278)
        #expect(stats.inUse != 7539)
        #expect(stats.notSignedIn != 15)
    }

    @Test("三项任一缺失都抛错，不把解析失败当成 0")
    func missingLabelThrows()
    {
        let html = Self.seatPageHTML.replacingOccurrences(of: "未签到", with: "占位")
        #expect(throws: LibrarySeatStatsError.self) { try LibraryAPI.parseStats(from: html) }
        #expect(throws: LibrarySeatStatsError.self) { try LibraryAPI.parseStats(from: "<html><body>登录页</body></html>") }
    }

    @Test("标签在前（旧结构）不猜数字，直接抛错")
    func labelBeforeNumberThrows()
    {
        let html = Self.seatPageHTML.replacingOccurrences(
            of: "<p>1206</p>\n                  <p style=\"font-size: 14px;margin-top: 0;\">当前可用</p>",
            with: "<p style=\"font-size: 14px;margin-top: 0;\">当前可用</p><p>1206</p>"
        )
        #expect(throws: LibrarySeatStatsError.self) { try LibraryAPI.parseStats(from: html) }
    }

    @Test("合法的 0 仍能解析，不能和解析失败混淆")
    func zeroIsValid() throws
    {
        let html = Self.seatPageHTML.replacingOccurrences(of: "<p>1206</p>", with: "<p>0</p>")
        let stats = try LibraryAPI.parseStats(from: html)
        #expect(stats.available == 0)
        #expect(stats.inUse == 56)
    }

    // 2026-12-23 抓取的 libseat.hzau.edu.cn/self 页面（登录页 HTML）中座位统计块的原文节选。
    // 关键结构：每个 .imgdiv 块里数字 <p> 在前、标签 <p> 在后；块外 CSS / 公告里也有数字。
    private static let seatPageHTML = """
    <!DOCTYPE html>
    <html>
    <head>
    <style>
    .imgdiv { width: 130px; height: 70px; display: flex; margin-top: 20px; }
    .imgdiv p { color: #f3f9f4; margin: 10px 0 0 20px; }
    .imgdiv img { width: 30%; margin-left: 15px; }
    </style>
    </head>
    <body>
    <div class="w960">
      <div class="main login_main heightAuto mobile_sign_bk_white">
        <div class="left notice mobile_sign_hidden">
          <div class="bottom" style="height: 115px">
            <div class="mid left" style="height: 115px;border-radius:5px">
              <div style="margin-top: 15px;">
                <div style=" display: inline-block;">
                  <div class="imgdiv" style="background-color: #7cc689;">
                    <div>
                      <p>1206</p>
                      <p style="font-size: 14px;margin-top: 0;">当前可用</p>
                    </div>
                    <div><img src="/assets/style/pc/img/inuse.png"></div>
                  </div>
                </div>
                <div style=" display: inline-block;">
                  <div class="imgdiv" style="background-color: #1278d5; margin-left: 20px;">
                    <div>
                      <p>56</p>
                      <p style="font-size: 14px;margin-top: 0;">已使用</p>
                    </div>
                    <div><img src="/assets/style/pc/img/free.png"></div>
                  </div>
                </div>
                <div style=" display: inline-block;">
                  <div class="imgdiv" style="background-color: #ef7539; margin-left: 20px;">
                    <div>
                      <p>1</p>
                      <p style="font-size: 14px;margin-top: 0;">未签到</p>
                    </div>
                    <div><img src="/assets/style/pc/img/nosign.png"></div>
                  </div>
                </div>
              </div>
            </div>
          </div>
          <div class="left-announce">
            <p><strong>图书馆关于座位预约系统正式运行的通知</strong></p>
            <p>图书馆于2021年3月1日开通试用，2023年9月11日起正式启用。每人每天有3次预约机会。</p>
          </div>
        </div>
      </div>
    </div>
    </body>
    </html>
    """
}
