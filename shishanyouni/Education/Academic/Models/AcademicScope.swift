import Foundation

/// 学业统计（GPA 分析、成绩单长图）的统计范围。
/// 学期筛选决定统计范围；列表搜索词只影响展示，不改变统计口径。
struct AcademicScope: Equatable
{
    let period: AcademicPeriod?

    init(period: AcademicPeriod? = nil)
    {
        self.period = period
    }

    var title: String { period?.title ?? "全部学期" }

    /// 分析页和长图共用的范围说明，例如「统计范围：25–26 二」。
    var caption: String { "统计范围：\(title)" }

    /// 只按学期筛选取数，不应用列表搜索词。
    func sections(in academic: Academic, kind: AcademicQueryKind) -> [AcademicSection]
    {
        academic.sections(for: kind, year: period?.year, term: period?.term)
    }
}
