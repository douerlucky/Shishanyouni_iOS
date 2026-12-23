import Foundation

/// 请假时间可选范围与就地校验（LF-6）。
/// 语义与 `LeaveAPI.submissionFields` 一致：开始不能早于学校最小日期，结束不能晚于最大日期。
struct LeaveDateBounds: Equatable
{
    let minimum: Date
    let maximum: Date

    init(minimum: Date?, maximum: Date?)
    {
        let lower = minimum ?? .distantPast
        let upper = maximum ?? .distantFuture
        self.minimum = lower
        self.maximum = upper < lower ? lower : upper
    }

    var startRange: ClosedRange<Date> { minimum...maximum }

    /// 结束时间的下界跟随开始时间。
    func endRange(forStart start: Date) -> ClosedRange<Date>
    {
        let lower = min(max(start, minimum), maximum)
        return lower...maximum
    }

    func clamped(start: Date, end: Date) -> (start: Date, end: Date)
    {
        let s = min(max(start, minimum), maximum)
        let e = min(max(end, s), maximum)
        return (s, e)
    }

    func validationMessage(start: Date, end: Date) -> String?
    {
        if start < minimum
        {
            return "开始时间不能早于学校允许的最早时间（\(Self.text(minimum))）。"
        }
        if end <= start { return "结束时间需晚于开始时间。" }
        if end > maximum
        {
            return "结束时间不能晚于学校允许的最晚时间（\(Self.text(maximum))）。"
        }
        return nil
    }

    private static func text(_ date: Date) -> String
    {
        LeaveDateFormat.shortString(from: date)
    }
}

/// 请假表单字段与日期约束（LF-6 / LF-14）：把 7 个 @State 与日期规则收回一个可测模型。
@MainActor
final class LeaveFormModel: ObservableObject
{
    @Published var type = ""
    @Published var startDate = Date()
    {
        didSet
        {
            guard startDate != oldValue else { return }
            // 开始时间推后到结束时间之后时，把结束时间顺延一小时（不超过学校最大日期）。
            if endDate <= startDate
            {
                endDate = min(startDate.addingTimeInterval(3600), bounds.maximum)
            }
        }
    }
    @Published var endDate = Date().addingTimeInterval(86400)
    @Published var destinationCode = ""
    @Published var destinationName = ""
    @Published var address = ""
    @Published var reason = ""
    @Published private(set) var bounds = LeaveDateBounds(minimum: nil, maximum: nil)

    var daysText: String
    {
        guard dateValidationMessage == nil else { return "—" }
        return "\(LeaveDateFormat.days(from: startDate, to: endDate)) 天"
    }

    var dateValidationMessage: String?
    {
        bounds.validationMessage(start: startDate, end: endDate)
    }

    var draft: LeaveDraft
    {
        LeaveDraft(
            type: type,
            start: Self.floorToMinute(startDate),
            end: Self.floorToMinute(endDate),
            destination: destinationCode,
            address: address,
            reason: reason
        )
    }

    /// 学校表单加载后同步日期范围，并把越界的旧值夹回范围内。
    func apply(_ schema: LeaveFormSchema)
    {
        bounds = LeaveDateBounds(minimum: schema.minimumDate, maximum: schema.maximumDate)
        let clamped = bounds.clamped(start: startDate, end: endDate)
        startDate = clamped.start
        endDate = clamped.end
        if endDate <= startDate, startDate < bounds.maximum
        {
            endDate = min(startDate.addingTimeInterval(3600), bounds.maximum)
        }
    }

    /// 提交前逐项校验，尽量指出具体哪一项不对（LF-6），而不是笼统的 invalidDraft。
    func validationMessage(schema: LeaveFormSchema) -> String?
    {
        guard schema.leaveTypes.contains(where: { $0.value == type }) else { return "请选择请假类型。" }
        if let dateValidationMessage { return dateValidationMessage }
        guard !destinationCode.isEmpty else { return "请选择前往地址。" }
        if address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "请填写详细地址。" }
        if reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "请填写请假事由。" }
        return nil
    }

    func reset()
    {
        type = ""
        startDate = Date()
        endDate = Date().addingTimeInterval(86400)
        destinationCode = ""
        destinationName = ""
        address = ""
        reason = ""
        bounds = LeaveDateBounds(minimum: nil, maximum: nil)
    }

    /// 提交成功后「填写新的请假申请」只清掉已填内容，时间保留。
    func clearDetails()
    {
        type = ""
        destinationCode = ""
        destinationName = ""
        address = ""
        reason = ""
    }

    private static func floorToMinute(_ date: Date) -> Date
    {
        Date(timeIntervalSince1970: floor(date.timeIntervalSince1970 / 60) * 60)
    }
}
