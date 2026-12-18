// 学校直连接口、固定请求头地址及公开网页入口。
// 维护固定地址和教务学期码，不保存账号、Cookie、Token，也不发送请求。

import Foundation

/// 保留现有协议、固定查询参数和 CAS service 编码，避免地址整理改变认证行为。
struct SchoolDirectAPI
{
    private init() {}

    // MARK: - CAS 登录与多因子认证

    static let casHost = "cas-paas.hzau.edu.cn"
    static let casOrigin = "https://" + casHost
    static let casLoginPath = "/cas/login"
    private static let casLoginURL = casOrigin + casLoginPath
    static let casRootURL = casOrigin + "/"
    static let casPortalLoginURL = casLoginURL + "?service=https://portal-paas.hzau.edu.cn/"
    static let casElectricityLoginURL = casLoginURL + "?service=https%3A%2F%2Fsdgl.hzau.edu.cn%2Fapi%2Fsso%2Fmobile%2Fcallback%3FtargetUrl%3Dhttps%3A%2F%2Fsdgl.hzau.edu.cn%2Fapi%2Fsso%2Fmobile%2Fcallback"
    static let casGymLoginURL = casLoginURL + "?service=https://tygl.hzau.edu.cn/"
    static let casITCLoginURL = casLoginURL + "?service=https%3A%2F%2Fitc.hzau.edu.cn%2F"
    static let byjxytLoginServiceURL = casLoginURL + "?service=http%3A%2F%2Fbyjxyt.hzau.edu.cn%2Fswlogin"
    static let jwglLoginServiceURL = casLoginURL + "?service=http%3A%2F%2Fjwgl.hzau.edu.cn%2Fsso%2Fhnyyxyiotlogin%3FtargetUrl%3D%7Bbase64%7DaHR0cDovL2p3Z2wuaHphdS5lZHUuY24vc3NvL3Nzby9pbmRleC5qc3A%3D"
    static let mfaDetectURL = casOrigin + "/cas/mfa/detect"
    static let mfaInitSecurePhoneURL = casOrigin + "/cas/mfa/initByType/securephone"

    /// MFA 验证服务器由认证响应提供；这里只统一固定路径，不硬编码其域名。
    static let securePhoneSendPath = "/api/guard/securephone/send"
    static let securePhoneVerifyPath = "/api/guard/securephone/valid"
    static let casLoginResponseMarker = casHost + casLoginPath
    static let portalHost = "portal-paas.hzau.edu.cn"

    // MARK: - 教务学期码

    private static let academicTermCodes = ["1": "3", "2": "12"]

    /// 只接受 App 的单学期选项。全年查询由调用方拆成两个学期。
    static func academicTermCode(from term: String) throws -> String
    {
        guard let code = academicTermCodes[term] else
        {
            throw NSError(domain: "SchoolDirectAPI", code: 400, userInfo: [
                NSLocalizedDescriptionKey: "学期无效，请选择上学期或下学期。"
            ])
        }
        return code
    }

    /// 兼容学校原始字段与旧缓存。未知值不能推断为上学期。
    static func localTerm(from code: String) -> String?
    {
        if academicTermCodes[code] != nil { return code }
        return academicTermCodes.first { $0.value == code }?.key
    }

    // MARK: - 教务一体化：课表、课程、考试与校历

    static let academicOrigin = "http://byjxyt.hzau.edu.cn"
    static let academicTimetableReferer = academicOrigin + "/kbcx/xskbcx_cxXskbcxIndex.html?gnmkdm=N2151&layout=default"
    static let timetableURL = academicOrigin + "/kbcx/xskbcxMobile_cxXsKb.html"
    static let timetableReferer = academicOrigin + "/kbcx/xskbcxMobile_cxTimeTableIndex.html?gnmkdm=N2190&layout=default"
    static let curriculumImportURL = academicOrigin + "/kbcx/xskbcx_cxXsKb.html?gnmkdm=index"
    static let courseSearchURL = academicOrigin + "/kbdy/kckbdy_cxKckbdyList.html?gnmkdm=N214520"
    static let courseDetailURL = academicOrigin + "/kbdy/kckbdy_cxKcKb.html?gnmkdm=N214520"
    static let examURL = academicOrigin + "/kwgl/kscx_cxXsksxxIndex.html?doType=query&gnmkdm=N358105"
    static let schoolCalendarURL = academicOrigin + "/pkgl/xlglMobile_cxXlIndexForxs.html"

    // MARK: - 教务系统：成绩

    static let teachingSystemHost = "jwgl.hzau.edu.cn"
    static let teachingSystemOrigin = "http://" + teachingSystemHost
    static let teachingLoginPathPrefix = "/xtgl/login"
    static let teachingSystemSSOURL = teachingSystemOrigin + "/sso/hnyyxyiotlogin"
    static let teachingSystemLoginURL = teachingSystemOrigin + teachingLoginPathPrefix + "_slogin.html"
    static let gradeListURL = teachingSystemOrigin + "/cjcx/cjcx_cxXsgrcj.html?doType=query&gnmkdm=N305005"
    static let gradeDetailURL = teachingSystemOrigin + "/cjcx/cjcx_cxCjxqGjh.html"
    static let gradeReferer = teachingSystemOrigin + "/cjcx/cjcx_cxDgXscj.html?gnmkdm=N305005&layout=default"
    static let transcriptReferer = teachingSystemOrigin + "/bysxxcx/xscjzbdy_cxXscjzbdyIndex.html?gnmkdm=N558020&layout=default"
    static let transcriptEligibilityURL = teachingSystemOrigin + "/bysxxcx/xscjzbdy_cxXsCount.html?gnmkdm=N558020"
    static let transcriptFileTypeURL = teachingSystemOrigin + "/bysxxcx/xscjzbdy_cxGswjlx.html?gnmkdm=N558020"
    static let transcriptGenerateURL = teachingSystemOrigin + "/bysxxcx/xscjzbdy_dyList.html?gnmkdm=N558020"
    static let transcriptPDFPathPrefix = "/templete/scorePrint/"

    // MARK: - 教务系统：学生评教

    static let teachingEvaluationPageURL = teachingSystemOrigin + "/xspjgl/xspj_cxXspjIndex.html?gnmkdm=N401605&layout=default"
    static let teachingEvaluationListURL = teachingSystemOrigin + "/xspjgl/xspj_cxXspjIndex.html?doType=query&gnmkdm=N401605"
    static let teachingEvaluationSummaryURL = teachingSystemOrigin + "/xspjgl/xspj_cxXspjqk.html?gnmkdm=N401605"

    // MARK: - 学工系统：请假

    static let studentAffairsHost = "bkxgxt.hzau.edu.cn"
    static let studentAffairsOrigin = "https://" + studentAffairsHost
    static let studentAffairsBasePath = "/zftal-xgxt-web"
    static let studentAffairsAPIOrigin = studentAffairsOrigin + studentAffairsBasePath
    static let studentAffairsCheckURL = studentAffairsAPIOrigin + "/teacher/xtgl/index/check.zf"
    static let studentAffairsAccountPath = "/teacher/xtgl/login/getCurrentUser.zf"
    static let leaveFormPathPrefix = "/dynamic/form/group/qjsq/"
    static let leaveFormPath = leaveFormPathPrefix + "default.zf"
    static let leaveStatusPath = "/rcsw/qjgl/xssfxs.zf"
    static let leaveValidDaysPath = "/rcsw/qjgl/qjyxts.zf"
    static let leaveSubmitPath = "/bizFlow/apply/qjsq.zf"
    static let leaveRecordsPath = "/bizFlow/applylist.zf"

    static var studentAffairsCASLoginURL: String
    {
        var components = URLComponents(string: casLoginURL)!
        components.queryItems = [URLQueryItem(name: "service", value: studentAffairsCheckURL)]
        return components.url!.absoluteString
    }

    // MARK: - 选课与退课

    static let courseSelectionIndexURL = academicOrigin + "/xsxk/zzxkyzb_cxZzxkYzbIndex.html?gnmkdm=N253512&layout=default"
    static let courseSelectionDisplayURL = academicOrigin + "/xsxk/zzxkyzb_cxZzxkYzbDisplay.html"
    static let courseSelectionCatalogURL = academicOrigin + "/xsxk/zzxkyzb_cxZzxkYzbPartDisplay.html?gnmkdm=N253512"
    static let courseSelectionParentClassURL = academicOrigin + "/xsxk/zzxkyzb_cxJxbWithKchZzxkYzb.html?gnmkdm=N253512"
    static let courseSelectionChildDialogURL = academicOrigin + "/xsxk/zzxkyzb_xkZyZzxkYzbZjxb.html?gnmkdm=N253512"
    static let courseSelectionChildDisplayURL = academicOrigin + "/xsxk/zzxkyzb_xkZyDisplayZzxkYzbZjxb.html?gnmkdm=N253512"
    static let courseSelectionSubmitURL = academicOrigin + "/xsxk/zzxkyzb_xkBcZyZzxkYzb.html?gnmkdm=N253512"
    static let courseSelectionDropCheckURL = academicOrigin + "/xsxk/zzxkyzb_xkJcInXksjZzxkYzb.html?gnmkdm=N253512"
    static let courseSelectionDropURL = academicOrigin + "/xsxk/zzxkyzb_tuikBcZzxkYzb.html?gnmkdm=N253512"
    static let courseSelectionPreferenceSyncURL = academicOrigin + "/xsxk/zzxkyzb_xkBcZypxZzxkYzb.html?gnmkdm=N253512"
    /// 教学班参数来自当前会话，不在这里保存或复用其它账号的 jxb_ids。
    static let selectedClassSchedulesURL = academicOrigin + "/xsxk/zzxkyzb_cxZkcZzxkYzb.html?gnmkdm=N253512"
    static let selectedCoursesURL = academicOrigin + "/xsxk/zzxkyzb_cxZzxkYzbChoosedDisplay.html?gnmkdm=N253512"

    // MARK: - 电费系统

    static let electricityOrigin = "https://sdgl.hzau.edu.cn"
    static let electricityBaseURL = electricityOrigin + "/api/base"
    static let electricitySearchMeterReferer = electricityOrigin + "/mobile/pages/module/search-meter"
    static let electricityBindingSearchReferer = electricityOrigin + "/mobile/pages/module/search?url=%2Fpages%2FbindingAccount%2Faccountbind"
    static let electricityBindingPageURL = electricityOrigin + "/mobile/pages/bindingAccount/accountbind"

    static let electricityBuildingListURL = electricityBaseURL + "/baseBuildings/getBuildList?size=999&current=1"
    static let electricityFloorListURL = electricityBaseURL + "/rooms/getAllFoolNumByBuildId"
    static let electricityRoomListURL = electricityBaseURL + "/rooms/getRoomListByBuildIdAndFloor"
    static let electricityRoomQueryURL = electricityBaseURL + "/rooms/queryRoomList"

    // MARK: - 体测与环湖跑

    static let gymOrigin = "https://tygl.hzau.edu.cn"
    static let gymRootURL = gymOrigin + "/"
    static let gymRunScoreURL = gymOrigin + "/main.php?module=stu&title=stu_sun_score"
    static let gymPhysicalScoreURL = gymOrigin + "/main.php?module=stu&title=stu_ht_score"
    static let gymReferer = gymOrigin + "/main.php"

    static let physicalTestStandard = URL(string: "http://www.moe.gov.cn/s78/A17/twys_left/moe_938/moe_792/s3273/201407/t20140708_171692.html")!

    // MARK: - ITC 作业平台

    static let itcOrigin = "https://itc.hzau.edu.cn"
    static let itcCourseListURL = itcOrigin + "/courselist.jsp?courseID=0"

    /// 相对路径供现有 ITC 请求构造器使用；课程、作业 ID 仍由调用方传入。
    static let itcCourseListPath = "/courselist.jsp"
    static let itcAssignmentPath = "/assignment/index.jsp"

    // MARK: - 学校公开网页入口

    static let librarySeatURL = "https://libseat.hzau.edu.cn/self"
    static let campusMapURL = "http://gis.hzau.edu.cn/index.shtml"
    static let campusBusURL = "https://car.hzau.edu.cn/passenger/pages/map"
    static let vehicleReserveURL = "http://tcsf.hzau.edu.cn/IDKJ-APPLY/qrCode/openId"
    static let chargingStationURL = "https://bus.hzau.edu.cn/cdz/"
    static let schoolCalendarArticleURL = "https://open.work.weixin.qq.com/wwopen/mpnews?mixuin=lu0DCgAABwCtk1udAAAUAA&mfid=WW0330-Z_3nCwAABwA3LVBi1SETCAdPydka6&idx=0&sn=31fb6968b113196aeff1db5776c0fcc2&version=5.0.9.6029&platform=win"
}
