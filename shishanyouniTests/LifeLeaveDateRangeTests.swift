import Foundation
import Testing
@testable import shishanyouni

@MainActor
@Suite("Life · 请假日期约束与表单校验（LF-6）")
struct LifeLeaveDateRangeTests
{
    @Test("开始早于学校最早、结束晚于学校最晚、结束不晚于开始都要给出具体错误")
    func validationMessagesAreSpecific() throws
    {
        let bounds = LeaveDateBounds(minimum: date("2026-08-31 00:00:00"), maximum: date("2027-01-17 23:59:59"))

        #expect(bounds.validationMessage(start: date("2026-10-10 08:00:00"), end: date("2026-10-11 08:00:00")) == nil)
        #expect(bounds.validationMessage(start: date("2026-10-11 08:00:00"), end: date("2026-10-11 08:00:00")) == "结束时间需晚于开始时间。")
        #expect(bounds.validationMessage(start: date("2026-10-11 08:00:00"), end: date("2026-10-10 08:00:00")) == "结束时间需晚于开始时间。")

        let early = try #require(bounds.validationMessage(start: date("2026-08-30 08:00:00"), end: date("2026-09-01 08:00:00")))
        #expect(early.contains("开始时间不能早于"))
        let late = try #require(bounds.validationMessage(start: date("2027-01-16 08:00:00"), end: date("2027-01-18 08:00:00")))
        #expect(late.contains("结束时间不能晚于"))

        // 正好落在学校允许范围的两端是合法的（与 submissionFields 的 >= / <= 语义一致）
        #expect(bounds.validationMessage(start: date("2026-08-31 00:00:00"), end: date("2027-01-17 23:59:59")) == nil)
    }

    @Test("结束时间下界跟随开始时间；范围夹取不产生 lower > upper 的 Range")
    func rangesAreUsable()
    {
        let bounds = LeaveDateBounds(minimum: date("2026-08-31 00:00:00"), maximum: date("2027-01-17 23:59:59"))
        let start = date("2026-10-10 08:00:00")
        #expect(bounds.endRange(forStart: start).lowerBound == start)
        #expect(bounds.endRange(forStart: start).upperBound == bounds.maximum)
        #expect(bounds.endRange(forStart: date("2026-01-01 00:00:00")).lowerBound == bounds.minimum)
        #expect(bounds.endRange(forStart: date("2030-01-01 00:00:00")).lowerBound == bounds.maximum)
        #expect(bounds.startRange.lowerBound == bounds.minimum)

        let clamped = bounds.clamped(start: date("2026-01-01 00:00:00"), end: date("2030-01-01 00:00:00"))
        #expect(clamped.start == bounds.minimum)
        #expect(clamped.end == bounds.maximum)
    }

    @Test("学校表单加载后把越界日期夹回范围，并保留合法的内部时间")
    func modelClampsDatesWhenSchemaArrives()
    {
        let model = LeaveFormModel()
        model.startDate = date("2026-01-01 08:00:00")
        model.endDate = date("2030-01-01 08:00:00")
        model.apply(schema)

        #expect(model.startDate == date("2026-08-31 00:00:00"))
        #expect(model.endDate == date("2027-01-17 23:59:59"))
        #expect(model.dateValidationMessage == nil)

        // 合法区间原样保留
        model.startDate = date("2026-10-10 08:00:00")
        model.endDate = date("2026-10-11 08:00:00")
        model.apply(schema)
        #expect(model.startDate == date("2026-10-10 08:00:00"))
        #expect(model.endDate == date("2026-10-11 08:00:00"))
    }

    @Test("开始时间推到结束时间之后时，结束时间自动顺延，不再出现负天数")
    func movingStartDateKeepsEndAfterStart()
    {
        let model = LeaveFormModel()
        model.apply(schema)
        model.startDate = date("2026-12-10 08:00:00")
        model.endDate = date("2026-12-10 09:00:00")

        model.startDate = date("2026-12-11 08:00:00")
        #expect(model.endDate == date("2026-12-11 09:00:00"))
        #expect(model.dateValidationMessage == nil)
        #expect(model.daysText == "0.0 天")

        // 非法区间（手工构造）不给负天数
        model.endDate = date("2026-12-10 08:00:00")
        #expect(model.dateValidationMessage == "结束时间需晚于开始时间。")
        #expect(model.daysText == "—")
    }

    @Test("提交前逐项校验：类型 / 地址 / 详细地址 / 事由")
    func submissionValidationPointsToField()
    {
        let model = LeaveFormModel()
        model.apply(schema)
        model.startDate = date("2026-10-10 08:00:00")
        model.endDate = date("2026-10-11 08:00:00")

        #expect(model.validationMessage(schema: schema) == "请选择请假类型。")
        model.type = "2"
        #expect(model.validationMessage(schema: schema) == "请选择前往地址。")
        model.destinationCode = "city"
        #expect(model.validationMessage(schema: schema) == "请填写详细地址。")
        model.address = "武汉市洪山区 123 号"
        #expect(model.validationMessage(schema: schema) == "请填写请假事由。")
        model.reason = "家中有事"
        #expect(model.validationMessage(schema: schema) == nil)

        // 日期非法时优先指出日期问题
        model.endDate = model.startDate
        #expect(model.validationMessage(schema: schema) == "结束时间需晚于开始时间。")
    }

    @Test("draft 按分钟取整，与提交字段格式保持一致")
    func draftFloorsToMinute()
    {
        let model = LeaveFormModel()
        model.apply(schema)
        model.type = "2"
        model.startDate = Date(timeIntervalSince1970: 1_790_000_000.9)
        model.endDate = Date(timeIntervalSince1970: 1_790_086_400.9)
        model.destinationCode = "city"
        model.address = "地址"
        model.reason = "事由"

        let draft = model.draft
        #expect(draft.start.timeIntervalSince1970.truncatingRemainder(dividingBy: 60) == 0)
        #expect(draft.end.timeIntervalSince1970.truncatingRemainder(dividingBy: 60) == 0)
        #expect(draft.type == "2" && draft.destination == "city")
    }

    // MARK: - Helpers

    private var schema: LeaveFormSchema
    {
        LeaveFormSchema(
            defaults: ["xh": "2023123456"],
            requiredFields: [],
            leaveTypes: [LeaveOption(label: "事假", value: "2")],
            regions: [LeaveRegion(label: "湖北", value: "province", children: [
                LeaveRegion(label: "武汉", value: "city", children: []),
            ])],
            minimumDate: date("2026-08-31 00:00:00"),
            maximumDate: date("2027-01-17 23:59:59")
        )
    }

    private func date(_ text: String) -> Date
    {
        LeaveDateFormat.ruleDate(text, endOfDay: false)!
    }
}
