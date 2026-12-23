import SwiftUI

extension Grade
{
    /// 优先采用学校给出的绩点，缺失时才按总评换算。
    var gpa: Double { gradePoint ?? computeGPA(from: cj) }
}

/// 总览、成绩单和分析使用同一套统计口径。传入的成绩已经排除未勾选课程及校外考试。
struct GradeStatistics
{
    let courseCount: Int
    let totalCredits: Double
    let gpa: Double
    let averageScore: Double?
    let weightedScore: Double?

    init(_ grades: [Grade])
    {
        var credits = 0.0
        var gradePoints = 0.0
        var scoreSum = 0.0
        var scoreCount = 0
        var scoreCredits = 0.0
        var weightedSum = 0.0

        for grade in grades
        {
            let credit = Double(grade.xf) ?? 0
            credits += credit
            gradePoints += grade.gpa * credit
            // 等级成绩有绩点，但不参与两种百分制平均分。
            guard let score = computeScore(from: grade.cj) else { continue }
            scoreSum += score
            scoreCount += 1
            scoreCredits += credit
            weightedSum += score * credit
        }

        courseCount = grades.count
        totalCredits = credits
        gpa = credits > 0 ? gradePoints / credits : 0
        averageScore = scoreCount > 0 ? scoreSum / Double(scoreCount) : nil
        weightedScore = scoreCredits > 0 ? weightedSum / scoreCredits : nil
    }
}

extension GradeStatistics
{
    /// 只有存在可计入的学分时 GPA 才有意义；没有时 UI 应显示「—」/空态而非会被误读的 0.00。
    var hasGPA: Bool { totalCredits > 0 }

    /// 总成绩卡与 GPA 分析共用的绩点文案。
    var gpaText: String { hasGPA ? String(format: "%.2f", gpa) : "—" }

    /// 汇总卡显示「已计入 N / 共 M 门」。
    func includedCourseText(total: Int) -> String
    {
        "\(courseCount) / \(max(total, courseCount)) 门"
    }

    /// 无法显示 GPA 时的空态标题；可以显示时为 nil。
    var gpaEmptyTitle: String?
    {
        guard !hasGPA else { return nil }
        return courseCount == 0 ? "尚未勾选计入 GPA 的课程" : "已计入课程的学分为 0，无法计算 GPA"
    }
}

/// 将数字或等级成绩转换为展示用绩点。
func computeGPA(from scoreStr: String) -> Double
{
    if let score = Double(scoreStr)
    {
        if score >= 90 { return 4.00 }
        if score >= 85 { return 3.70 }
        if score >= 82 { return 3.30 }
        if score >= 78 { return 3.00 }
        if score >= 75 { return 2.70 }
        if score >= 72 { return 2.30 }
        if score >= 68 { return 2.00 }
        if score >= 64 { return 1.50 }
        if score >= 60 { return 1.00 }
        return 0.00
    }
    // 非数字等级（优秀/良好/合格/通过 等）
    switch scoreStr
    {
    case "优秀":       return 4.00
    case "良好":       return 3.00
    case "中等":       return 2.00
    case "合格", "通过": return 1.00
    default:          return 0.00
    }
}

/// 将数字成绩转换为分数；非数字成绩返回 nil。
func computeScore(from scoreStr: String) -> Double?
{
    Double(scoreStr)
}

/// 根据绩点返回主题色
func gpaColor(_ gpa: Double) -> Color
{
    if gpa >= 4.00 { return .green }
    if gpa >= 3.00 { return .blue }
    if gpa >= 1.00 { return .orange }
    return .red
}

/// 根据汇总绩点选择展示颜色。
func summaryGpaColor(_ gpa: Double) -> Color
{
    if gpa >= 3.70 { return .green }
    if gpa >= 3.30 { return .blue }
    if gpa >= 2.70 { return .orange }
    return .red
}
