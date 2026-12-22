import Foundation

/// 课表模块内部使用的学期键：学年起始年份 + 第一/第二学期。
///
/// 只用于课表的当前学期、历史浏览和候选学期计算；学业模块仍按约定自行保存 year/term。
struct CurriculumSemester: Codable, Hashable, Comparable, Identifiable
{
    let year: Int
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

        guard parts.count > 1, let code = parts.last,
              let localTerm = SchoolDirectAPI.localTerm(from: code),
              let term = Int(localTerm) else { return nil }
        self.init(validatingYear: year, term: term)
    }

    /// 课表与学业共用在校学期的日期规则。
    static func inferred(on date: Date, calendar: Calendar = .school) -> CurriculumSemester
    {
        let current = StudyPeriod.currentSemester(on: date, calendar: calendar)
        return CurriculumSemester(year: current.year, term: current.term)
    }

    var storageString: String { "\(year)-\(term)" }

    var title: String { "\(year)-\(year + 1) \(term == 1 ? "第一学期" : "第二学期")" }

    var shortTitle: String { StudyPeriod.shortSemesterTitle(year: year, term: term) }

    static func < (lhs: CurriculumSemester, rhs: CurriculumSemester) -> Bool
    {
        if lhs.year != rhs.year { return lhs.year < rhs.year }
        return lhs.term < rhs.term
    }

    /// 只列出学制内已开放的学期，按时间顺序供导入使用，菜单按相反次序展示。
    static func candidates(in period: StudyPeriod) -> [CurriculumSemester]
    {
        period.years.flatMap { year in
            period.terms(in: year).map { CurriculumSemester(year: year, term: $0) }
        }
    }
}
