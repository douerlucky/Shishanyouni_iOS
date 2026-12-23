import Foundation
import Testing
@testable import shishanyouni

/// AC-11：选课结果分类、退选规则解析、已选匹配、unknown 回查与目录分页边界的纯函数单测。
struct ChooseCourseRulesTests
{
    // MARK: - mutationResult：结果分类

    private func mutation(
        _ json: String,
        markers: [String] = ["选课成功", "已选上"]
    ) -> CourseMutationResult
    {
        CourseMutationService.mutationResult(from: Data(json.utf8), successMarkers: markers)
    }

    @Test("flag=-1 的满班协议串翻译成本地文案，不把 0,<hex>,59 展示给用户")
    func opaqueCapacityRejectionIsTranslated()
    {
        let result = mutation(#"{"flag":"-1","msg":"0,52F32D19E2054082E065000000000001,59"}"#)
        #expect(result.status == .rejected)
        #expect(result.verified == false)
        #expect(result.message == "该教学班已无余量，不可选！")
    }

    @Test("flag=-1 / 0 与中文失败文案都归到拒绝，不落到 unknown")
    func businessFlagsAndNegativeMarkersAreRejected()
    {
        let flagMinusOne = mutation(#"{"flag":"-1","msg":"当前不在选课时间"}"#)
        #expect(flagMinusOne.status == .rejected)
        #expect(flagMinusOne.message == "当前不在选课时间")

        let flagZero = mutation(#"{"flag":"0","msg":"该教学班已满"}"#)
        #expect(flagZero.status == .rejected)
        #expect(flagZero.message == "该教学班已满")

        let chineseFailure = mutation(#"{"flag":"1","msg":"选课失败：时间冲突"}"#)
        #expect(chineseFailure.status == .rejected)
        #expect(chineseFailure.message == "选课失败：时间冲突")

        let maxOne = mutation(#"{"flag":"0","msg":"一门课程最多可选1个志愿！"}"#)
        #expect(maxOne.status == .rejected)
        #expect(maxOne.message == "一门课程最多可选1个志愿！")
    }

    @Test("1\r\n 这类 JSON 标量与 flag=1 的响应识别为成功（等核验）")
    func scalarAndFlagSuccess()
    {
        let scalar = mutation("1\r\n")
        #expect(scalar.status == .success)
        #expect(scalar.verified == nil)
        #expect(!scalar.succeeded)
        #expect(scalar.message == "服务器已受理本次请求。")

        let flag = mutation(#"{"flag":"1","msg":"选课成功"}"#)
        #expect(flag.status == .success)
        #expect(flag.verified == nil)

        let successBool = mutation(#"{"success":true,"msg":"选课成功"}"#)
        #expect(successBool.status == .success)

        let marker = mutation(#"{"msg":"已选上"}"#)
        #expect(marker.status == .success, "只有成功文案、不带 flag 时仍按 successMarkers 识别")
    }

    @Test("既没有成功标记也没有失败文案的响应归到 unknown，要求人工确认")
    func ambiguousResponseIsUnknown()
    {
        let result = mutation(#"{"msg":"已受理，请稍后查看"}"#)
        #expect(result.status == .unknown)
        #expect(result.verified == nil)
        #expect(result.message.contains("请手动刷新确认"))
        #expect(!result.message.contains("选课成功"))
    }

    @Test("success=false 明确判为拒绝并保留服务端中文原因")
    func explicitFailureBoolIsRejected()
    {
        let result = mutation(#"{"success":false,"msg":"已选过该课程"}"#)
        #expect(result.status == .rejected)
        #expect(result.message == "已选过该课程")
    }

    @Test("空 msg 的拒绝响应不把原始 JSON 或机器状态透给用户")
    func rejectionWithoutMessageGetsLocalizedText()
    {
        let result = mutation(#"{"flag":"0","msg":""}"#)
        #expect(result.status == .rejected)
        #expect(result.message == "教务系统拒绝了本次请求。")
    }

    @Test("HTML 标签被清理、长十六进制 token 被隐藏")
    func sanitizedMessageStripsHTMLAndTokens()
    {
        let html = mutation(#"{"flag":"0","msg":"<b>该教学班已满</b>"}"#)
        #expect(html.status == .rejected)
        #expect(html.message == "该教学班已满")

        let longToken = String(repeating: "a", count: 48)
        let tokenised = mutation("{\"flag\":\"0\",\"msg\":\"操作失败：\(longToken)\"}")
        #expect(tokenised.status == .rejected)
        #expect(!tokenised.message.contains(longToken))
        #expect(tokenised.message.contains("<已隐藏>"))
    }

    // MARK: - 退选规则解析

    private func decision(_ raw: String) -> DropCheckDecision
    {
        CourseMutationService.dropCheckDecision(from: Data(raw.utf8))
    }

    @Test("退选规则只接受明确的允许/拒绝标量，未知值一律拦截")
    func dropCheckDecisionTable()
    {
        let allowed = ["1\r\n", "true", "true\n", #"{"success":true}"#, #"{"flag":"1"}"#, #"{"flag":1}"#, #"{"data":{"allow":true}}"#, "[1]", #"[true]"#]
        for raw in allowed
        {
            #expect(decision(raw) == .allowed, "\(raw) 应判为 allowed")
        }

        let denied = ["0", "false", #"{"success":false}"#, #"{"flag":"0"}"#, #"{"flag":0}"#, #"{"allow":false}"#, #"{"data":{"code":0}}"#, "[0]"]
        for raw in denied
        {
            #expect(decision(raw) == .denied, "\(raw) 应判为 denied")
        }

        let unknown = ["", "garbage", "2", "-1", #"{"foo":"bar"}"#, #"{"success":"maybe"}"#, #"{"flag":-1}"#]
        for raw in unknown
        {
            #expect(decision(raw) == .unknown, "\(raw) 应判为 unknown")
        }
    }

    // MARK: - 已选课程匹配（AC-5 的规则底座）

    private let tokenA = String(repeating: "a", count: 48)
    private let tokenB = String(repeating: "b", count: 48)

    private func catalogCourse(
        classID: String,
        courseID: String,
        courseCode: String,
        token: String
    ) -> CourseSearchResult
    {
        CourseSearchResult(
            courseCode: courseCode,
            courseID: courseID,
            courseName: "高等数学",
            teachingClassName: classID,
            credit: "3",
            classLevels: 1,
            teachingClassID: classID,
            selectionToken: token,
            context: CourseSelectionContext(),
            selectionCaption: "高等数学"
        )
    }

    private func selectedCourse(
        classID: String,
        courseID: String,
        courseCode: String,
        token: String
    ) throws -> SelectedCourse
    {
        let json = "{\"jxb_id\":\"\(classID)\",\"kch\":\"\(courseCode)\",\"kch_id\":\"\(courseID)\",\"kcmc\":\"高等数学\",\"jxb_ids\":\"\(token)\",\"sfktk\":\"1\"}"
        return try JSONDecoder().decode(SelectedCourse.self, from: Data(json.utf8))
    }

    @Test("已选匹配精确到教学班：同课程其他班不算同一个班")
    func exactMatchIsPerTeachingClass() throws
    {
        let a = try selectedCourse(classID: "J1", courseID: "C1", courseCode: "K1", token: tokenA)
        let selected = [a]
        let classA = catalogCourse(classID: "J1", courseID: "C1", courseCode: "K1", token: tokenA)
        let classB = catalogCourse(classID: "J2", courseID: "C1", courseCode: "K1", token: tokenB)
        let otherCourse = catalogCourse(classID: "J9", courseID: "C9", courseCode: "K9", token: tokenB)

        #expect(SelectedCourseMatching.exactMatch(for: classA, in: selected)?.id == a.id)
        #expect(SelectedCourseMatching.exactMatch(for: classB, in: selected) == nil)
        #expect(SelectedCourseMatching.exactMatch(for: otherCourse, in: selected) == nil)
    }

    @Test("选择 token 也能定位同一个教学班（教学班 ID 缺失时仍能显示退选）")
    func exactMatchFallsBackToSelectionToken() throws
    {
        let a = try selectedCourse(classID: "J1", courseID: "C1", courseCode: "K1", token: tokenA)
        let tokenOnly = catalogCourse(classID: "", courseID: "C1", courseCode: "K1", token: tokenA)
        #expect(SelectedCourseMatching.exactMatch(for: tokenOnly, in: [a])?.id == a.id)
    }

    @Test("同课程其他教学班返回已选记录，用于禁用按钮并提示先退选")
    func otherClassMatchBlocksSiblingTeachingClass() throws
    {
        let a = try selectedCourse(classID: "J1", courseID: "C1", courseCode: "K1", token: tokenA)
        let selected = [a]
        let classA = catalogCourse(classID: "J1", courseID: "C1", courseCode: "K1", token: tokenA)
        let classB = catalogCourse(classID: "J2", courseID: "C1", courseCode: "K1", token: tokenB)
        let otherCourse = catalogCourse(classID: "J9", courseID: "C9", courseCode: "K9", token: tokenB)

        #expect(SelectedCourseMatching.otherClassMatch(for: classA, in: selected) == nil, "本班已精确命中，走退选")
        #expect(SelectedCourseMatching.otherClassMatch(for: classB, in: selected)?.id == a.id)
        #expect(SelectedCourseMatching.otherClassMatch(for: otherCourse, in: selected) == nil)
        #expect(SelectedCourseMatching.otherClassMatch(for: classB, in: []) == nil)
    }

    @Test("课程级 contains 与预检同口径：课程 ID 或课程号相同即同一门课")
    func courseLevelContainment() throws
    {
        let a = try selectedCourse(classID: "J1", courseID: "C1", courseCode: "K1", token: tokenA)
        let sameID = catalogCourse(classID: "J2", courseID: "C1", courseCode: "OTHER", token: tokenB)
        let sameCode = catalogCourse(classID: "J3", courseID: "OTHER", courseCode: "K1", token: tokenB)
        let unrelated = catalogCourse(classID: "J4", courseID: "C2", courseCode: "K2", token: tokenB)

        #expect(SelectedCourseMatching.contains(course: sameID, in: [a]))
        #expect(SelectedCourseMatching.contains(course: sameCode, in: [a]))
        #expect(!SelectedCourseMatching.contains(course: unrelated, in: [a]))
        #expect(SelectedCourseMatching.contains(course: a, in: [a]))
    }

    // MARK: - unknown 回查结论

    @Test("unknown 回查：只有读到最新已选列表才可能 confirmed")
    func recheckDecisionTable()
    {
        #expect(CourseRecheckDecision.selection(readSucceeded: true, isSelected: true) == .confirmed)
        #expect(CourseRecheckDecision.selection(readSucceeded: true, isSelected: false) == .notConfirmed)
        #expect(CourseRecheckDecision.selection(readSucceeded: false, isSelected: true) == .readFailed)

        #expect(CourseRecheckDecision.drop(readSucceeded: true, isStillSelected: false) == .confirmed)
        #expect(CourseRecheckDecision.drop(readSucceeded: true, isStillSelected: true) == .notConfirmed)
        #expect(CourseRecheckDecision.drop(readSucceeded: false, isStillSelected: false) == .readFailed)
    }

    // MARK: - AC-8 目录分页边界

    private func hasMore(
        _ payload: [String: Any] = [:],
        returned: Int,
        start: Int,
        end: Int
    ) -> Bool
    {
        CourseCatalogService.catalogHasMore(
            payload: payload,
            returnedCount: returned,
            requestedStart: start,
            requestedEnd: end
        )
    }

    private func nextStart(
        returned: Int,
        start: Int,
        end: Int,
        hasMore: Bool
    ) -> Int
    {
        CourseCatalogService.catalogNextRangeStart(
            requestedStart: start,
            requestedEnd: end,
            returnedCount: returned,
            hasMore: hasMore
        )
    }

    @Test("有 totalResult 时按“本段实际覆盖到第几条”判断 hasMore")
    func hasMoreUsesTotalAndActualCoverage()
    {
        #expect(hasMore(["totalResult": 30], returned: 20, start: 1, end: 20))
        #expect(!hasMore(["totalResult": 20], returned: 20, start: 1, end: 20))
        #expect(!hasMore(["totalResult": 19], returned: 20, start: 1, end: 20))
        #expect(hasMore(["queryModel": ["totalResult": 30]], returned: 20, start: 1, end: 20))
    }

    @Test("totalResult 固定为 0 / 缺失时，返回满 10 条（学校压回旧页大小）也算还有更多")
    func hasMoreFallsBackToFullPageHeuristic()
    {
        #expect(hasMore(["totalResult": 0], returned: 10, start: 1, end: 20))
        #expect(hasMore([:], returned: 20, start: 1, end: 20))
        #expect(!hasMore([:], returned: 9, start: 1, end: 20))
        #expect(!hasMore([:], returned: 0, start: 1, end: 20))
        #expect(!hasMore([:], returned: 0, start: 21, end: 40))
    }

    @Test("nextRangeStart 按实际返回条数推进，服务端只给 10 条时不会跳过 11–20")
    func nextRangeStartAdvancesByReturnedCount()
    {
        #expect(nextStart(returned: 20, start: 1, end: 20, hasMore: true) == 21)
        #expect(nextStart(returned: 10, start: 1, end: 20, hasMore: true) == 11)
        #expect(nextStart(returned: 10, start: 21, end: 40, hasMore: true) == 31)
        #expect(nextStart(returned: 5, start: 21, end: 40, hasMore: false) == 41)
        #expect(nextStart(returned: 0, start: 21, end: 40, hasMore: false) == 41)
    }
}
