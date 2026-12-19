import Foundation

/// 课表模块内部使用的学期键：学年起始年份 + 第一/第二学期。
///
/// 只用于课表的当前学期、历史浏览和候选学期计算；学业模块仍按约定自行保存 year/term。
struct CurriculumSemester: Codable, Hashable, Comparable, Identifiable
{
    let year: Int
    /// 1 为上学期，2 为下学期。
    let term: Int

    var id: String { storageString }

    init(year: Int, term: Int)
    {
        self.year = year
        self.term = term
    }

    /// 在存储、切换或导入边界使用：学期只能是 1 或 2。
    init?(validatingYear year: Int, term: Int)
    {
        guard (1900 ... 2100).contains(year), (1 ... 2).contains(term) else { return nil }
        self.init(year: year, term: term)
    }

    var isValid: Bool
    {
        (1 ... 2).contains(term) && (1900 ... 2100).contains(year)
    }

    /// 从本地存储字符串（如 `2025-1`）恢复。
    init?(storageString: String)
    {
        let parts = storageString.split(separator: "-")
        guard parts.count == 2,
              let year = Int(parts[0]),
              let term = Int(parts[1])
        else { return nil }
        self.init(year: year, term: term)
    }

    /// 兼容旧版课表课程里保存的来源学期值。
    ///
    /// 狮山有你使用 `1 / 2`，学校直连使用 `3 / 12`。
    init?(legacyTerm raw: String?)
    {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else { return nil }
        let parts = raw.split(separator: "-").map(String.init)
        guard let first = parts.first, let year = Int(first) else { return nil }

        let code = parts.count > 1 ? parts[parts.count - 1] : ""
        let term: Int
        switch code
        {
        case "1", "3":
            term = 1
        case "2", "12":
            term = 2
        default:
            return nil
        }
        guard (1900 ... 2100).contains(year) else { return nil }
        self.init(year: year, term: term)
    }

    /// 按日期推算当前学期：9 月至次年 1 月为第一学期，2 月至 8 月为第二学期。
    static func inferred(on date: Date, calendar: Calendar = .current) -> CurriculumSemester
    {
        let year = calendar.component(.year, from: date)
        let month = calendar.component(.month, from: date)
        return CurriculumSemester(
            year: month >= 9 ? year : year - 1,
            term: month >= 9 || month == 1 ? 1 : 2
        )
    }

    var storageString: String { "\(year)-\(term)" }

    var academicYearTitle: String { "\(year)-\(year + 1)" }

    var termTitle: String { term == 1 ? "第一学期" : "第二学期" }

    var title: String { "\(academicYearTitle) \(termTitle)" }

    /// Widget 顶部使用的紧凑标题，例如 `25-26上`。
    var shortTitle: String
    {
        let start = String(format: "%02d", abs(year) % 100)
        let end = String(format: "%02d", abs(year + 1) % 100)
        return "\(start)-\(end)\(term == 1 ? "上" : "下")"
    }

    static func < (lhs: CurriculumSemester, rhs: CurriculumSemester) -> Bool
    {
        if lhs.year != rhs.year { return lhs.year < rhs.year }
        return lhs.term < rhs.term
    }

    /// 以当前学年为中心，往前两个学年、往后两个学年，共 5 个学年。
    static func nearbyYears(around year: Int) -> [Int]
    {
        Array((year - 2) ... (year + 2))
    }

    /// 以当前学年为中心的前后各两个学年，共 10 个学期。
    static func nearbyCandidates(around year: Int) -> [CurriculumSemester]
    {
        nearbyYears(around: year).flatMap
        {
            [CurriculumSemester(year: $0, term: 1), CurriculumSemester(year: $0, term: 2)]
        }
    }

    /// 从入学学年起连续 5 个学年，确保当前学年也在候选内（用于“入学起 5 年”导入计划）。
    static func candidateYears(
        enrollmentYear: Int?,
        on date: Date = Date(),
        calendar: Calendar = .current
    ) -> [Int]
    {
        let currentYear = inferred(on: date, calendar: calendar).year
        let start = enrollmentYear.flatMap
        {
            (1990 ... 2100).contains($0) ? $0 : nil
        } ?? (currentYear - 4)

        var years = Array(start ... (start + 4))
        if !years.contains(currentYear) { years.append(currentYear) }
        return years.sorted()
    }

    /// 入学起 5 年对应的 10 个学期（用于批量导入）；界面选择器使用 `nearbyCandidates`。
    static func candidates(
        enrollmentYear: Int?,
        on date: Date = Date(),
        calendar: Calendar = .current
    ) -> [CurriculumSemester]
    {
        candidateYears(enrollmentYear: enrollmentYear, on: date, calendar: calendar)
            .flatMap { [CurriculumSemester(year: $0, term: 1), CurriculumSemester(year: $0, term: 2)] }
    }

    /// 从入学学年起连续 5 年，共 10 个学期；无法确定入学年时按当前学年向前推 5 年。
    static func fiveYearPlan(
        enrollmentYear: Int?,
        on date: Date = Date(),
        calendar: Calendar = .current
    ) -> [CurriculumSemester]
    {
        let years: [Int]
        if let enrollmentYear, (1990 ... 2100).contains(enrollmentYear)
        {
            years = Array(enrollmentYear ... (enrollmentYear + 4))
        }
        else
        {
            years = candidateYears(enrollmentYear: nil, on: date, calendar: calendar)
        }
        return years.flatMap { [CurriculumSemester(year: $0, term: 1), CurriculumSemester(year: $0, term: 2)] }
    }
}
