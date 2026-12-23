import Foundation
import Testing
@testable import shishanyouni

/// AC-11：HTML 上下文/页签规则、sksj 时间表、倒计时与时区的文本/时间解析单测。
struct ChooseCourseParsingTests
{
    // MARK: - HTML 上下文

    @Test("HTML 隐藏字段、jg_id_1 归一和 JS 字面量都能读出；无关字段不入上下文")
    func contextParsesInputsAndScriptLiterals()
    {
        let html = """
        <input type="hidden" name="xkxnm" value="2026">
        <input type="hidden" name="xkxqm" value="3">
        <input type="hidden" id="jg_id_1" value="42">
        <input name="foo" value="ignored">
        <script>var rlkz = '1';</script>
        <script>$('#xkkz_id').val('XK9');</script>
        """
        let context = CourseSelectionHTML.context(from: html)
        #expect(context.value("xkxnm") == "2026")
        #expect(context.value("xkxqm") == "3")
        #expect(context.value("jg_id") == "42")
        #expect(context.value("foo").isEmpty)
        #expect(context.value("rlkz") == "1")
        #expect(context.value("xkkz_id") == "XK9")
    }

    @Test("展示元数据（学分/倒计时/截止时间）从正文和内联脚本解析，且不属于提交必填字段")
    func contextParsesPresentationMetadata()
    {
        let html = """
        <div>总学分最低 12 最高 30 已获得学分 4 本学期已选学分 10</div>
        <div id="yxxfs">11.5</div>
        <div>距选课结束还剩 2 天</div>
        <script>var xkjssj = '2026-09-01 12:00:00';</script>
        """
        let context = CourseSelectionHTML.context(from: html)
        #expect(context.value("selectionMinimumCredit") == "12")
        #expect(context.value("selectionMaximumCredit") == "30")
        #expect(context.value("earnedCredit") == "4")
        #expect(context.value("yxxfs") == "11.5")
        #expect(context.value("selectionCountdownText") == "距选课结束还剩 2 天")
        #expect(context.value("xkjssj") == "2026-09-01 12:00:00")
        #expect(!CourseSelectionContext.selectionRequiredFields.contains("selectionMinimumCredit"))
        #expect(!CourseSelectionContext.selectionRequiredFields.contains("xkjssj"))

        let overview = context.overview
        #expect(overview.minimumCredit == 12)
        #expect(overview.maximumCredit == 30)
        #expect(overview.earnedCredit == 4)
        #expect(overview.selectionEndDate == Calendar.school.date(from: DateComponents(year: 2026, month: 9, day: 1, hour: 12)))
    }

    @Test("页面上的 queryCourse 五类页签规则被解析并按类别去重")
    func catalogRulesAreParsedFromAnchors()
    {
        let html = """
        <a onclick="queryCourse(this,'01','XK001')">主修课程</a>
        <a href="javascript:queryCourse(this, '02', 'XK002');">通识选修课</a>
        <a onclick="queryCourse(this,'03','XK003')">体育</a>
        <a onclick="queryCourse(this,'04','XK004')">英语</a>
        <a onclick="queryCourse(this,'05','XK005')">MOOC</a>
        <a onclick="queryCourse(this,'01','XK001')">主修课程</a>
        <a href="/help">课程说明</a>
        """
        let rules = CourseSelectionHTML.catalogRules(from: html)
        #expect(rules.count == 5)
        #expect(rules.first(where: { $0.category == .major })?.courseTypeCode == "01")
        #expect(rules.first(where: { $0.category == .major })?.controlID == "XK001")
        #expect(rules.first(where: { $0.category == .generalEducation })?.controlID == "XK002")
        #expect(rules.first(where: { $0.category == .physicalEducation })?.courseTypeCode == "03")
        #expect(rules.first(where: { $0.category == .english })?.controlID == "XK004")
        #expect(rules.first(where: { $0.category == .mooc })?.controlID == "XK005")
        #expect(rules.filter { $0.category == .major }.count == 1)
    }

    // MARK: - sksj 时间解析

    private func scheduleEntry(_ time: String, location: String? = "A101") -> SelectedCourseScheduleEntry
    {
        let object: [String: Any] = [
            "kch_id": "C1",
            "kch": "K1",
            "kcmc": "高等数学",
            "fjxb_id": "P1",
            "jxb_id": "J1",
            "jxbmc": "1班",
            "jsxm": "张/张老师",
            "sksj": time,
            "jxdd": location ?? ""
        ]
        let data = try! JSONSerialization.data(withJSONObject: object)
        let entries = try! SelectedCourseScheduleEntry.decodeEntries(from: data)
        return entries.first!
    }

    @Test("sksj 多段解析为周/星期/节次，br 分段各自对应地点")
    func scheduleParserSplitsMultipleLines()
    {
        let occurrences = CourseScheduleParser.occurrences(
            from: scheduleEntry("星期二第1-2节{10-15周}<br/>星期四第3-4节{3-4周,6-11周}")
        )
        #expect(occurrences.count == 2)
        #expect(occurrences[0].weekdays == [2])
        #expect(occurrences[0].periods == [1, 2])
        #expect(occurrences[0].weeks == Array(10 ... 15))
        #expect(occurrences[0].entry.location == "A101")
        #expect(occurrences[1].weekdays == [4])
        #expect(occurrences[1].periods == [3, 4])
        #expect(occurrences[1].weeks == [3, 4, 6, 7, 8, 9, 10, 11])
    }

    @Test("单双周逐片段过滤：4-6周(双),7-9周(单) 只保留对应奇偶周")
    func scheduleParserAppliesParityPerSegment()
    {
        let occurrences = CourseScheduleParser.occurrences(
            from: scheduleEntry("星期二第1-2节 4-6周(双),7-9周(单)")
        )
        #expect(occurrences.count == 1)
        #expect(occurrences[0].weeks == [4, 6, 7, 9])
        #expect(occurrences[0].periods == [1, 2])
        #expect(occurrences[0].entry.courseName == "高等数学")
        #expect(occurrences[0].entry.teachingClassName == "1班")
    }

    @Test("没有显式周次时回退 1–20 周；整行单/双周按奇偶过滤")
    func scheduleParserFallsBackToDefaultWeeks()
    {
        let all = CourseScheduleParser.occurrences(from: scheduleEntry("星期五第5-6节"))
        #expect(all.count == 1)
        #expect(all[0].weeks == Array(1 ... 20))
        #expect(all[0].weekdays == [5])
        #expect(all[0].periods == [5, 6])

        let odd = CourseScheduleParser.occurrences(from: scheduleEntry("星期一第1-2节 单周"))
        #expect(odd[0].weeks == Array(stride(from: 1, through: 19, by: 2)))

        let even = CourseScheduleParser.occurrences(from: scheduleEntry("星期一第1-2节 双周"))
        #expect(even[0].weeks == Array(stride(from: 2, through: 20, by: 2)))
    }

    @Test("星期日/天映射到 7；无法确认的文本不臆测成有课；无地点显示待定")
    func scheduleParserHandlesSundayAndUnknownText()
    {
        let sunday = CourseScheduleParser.occurrences(from: scheduleEntry("星期天第1-2节{1-2周}", location: nil))
        #expect(sunday.count == 1)
        #expect(sunday[0].weekdays == [7])
        #expect(sunday[0].weeks == [1, 2])
        #expect(sunday[0].entry.location == "地点待定")

        #expect(CourseScheduleParser.occurrences(from: scheduleEntry("时间待定")).isEmpty)
        // 空时间不应该被解析成排课；decodeEntries 会过滤掉无时间的行，因此这里不能走 first!。
        let emptyTimeData = try! JSONSerialization.data(withJSONObject: [
            "kcmc": "高等数学", "sksj": "", "jxdd": "A101",
        ])
        #expect(try! SelectedCourseScheduleEntry.decodeEntries(from: emptyTimeData).isEmpty)
    }

    // MARK: - 倒计时与时区（AC-3）

    private func overview(_ values: [String: String]) -> CourseSelectionOverview
    {
        CourseSelectionOverview(context: CourseSelectionContext(values: values))
    }

    @Test("有 selectionEndDate 时倒计时按传入时间实时重算，静态 syts/syxs 不再冻结它")
    func countdownRecalculatesFromDeadline()
    {
        let overview = overview(["xkjssj": "2026-09-01 12:00:00", "syts": "5", "syxs": "5"])
        let deadline = Calendar.school.date(from: DateComponents(year: 2026, month: 9, day: 1, hour: 12))!
        #expect(overview.selectionEndDate == deadline)
        #expect(overview.remainingDays == 5)
        #expect(overview.countdownText(at: deadline.addingTimeInterval(-86_400)) == "距选课结束还剩1天")
        #expect(overview.countdownText(at: deadline.addingTimeInterval(-86_400 - 1)) == "距选课结束还剩2天")
        #expect(overview.countdownText(at: deadline.addingTimeInterval(-3_600)) == "距选课结束还剩1小时")
        #expect(overview.countdownText(at: deadline.addingTimeInterval(-1)) == "距选课结束还剩1小时")
        #expect(overview.countdownText(at: deadline) == "本轮选课已结束")
        #expect(overview.countdownText(at: deadline.addingTimeInterval(60)) == "本轮选课已结束")
    }

    @Test("没有截止时间时才用静态 syts/syxs 与服务器倒计时文案兜底")
    func countdownFallsBackToStaticSnapshot()
    {
        let days = overview(["syts": "3", "syxs": "0"])
        #expect(days.selectionEndDate == nil)
        #expect(days.countdownText(at: Date()) == "距选课结束还剩3天")

        let hours = overview(["syts": "0", "syxs": "7"])
        #expect(hours.countdownText(at: Date()) == "距选课结束还剩7小时")

        let server = overview(["selectionCountdownText": "距选课结束还剩 30 分钟"])
        #expect(server.countdownText(at: Date()) == "距选课结束还剩 30 分钟")

        let none = overview([:])
        #expect(none.countdownText(at: Date()) == nil)
    }

    @Test("无时区的截止时间按 Asia/Shanghai 解释；8 位/14 位纯数字日期不被当成 Unix 秒")
    func deadlineParsesInSchoolTimeZone()
    {
        let expected = Calendar.school.date(from: DateComponents(year: 2026, month: 9, day: 1, hour: 12))!
        #expect(CourseSelectionOverview.dateValue("2026-09-01 12:00:00") == expected)
        #expect(CourseSelectionOverview.dateValue("2026/09/01 12:00") == expected)
        #expect(CourseSelectionOverview.dateValue("2026年09月01日 12:00") == expected)

        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let utcHour = utc.component(.hour, from: CourseSelectionOverview.dateValue("2026-09-01 12:00:00")!)
        #expect(utcHour == 4, "上海 12:00 对应 UTC 04:00，不能按设备时区偏移")

        #expect(CourseSelectionOverview.dateValue("20260901") == Calendar.school.date(from: DateComponents(year: 2026, month: 9, day: 1)))
        #expect(CourseSelectionOverview.dateValue("20260901120000") == expected)
    }

    @Test("选课学期兜底按学校日历换年：上海元旦凌晨仍属于上一学年春季")
    func semesterFallbackUsesSchoolCalendar()
    {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let date = utc.date(from: DateComponents(year: 2025, month: 12, day: 31, hour: 18))!
        let semester = SelectedCourseSemester.current(at: date)
        #expect(semester.academicYear == "2025")
        #expect(semester.termCode == "12")
        #expect(semester.displayName == "2025-2026 春季学期")
    }

    // MARK: - 文本清理

    @Test("课程名、展示文本与教师名清理 HTML 和简介后缀")
    func textHelpersCleanServerStrings()
    {
        #expect(CourseSelectionJSON.courseName("(2024)高等数学 简介 - 3学分") == "高等数学")
        #expect(CourseSelectionJSON.displayText("<b>张老师</b><br/>李老师") == "张老师\n李老师")
        #expect(CourseSelectionJSON.teacherName("张/张老师;李/李老师") == "张老师、李老师")
    }
}