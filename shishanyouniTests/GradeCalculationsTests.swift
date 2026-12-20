import Foundation
import Testing
@testable import shishanyouni

struct GradeCalculationsTests
{
    @Test("成绩分布保持区间顺序、边界和等级成绩处理")
    func scoreDistribution() throws
    {
        let grades = try ["90", "89", "80", "79", "70", "69", "60", "59", "优秀"].enumerated().map { index, score in
            let json: [String: String] = [
                "jxb_id": "class-\(index)", "kcmc": "测试课程", "xf": "1", "cj": score, "jd": "0"
            ]
            return try JSONDecoder().decode(Grade.self, from: JSONSerialization.data(withJSONObject: json))
        }

        let distribution = buildScoreDistribution(grades)
        #expect(distribution.map(\.range) == ["90-100 (A)", "80-89 (B)", "70-79 (C)", "60-69 (D)", "<60 (F)"])
        #expect(distribution.map(\.count) == [1, 2, 2, 2, 1])
        #expect(buildScoreDistribution([]).map(\.count) == [0, 0, 0, 0, 0])
    }

    @Test("绩点和数字成绩处理等级与边界")
    func gradeValues()
    {
        #expect(computeGPA(from: "90") == 4.0)
        #expect(computeGPA(from: "59") == 0.0)
        #expect(computeGPA(from: "优秀") == 4.0)
        #expect(computeGPA(from: "通过") == 1.0)
        #expect(computeScore(from: "85.5") == 85.5)
        #expect(computeScore(from: "优秀") == nil)
    }

    @Test("汇总与分析共用同一绩点计算，等级成绩只参与绩点，不混进数字平均分")
    func sharedStatistics() throws
    {
        let json = """
        [
          {"kcmc":"课程 A","cj":"90","xf":"3","jd":"3.5"},
          {"kcmc":"课程 B","cj":"70","xf":"1","jd":""},
          {"kcmc":"课程 C","cj":"优秀","xf":"2","jd":""}
        ]
        """
        let grades = try JSONDecoder().decode([Grade].self, from: Data(json.utf8))
        let stats = GradeStatistics(grades)
        #expect(stats.courseCount == 3 && stats.totalCredits == 6)
        let expectedGPA = (3.5 * 3 + 2 * 1 + 4 * 2) / 6
        #expect(stats.gpa == expectedGPA)
        #expect(stats.averageScore == 80)
        #expect(stats.weightedScore == 85)
        let onlyLetter = GradeStatistics([grades[2]])
        #expect(onlyLetter.gpa == 4 && onlyLetter.averageScore == nil && onlyLetter.weightedScore == nil)
        let empty = GradeStatistics([])
        #expect(empty.gpa == 0 && empty.totalCredits == 0 && empty.averageScore == nil && empty.weightedScore == nil)
    }
}
