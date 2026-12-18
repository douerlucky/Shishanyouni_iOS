/// 狮山有你后端固定地址。个人业务使用 V3，公开查询沿用原路径。
struct ShishanyouniAPI
{
    private init() {}

    static let origin = "https://lion.hzau.edu.cn"
    private static let iosBaseURL = origin + "/app/ios"
    private static let v3BaseURL = iosBaseURL + "/v3"

    // MARK: - 账号绑定与短信验证

    static let bindURL = v3BaseURL + "/bind"
    static let sendCodeURL = v3BaseURL + "/sendCode"
    static let submitCodeURL = v3BaseURL + "/submitCode"
    static let revokeURL = v3BaseURL + "/revoke"

    // MARK: - 成绩、考试、课表与环湖跑

    static let gradeURL = v3BaseURL + "/score"
    static let examURL = v3BaseURL + "/exam"
    static let timetableURL = v3BaseURL + "/timetable"
    static let southlakeURL = v3BaseURL + "/southlake"

    // MARK: - 空教室与课程查询

    static let classroomURL = iosBaseURL + "/freeroom/getToday"
    static let courseSearchURL = iosBaseURL + "/rub/keyword"
    static let courseDetailURL = iosBaseURL + "/rub/getByClassCode"

    // MARK: - 图书馆馆藏

    static let bookListURL = iosBaseURL + "/library/bookList"
    static let bookDetailURL = iosBaseURL + "/library/bookDetail"

    // MARK: - 攻略与社团

    static let guideListURL = iosBaseURL + "/guide/getinfo"
    static let guideDetailURL = iosBaseURL + "/guide/findbyid"
    static let clubListURL = iosBaseURL + "/club/getall"
    static let clubDetailURL = iosBaseURL + "/club/getbyid"
}
