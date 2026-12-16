import Foundation

struct LeaveOption: Identifiable, Equatable
{
    let label: String
    let value: String
    var id: String { value }
}

struct LeaveRegion: Identifiable, Equatable
{
    let label: String
    let value: String
    let children: [LeaveRegion]
    var id: String { value }

    func path(to code: String, prefix: [String] = []) -> [String]?
    {
        let current = prefix + [label]
        if value == code { return current }
        for child in children
        {
            if let path = child.path(to: code, prefix: current) { return path }
        }
        return nil
    }
}

struct LeaveFormSchema
{
    let defaults: [String: String]
    let requiredFields: Set<String>
    let leaveTypes: [LeaveOption]
    let regions: [LeaveRegion]
    let minimumDate: Date?
    let maximumDate: Date?
}

struct LeaveDraft
{
    let type: String
    let start: Date
    let end: Date
    let destination: String
    let address: String
    let reason: String
}

struct LeaveRecord: Identifiable
{
    let id: String
    let instanceID: String
    let flowStatus: String
    let statusText: String
    let createdAt: String
    let endedAt: String
    let name: String
}

struct LeaveDetail
{
    let type: String
    let time: String
    let days: String
    let validDays: String
    let destination: String
    let address: String
    let reason: String
}

enum LeaveDateFormat
{
    static let schoolTimeZone = TimeZone(identifier: "Asia/Shanghai")!

    static func string(from date: Date) -> String
    {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = schoolTimeZone
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.string(from: date)
    }

    static func ruleDate(_ value: String, endOfDay: Bool) -> Date?
    {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = schoolTimeZone
        formatter.isLenient = false
        formatter.dateFormat = value.count > 10 ? "yyyy-MM-dd HH:mm:ss" : "yyyy-MM-dd"
        guard let date = formatter.date(from: value) else { return nil }
        guard endOfDay && value.count == 10 else { return date }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = schoolTimeZone
        return calendar.date(byAdding: DateComponents(day: 1, second: -1), to: date)
    }

    static func days(from start: Date, to end: Date) -> String
    {
        let days = (end.timeIntervalSince(start) / 86400 * 10).rounded() / 10
        return String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), days)
    }
}
