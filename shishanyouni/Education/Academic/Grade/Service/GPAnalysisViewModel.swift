import Foundation

/// 学业页已经按学期分组。图表从早到晚展示，只统计勾选的校内课程。
struct GPAnalysisViewModel
{
    let overall: GradeStatistics
    let semesters: [(period: AcademicPeriod, stats: GradeStatistics)]
    let distribution: [ScoreDistItem]

    init(sections: [AcademicSection])
    {
        let grades = sections.flatMap(\.courseGrades)
        overall = GradeStatistics(grades)
        semesters = sections.reversed().compactMap { section in
            let courses = section.courseGrades
            guard !courses.isEmpty else { return nil }
            return (section.id, GradeStatistics(courses))
        }
        distribution = buildScoreDistribution(grades)
    }
}

struct ScoreDistItem
{
    let range: String
    let count: Int
}

/// 统计各分数区间的数字成绩数量，等级成绩不计入分布。
func buildScoreDistribution(_ grades: [Grade]) -> [ScoreDistItem]
{
    let ranges = ["90-100 (A)", "80-89 (B)", "70-79 (C)", "60-69 (D)", "<60 (F)"]
    var counts = Array(repeating: 0, count: ranges.count)

    for g in grades
    {
        guard let score = computeScore(from: g.cj) else { continue }
        let index: Int
        if score >= 90 { index = 0 }
        else if score >= 80 { index = 1 }
        else if score >= 70 { index = 2 }
        else if score >= 60 { index = 3 }
        else { index = 4 }
        counts[index] += 1
    }

    return zip(ranges, counts).map { ScoreDistItem(range: $0, count: $1) }
}
