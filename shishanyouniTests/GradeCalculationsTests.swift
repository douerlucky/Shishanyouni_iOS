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
}
