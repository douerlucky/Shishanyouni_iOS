import Foundation

/// 统计各分数区间的数字成绩数量，等级成绩不计入分布。
func buildScoreDistribution(_ grades: [Grade]) -> [ScoreDistItem]
{
    let ranges = ["90-100 (A)", "80-89 (B)", "70-79 (C)", "60-69 (D)", "<60 (F)"]
    var counts = Array(repeating: 0, count: ranges.count)

    for g in grades
    {
        guard let score = Double(g.cj) else { continue }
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
