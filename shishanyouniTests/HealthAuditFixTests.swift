import Foundation
import Testing
@testable import shishanyouni

// MARK: - AC-1 官方《国家学生体质健康标准（2014年修订）》大学生评分表（测试侧独立抄录）
// 来源：https://ytxy.sicau.edu.cn/info/1042/5509.htm 表2（男生）/ 表3（女生）。
// 只用于和 ProjectStandard.allSeries 对照：两边任何一侧改错，这组测试都会失败。

private struct OfficialSeries
{
    let gender: String
    let band: ProjectStandard.GradeBand
    let project: String
    let direction: ProjectStandard.Direction
    let rows: [(Double, Double)]
}

private let officialSeries: [OfficialSeries] = [
    OfficialSeries(gender: "男", band: .lower, project: "肺活量", direction: .higherIsBetter, rows: [
        (100, 5040), (95, 4920), (90, 4800), (85, 4550), (80, 4300),
        (78, 4180), (76, 4060), (74, 3940), (72, 3820), (70, 3700),
        (68, 3580), (66, 3460), (64, 3340), (62, 3220), (60, 3100),
        (50, 2940), (40, 2780), (30, 2620), (20, 2460), (10, 2300),
    ]),
    OfficialSeries(gender: "男", band: .lower, project: "50米跑", direction: .lowerIsBetter, rows: [
        (100, 6.7), (95, 6.8), (90, 6.9), (85, 7), (80, 7.1),
        (78, 7.3), (76, 7.5), (74, 7.7), (72, 7.9), (70, 8.1),
        (68, 8.3), (66, 8.5), (64, 8.7), (62, 8.9), (60, 9.1),
        (50, 9.3), (40, 9.5), (30, 9.7), (20, 9.9), (10, 10.1),
    ]),
    OfficialSeries(gender: "男", band: .lower, project: "坐位体前屈", direction: .higherIsBetter, rows: [
        (100, 24.9), (95, 23.1), (90, 21.3), (85, 19.5), (80, 17.7),
        (78, 16.3), (76, 14.9), (74, 13.5), (72, 12.1), (70, 10.7),
        (68, 9.3), (66, 7.9), (64, 6.5), (62, 5.1), (60, 3.7),
        (50, 2.7), (40, 1.7), (30, 0.7), (20, -0.3), (10, -1.3),
    ]),
    OfficialSeries(gender: "男", band: .lower, project: "立定跳远", direction: .higherIsBetter, rows: [
        (100, 273), (95, 268), (90, 263), (85, 256), (80, 248),
        (78, 244), (76, 240), (74, 236), (72, 232), (70, 228),
        (68, 224), (66, 220), (64, 216), (62, 212), (60, 208),
        (50, 203), (40, 198), (30, 193), (20, 188), (10, 183),
    ]),
    OfficialSeries(gender: "男", band: .lower, project: "引体向上", direction: .higherIsBetter, rows: [
        (100, 19), (95, 18), (90, 17), (85, 16), (80, 15),
        (76, 14), (72, 13), (68, 12), (64, 11), (60, 10),
        (50, 9), (40, 8), (30, 7), (20, 6), (10, 5),
    ]),
    OfficialSeries(gender: "男", band: .lower, project: "1000米跑", direction: .lowerIsBetter, rows: [
        (100, 197), (95, 202), (90, 207), (85, 214), (80, 222),
        (78, 227), (76, 232), (74, 237), (72, 242), (70, 247),
        (68, 252), (66, 257), (64, 262), (62, 267), (60, 272),
        (50, 292), (40, 312), (30, 332), (20, 352), (10, 372),
    ]),
    OfficialSeries(gender: "男", band: .upper, project: "肺活量", direction: .higherIsBetter, rows: [
        (100, 5140), (95, 5020), (90, 4900), (85, 4650), (80, 4400),
        (78, 4280), (76, 4160), (74, 4040), (72, 3920), (70, 3800),
        (68, 3680), (66, 3560), (64, 3440), (62, 3320), (60, 3200),
        (50, 3030), (40, 2860), (30, 2690), (20, 2520), (10, 2350),
    ]),
    OfficialSeries(gender: "男", band: .upper, project: "50米跑", direction: .lowerIsBetter, rows: [
        (100, 6.6), (95, 6.7), (90, 6.8), (85, 6.9), (80, 7),
        (78, 7.2), (76, 7.4), (74, 7.6), (72, 7.8), (70, 8),
        (68, 8.2), (66, 8.4), (64, 8.6), (62, 8.8), (60, 9),
        (50, 9.2), (40, 9.4), (30, 9.6), (20, 9.8), (10, 10),
    ]),
    OfficialSeries(gender: "男", band: .upper, project: "坐位体前屈", direction: .higherIsBetter, rows: [
        (100, 25.1), (95, 23.3), (90, 21.5), (85, 19.9), (80, 18.2),
        (78, 16.8), (76, 15.4), (74, 14), (72, 12.6), (70, 11.2),
        (68, 9.8), (66, 8.4), (64, 7), (62, 5.6), (60, 4.2),
        (50, 3.2), (40, 2.2), (30, 1.2), (20, 0.2), (10, -0.8),
    ]),
    OfficialSeries(gender: "男", band: .upper, project: "立定跳远", direction: .higherIsBetter, rows: [
        (100, 275), (95, 270), (90, 265), (85, 258), (80, 250),
        (78, 246), (76, 242), (74, 238), (72, 234), (70, 230),
        (68, 226), (66, 222), (64, 218), (62, 214), (60, 210),
        (50, 205), (40, 200), (30, 195), (20, 190), (10, 185),
    ]),
    OfficialSeries(gender: "男", band: .upper, project: "引体向上", direction: .higherIsBetter, rows: [
        (100, 20), (95, 19), (90, 18), (85, 17), (80, 16),
        (76, 15), (72, 14), (68, 13), (64, 12), (60, 11),
        (50, 10), (40, 9), (30, 8), (20, 7), (10, 6),
    ]),
    OfficialSeries(gender: "男", band: .upper, project: "1000米跑", direction: .lowerIsBetter, rows: [
        (100, 195), (95, 200), (90, 205), (85, 212), (80, 220),
        (78, 225), (76, 230), (74, 235), (72, 240), (70, 245),
        (68, 250), (66, 255), (64, 260), (62, 265), (60, 270),
        (50, 290), (40, 310), (30, 330), (20, 350), (10, 370),
    ]),
    OfficialSeries(gender: "女", band: .lower, project: "肺活量", direction: .higherIsBetter, rows: [
        (100, 3400), (95, 3350), (90, 3300), (85, 3150), (80, 3000),
        (78, 2900), (76, 2800), (74, 2700), (72, 2600), (70, 2500),
        (68, 2400), (66, 2300), (64, 2200), (62, 2100), (60, 2000),
        (50, 1960), (40, 1920), (30, 1880), (20, 1840), (10, 1800),
    ]),
    OfficialSeries(gender: "女", band: .lower, project: "50米跑", direction: .lowerIsBetter, rows: [
        (100, 7.5), (95, 7.6), (90, 7.7), (85, 8), (80, 8.3),
        (78, 8.5), (76, 8.7), (74, 8.9), (72, 9.1), (70, 9.3),
        (68, 9.5), (66, 9.7), (64, 9.9), (62, 10.1), (60, 10.3),
        (50, 10.5), (40, 10.7), (30, 10.9), (20, 11.1), (10, 11.3),
    ]),
    OfficialSeries(gender: "女", band: .lower, project: "坐位体前屈", direction: .higherIsBetter, rows: [
        (100, 25.8), (95, 24), (90, 22.2), (85, 20.6), (80, 19),
        (78, 17.7), (76, 16.4), (74, 15.1), (72, 13.8), (70, 12.5),
        (68, 11.2), (66, 9.9), (64, 8.6), (62, 7.3), (60, 6),
        (50, 5.2), (40, 4.4), (30, 3.6), (20, 2.8), (10, 2),
    ]),
    OfficialSeries(gender: "女", band: .lower, project: "立定跳远", direction: .higherIsBetter, rows: [
        (100, 207), (95, 201), (90, 195), (85, 188), (80, 181),
        (78, 178), (76, 175), (74, 172), (72, 169), (70, 166),
        (68, 163), (66, 160), (64, 157), (62, 154), (60, 151),
        (50, 146), (40, 141), (30, 136), (20, 131), (10, 126),
    ]),
    OfficialSeries(gender: "女", band: .lower, project: "仰卧起坐", direction: .higherIsBetter, rows: [
        (100, 56), (95, 54), (90, 52), (85, 49), (80, 46),
        (78, 44), (76, 42), (74, 40), (72, 38), (70, 36),
        (68, 34), (66, 32), (64, 30), (62, 28), (60, 26),
        (50, 24), (40, 22), (30, 20), (20, 18), (10, 16),
    ]),
    OfficialSeries(gender: "女", band: .lower, project: "800米跑", direction: .lowerIsBetter, rows: [
        (100, 198), (95, 204), (90, 210), (85, 217), (80, 224),
        (78, 229), (76, 234), (74, 239), (72, 244), (70, 249),
        (68, 254), (66, 259), (64, 264), (62, 269), (60, 274),
        (50, 284), (40, 294), (30, 304), (20, 314), (10, 324),
    ]),
    OfficialSeries(gender: "女", band: .upper, project: "肺活量", direction: .higherIsBetter, rows: [
        (100, 3450), (95, 3400), (90, 3350), (85, 3200), (80, 3050),
        (78, 2950), (76, 2850), (74, 2750), (72, 2650), (70, 2550),
        (68, 2450), (66, 2350), (64, 2250), (62, 2150), (60, 2050),
        (50, 2010), (40, 1970), (30, 1930), (20, 1890), (10, 1850),
    ]),
    OfficialSeries(gender: "女", band: .upper, project: "50米跑", direction: .lowerIsBetter, rows: [
        (100, 7.4), (95, 7.5), (90, 7.6), (85, 7.9), (80, 8.2),
        (78, 8.4), (76, 8.6), (74, 8.8), (72, 9), (70, 9.2),
        (68, 9.4), (66, 9.6), (64, 9.8), (62, 10), (60, 10.2),
        (50, 10.4), (40, 10.6), (30, 10.8), (20, 11), (10, 11.2),
    ]),
    OfficialSeries(gender: "女", band: .upper, project: "坐位体前屈", direction: .higherIsBetter, rows: [
        (100, 26.3), (95, 24.4), (90, 22.4), (85, 21), (80, 19.5),
        (78, 18.2), (76, 16.9), (74, 15.6), (72, 14.3), (70, 13),
        (68, 11.7), (66, 10.4), (64, 9.1), (62, 7.8), (60, 6.5),
        (50, 5.7), (40, 4.9), (30, 4.1), (20, 3.3), (10, 2.5),
    ]),
    OfficialSeries(gender: "女", band: .upper, project: "立定跳远", direction: .higherIsBetter, rows: [
        (100, 208), (95, 202), (90, 196), (85, 189), (80, 182),
        (78, 179), (76, 176), (74, 173), (72, 170), (70, 167),
        (68, 164), (66, 161), (64, 158), (62, 155), (60, 152),
        (50, 147), (40, 142), (30, 137), (20, 132), (10, 127),
    ]),
    OfficialSeries(gender: "女", band: .upper, project: "仰卧起坐", direction: .higherIsBetter, rows: [
        (100, 57), (95, 55), (90, 53), (85, 50), (80, 47),
        (78, 45), (76, 43), (74, 41), (72, 39), (70, 37),
        (68, 35), (66, 33), (64, 31), (62, 29), (60, 27),
        (50, 25), (40, 23), (30, 21), (20, 19), (10, 17),
    ]),
    OfficialSeries(gender: "女", band: .upper, project: "800米跑", direction: .lowerIsBetter, rows: [
        (100, 196), (95, 202), (90, 208), (85, 215), (80, 222),
        (78, 227), (76, 232), (74, 237), (72, 242), (70, 247),
        (68, 252), (66, 257), (64, 262), (62, 267), (60, 272),
        (50, 282), (40, 292), (30, 302), (20, 312), (10, 322),
    ]),
]

struct HealthAuditFixTests
{
    private let calendar = Calendar.school

    private func date(_ day: Int, _ hour: Int = 0, _ minute: Int = 0, month: Int = 9, year: Int = 2026) -> Date
    {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    // MARK: - AC-1 体测评分标准（P0）

    @Test("AC-1 官方 2014 大学生评分表 24 张逐项对照：阈值 + 全部边界")
    func officialThresholdTablesMatch()
    {
        #expect(officialSeries.count == 24)
        #expect(Set(officialSeries.map { "\($0.gender)|\($0.band.rawValue)|\($0.project)" }).count == 24)
        #expect(ProjectStandard.allSeries.count == 24)

        for expected in officialSeries
        {
            let gradeLevel = expected.band == .lower ? "大一" : "大三"
            guard let series = ProjectStandard.series(for: expected.project, gender: expected.gender, gradeLevel: gradeLevel) else
            {
                Issue.record("缺少评分表: \(expected.gender) \(expected.band.rawValue) \(expected.project)")
                continue
            }

            #expect(series.band == expected.band)
            #expect(series.direction == expected.direction)
            #expect(series.thresholds.map { $0.score } == expected.rows.map { $0.0 })
            #expect(series.thresholds.map { $0.value } == expected.rows.map { $0.1 })

            for (index, row) in expected.rows.enumerated()
            {
                let (score, _) = ProjectStandard.score(
                    for: expected.project, value: row.1, gender: expected.gender, gradeLevel: gradeLevel
                )
                #expect(score == row.0)

                let nextScore = index + 1 < expected.rows.count ? expected.rows[index + 1].0 : 0
                let justShort = expected.direction == .higherIsBetter ? row.1 - 0.01 : row.1 + 0.01
                let (shortScore, _) = ProjectStandard.score(
                    for: expected.project, value: justShort, gender: expected.gender, gradeLevel: gradeLevel
                )
                #expect(shortScore == nextScore)
            }
        }
    }

    @Test("AC-1 原 8 张错表关键边界回归（男 1000m/50m/坐位体前屈，女坐位体前屈/800m）")
    func formerWrongTablesNowMatchOfficial()
    {
        // 男 1000m 大一大二：官方 100 分 197s（旧代码 207s，20 档错 19 档）
        #expect(ProjectStandard.score(for: "1000米跑", value: 197, gender: "男", gradeLevel: "大一").0 == 100)
        #expect(ProjectStandard.score(for: "1000米跑", value: 207, gender: "男", gradeLevel: "大一").0 == 90)
        #expect(ProjectStandard.score(for: "1000米跑", value: 372, gender: "男", gradeLevel: "大二").0 == 10)
        #expect(ProjectStandard.score(for: "1000米跑", value: 373, gender: "男", gradeLevel: "大二").0 == 0)

        // 男 1000m 大三大四：官方 100 分 195s（旧 210s）
        #expect(ProjectStandard.score(for: "1000米跑", value: 195, gender: "男", gradeLevel: "大三").0 == 100)
        #expect(ProjectStandard.score(for: "1000米跑", value: 196, gender: "男", gradeLevel: "大四").0 == 95)

        // 男 50m 大一大二：85 分档官方 7.0（旧 7.1）；大三大四 85 分档 6.9（旧 7.0）
        #expect(ProjectStandard.score(for: "50米跑", value: 7.0, gender: "男", gradeLevel: "大一").0 == 85)
        #expect(ProjectStandard.score(for: "50米跑", value: 7.1, gender: "男", gradeLevel: "大二").0 == 80)
        #expect(ProjectStandard.score(for: "50米跑", value: 6.9, gender: "男", gradeLevel: "大三").0 == 85)

        // 男 坐位体前屈 大三大四：前四档官方 25.1 / 23.3 / 21.5 / 19.9
        #expect(ProjectStandard.score(for: "坐位体前屈", value: 25.1, gender: "男", gradeLevel: "大三").0 == 100)
        #expect(ProjectStandard.score(for: "坐位体前屈", value: 23.3, gender: "男", gradeLevel: "大四").0 == 95)
        #expect(ProjectStandard.score(for: "坐位体前屈", value: 21.5, gender: "男", gradeLevel: "大三").0 == 90)
        #expect(ProjectStandard.score(for: "坐位体前屈", value: 19.9, gender: "男", gradeLevel: "大四").0 == 85)

        // 女 坐位体前屈（大一大二 25.8 起；大三大四 26.3 起）
        #expect(ProjectStandard.score(for: "坐位体前屈", value: 25.8, gender: "女", gradeLevel: "大一").0 == 100)
        #expect(ProjectStandard.score(for: "坐位体前屈", value: 24.0, gender: "女", gradeLevel: "大二").0 == 95)
        #expect(ProjectStandard.score(for: "坐位体前屈", value: 22.2, gender: "女", gradeLevel: "大一").0 == 90)
        #expect(ProjectStandard.score(for: "坐位体前屈", value: 26.3, gender: "女", gradeLevel: "大三").0 == 100)
        #expect(ProjectStandard.score(for: "坐位体前屈", value: 21.0, gender: "女", gradeLevel: "大四").0 == 85)

        // 女 800m 大三大四：官方 100 分 196s（旧 200s）
        #expect(ProjectStandard.score(for: "800米跑", value: 196, gender: "女", gradeLevel: "大三").0 == 100)
        #expect(ProjectStandard.score(for: "800米跑", value: 322, gender: "女", gradeLevel: "大四").0 == 10)
        #expect(ProjectStandard.score(for: "800米跑", value: 323, gender: "女", gradeLevel: "大四").0 == 0)
        #expect(ProjectStandard.score(for: "800米跑", value: 198, gender: "女", gradeLevel: "大一").0 == 100)
    }

    @Test("AC-1 年级组映射 / 等级阈值 / 未知项目不静默给分")
    func gradeBandAndGrades()
    {
        #expect(ProjectStandard.gradeBand(for: "大一") == .lower)
        #expect(ProjectStandard.gradeBand(for: "大二") == .lower)
        #expect(ProjectStandard.gradeBand(for: "大三") == .upper)
        #expect(ProjectStandard.gradeBand(for: "大四") == .upper)
        #expect(ProjectStandard.gradeBand(for: "大五") == .upper)

        #expect(ProjectStandard.getGrade(from: 100) == "优秀")
        #expect(ProjectStandard.getGrade(from: 90) == "优秀")
        #expect(ProjectStandard.getGrade(from: 89.9) == "良好")
        #expect(ProjectStandard.getGrade(from: 80) == "良好")
        #expect(ProjectStandard.getGrade(from: 79.9) == "及格")
        #expect(ProjectStandard.getGrade(from: 60) == "及格")
        #expect(ProjectStandard.getGrade(from: 59.9) == "不及格")

        // 引体向上官方 78/74/70/66/62 档为空，无独立门槛：14 次 = 76 分。
        #expect(ProjectStandard.score(for: "引体向上", value: 14, gender: "男", gradeLevel: "大一").0 == 76)
        #expect(ProjectStandard.score(for: "引体向上", value: 13, gender: "男", gradeLevel: "大一").0 == 72)
        #expect(ProjectStandard.series(for: "引体向上", gender: "男", gradeLevel: "大一")?.thresholds.count == 15)

        let unknown = ProjectStandard.score(for: "未知项目", value: 999, gender: "男", gradeLevel: "大一")
        #expect(unknown.0 == 0)
        #expect(unknown.1 == "不及格")
        #expect(ProjectStandard.score(for: "1000米跑", value: 200, gender: "未选择", gradeLevel: "大一").0 == 0)
    }

    // MARK: - AC-2 必填项齐全才结算

    @Test("AC-2 按性别列 7 个必填项：BMI + 6 单项，权重合计 100%")
    func requiredProjectsBeforeTotalScore()
    {
        #expect(PhysicalTestCalculatorRules.requiredProjects(for: "未选择").isEmpty)
        #expect(PhysicalTestCalculatorRules.requiredProjects(for: "男").count == 7)
        #expect(PhysicalTestCalculatorRules.requiredProjects(for: "女").count == 7)
        #expect(PhysicalTestCalculatorRules.requiredProjects(for: "男").contains("1000米跑"))
        #expect(PhysicalTestCalculatorRules.requiredProjects(for: "男").contains("800米跑") == false)
        #expect(PhysicalTestCalculatorRules.requiredProjects(for: "女").contains("800米跑"))
        #expect(PhysicalTestCalculatorRules.requiredProjects(for: "女").contains("引体向上") == false)

        for gender in ["男", "女"]
        {
            let required = PhysicalTestCalculatorRules.requiredProjects(for: gender)
            let weights = required.compactMap { PhysicalTestCalculatorRules.weight(for: $0) }
            #expect(weights.count == 7)
            #expect(abs(weights.reduce(0, +) - 1.0) < 0.000001)

            var details = required.filter { $0 != "BMI" }.map { CalcPhysicalDetail(project: $0) }

            // 什么都没填：7 项全缺（未填完不能结算、不能出「不及格」）
            #expect(PhysicalTestCalculatorRules.missingProjects(gender: gender, height: "", weight: "", details: details).count == 7)

            // 只填身高体重：BMI 可算，还差 6 个单项
            #expect(PhysicalTestCalculatorRules.missingProjects(gender: gender, height: "175", weight: "65", details: details).count == 6)

            for index in details.indices
            {
                details[index].result = "1"
                let missing = PhysicalTestCalculatorRules.missingProjects(gender: gender, height: "175", weight: "65", details: details).count
                #expect(missing == 7 - (index + 2))
            }
            #expect(PhysicalTestCalculatorRules.missingProjects(gender: gender, height: "175", weight: "65", details: details).isEmpty)

            // 身高/体重缺一项都不行
            #expect(PhysicalTestCalculatorRules.missingProjects(gender: gender, height: "", weight: "65", details: details).count == 1)
            #expect(PhysicalTestCalculatorRules.missingProjects(gender: gender, height: "175", weight: "", details: details).count == 1)
            #expect(PhysicalTestCalculatorRules.missingProjects(gender: gender, height: "0", weight: "65", details: details).count == 1)

            // 非数字 / 占位符不算已填
            details[0].result = "-"
            #expect(PhysicalTestCalculatorRules.missingProjects(gender: gender, height: "175", weight: "65", details: details).count == 1)
        }

        #expect(PhysicalTestCalculatorRules.weight(for: "未知项目") == nil)
        #expect(PhysicalTestCalculatorRules.weight(for: "BMI") == 0.15)
        #expect(PhysicalTestCalculatorRules.weight(for: "1000米跑") == 0.20)
    }

    // MARK: - AC-3 BMI 取整边界与单一来源

    @Test("AC-3 BMI 先按一位小数取整再评级：23.9 正常 100，24.0 超重 80")
    func bmiRoundsBeforeClassifying()
    {
        // 1.70m / 69.2kg → BMI 23.944，界面显示 23.9 → 正常 100（旧逻辑按原始值给 60 分「肥胖」）
        let normal = PhysicalTestBMI.evaluate(heightCentimeters: 170, weightKilograms: 69.2, gender: "男")
        #expect(normal?.roundedValue == 23.9)
        #expect(normal?.level == .normal)
        #expect(normal?.score == 100)

        // 23.95 → 显示 24.0 → 超重 80（旧逻辑按原始值给 60 分）
        let overweight = PhysicalTestBMI.evaluate(heightCentimeters: 100, weightKilograms: 23.95, gender: "男")
        #expect(overweight?.roundedValue == 24.0)
        #expect(overweight?.level == .overweight)
        #expect(overweight?.score == 80)

        // 字符串入口与数值入口一致
        #expect(PhysicalTestBMI.evaluate(height: "170", weight: "69.2", gender: "男")?.roundedValue == 23.9)
        #expect(PhysicalTestBMI.evaluate(height: "", weight: "69.2", gender: "男") == nil)
        #expect(PhysicalTestBMI.evaluate(heightCentimeters: 170, weightKilograms: 0, gender: "男") == nil)
        #expect(PhysicalTestBMI.evaluate(heightCentimeters: 170, weightKilograms: 69, gender: "未选择") == nil)

        // 官方 BMI 区间（男 17.9~23.9 / 女 17.2~23.9 正常；24.0~27.9 超重；≥28.0 肥胖）
        let maleBoundaries: [(Double, BMILevel)] = [(17.8, .underweight), (17.9, .normal), (23.9, .normal), (24.0, .overweight), (27.9, .overweight), (28.0, .obese)]
        for (value, expected) in maleBoundaries
        {
            #expect(PhysicalTestBMI.level(forRoundedValue: value, gender: "男") == expected)
        }
        let femaleBoundaries: [(Double, BMILevel)] = [(17.1, .underweight), (17.2, .normal), (23.9, .normal), (24.0, .overweight), (27.9, .overweight), (28.0, .obese)]
        for (value, expected) in femaleBoundaries
        {
            #expect(PhysicalTestBMI.level(forRoundedValue: value, gender: "女") == expected)
        }

        // 等级与得分同源：正常 100；低体重/超重 80；肥胖 60
        #expect(BMILevel.normal.score == 100)
        #expect(BMILevel.underweight.score == 80)
        #expect(BMILevel.overweight.score == 80)
        #expect(BMILevel.obese.score == 60)
        #expect(PhysicalTestBMI.evaluate(heightCentimeters: 100, weightKilograms: 28.0, gender: "女")?.score == 60)
    }

    // MARK: - AC-6 下节课 timeline 刷新预算

    private func item(_ id: String, day: Int, start: (Int, Int), end: (Int, Int)) -> WidgetNextCourse
    {
        WidgetNextCourse(
            id: id,
            name: id,
            startDate: calendar.date(from: DateComponents(year: 2026, month: 9, day: day, hour: start.0, minute: start.1))!,
            endDate: calendar.date(from: DateComponents(year: 2026, month: 9, day: day, hour: end.0, minute: end.1))!,
            room: nil,
            periodText: ""
        )
    }

    @Test("AC-6 倒计时只在进入 24 小时窗口时刷新一次，不再 5 分钟一跳")
    func countdownRefreshOnlyAtWindowStart()
    {
        let course = item("c1", day: 14, start: (8, 0), end: (8, 45))
        #expect(NextCourseWidgetShared.nextCountdownRefreshDate(after: date(12, 9), for: course) == date(13, 8))
        #expect(NextCourseWidgetShared.nextCountdownRefreshDate(after: date(13, 8), for: course) == nil)
        #expect(NextCourseWidgetShared.nextCountdownRefreshDate(after: date(13, 9), for: course) == nil)
        #expect(NextCourseWidgetShared.nextCountdownRefreshDate(after: date(14, 8, 20), for: course) == nil)
        #expect(NextCourseWidgetShared.nextCountdownRefreshDate(after: date(14, 9), for: course) == nil)
        #expect(NextCourseWidgetShared.nextCountdownRefreshDate(after: date(13, 9), for: nil) == nil)
    }

    @Test("AC-6 典型一周课表：时间线重载 ≤ 40 次/天（旧 5 分钟粒度约 288 次/天）")
    func dailyTimelineRefreshWithinBudget()
    {
        let semesterStart = date(14)
        var courses: [Course] = []
        let periods = [(1, 2), (3, 4), (5, 6), (7, 8)]
        for weekday in 1 ... 5
        {
            for (index, period) in periods.enumerated()
            {
                courses.append(Course.createManualCourse(
                    name: "课程\(weekday)-\(index)", weekday: weekday,
                    startPeriod: period.0, endPeriod: period.1, weeks: Set(1 ... 12)
                ))
            }
        }
        let items = NextCourseSync.makeItems(courses: courses, semesterStart: semesterStart, now: date(7))
        #expect(!items.isEmpty)

        var cursor = date(14)
        var perDay: [Int: Int] = [:]
        var iterations = 0
        while cursor < date(21), iterations < 2000
        {
            iterations += 1
            let next = NextCourseWidgetShared.nextTimelineRefreshDate(after: cursor, in: items)
            #expect(next > cursor)
            perDay[calendar.component(.day, from: cursor), default: 0] += 1
            cursor = next
        }
        #expect(iterations < 2000)
        #expect((perDay.values.max() ?? 0) <= 40)

        // 进入 24 小时窗口后不会再出现 5 分钟级刷新点
        let insideWindow = NextCourseWidgetShared.nextTimelineRefreshDate(after: date(13, 9), in: items)
        #expect(insideWindow.timeIntervalSince(date(13, 9)) >= 15 * 60)
    }

    // MARK: - AC-7 课表 Widget 订阅到期

    @Test("AC-7 课表 Widget 时间线：到期时刻插入 entry，并在到期点刷新")
    func scheduleWidgetTimelineHonorsExpiration()
    {
        let now = date(14, 9)
        let noExpiry = ScheduleWidgetTimeline.entryDates(now: now, subscriptionExpiration: nil)
        #expect(noExpiry.count == 6)
        #expect(noExpiry.first == now)
        #expect(noExpiry.last == now.addingTimeInterval(150 * 60))
        for (a, b) in zip(noExpiry, noExpiry.dropFirst())
        {
            #expect(b.timeIntervalSince(a) == 1800)
        }
        #expect(ScheduleWidgetTimeline.reloadDate(now: now, entryDates: noExpiry, subscriptionExpiration: nil) == noExpiry.last)

        // 75 分钟后到期：额外插入 locked entry，且刷新点提前到到期时刻
        let expiration = now.addingTimeInterval(75 * 60)
        let withExpiry = ScheduleWidgetTimeline.entryDates(now: now, subscriptionExpiration: expiration)
        #expect(withExpiry.count == 7)
        #expect(withExpiry.contains(expiration))
        #expect(withExpiry == withExpiry.sorted())
        #expect(ScheduleWidgetTimeline.reloadDate(now: now, entryDates: withExpiry, subscriptionExpiration: expiration) == expiration)

        // 到期晚于窗口末尾：窗口内无 locked entry，窗口末尾刷新后由下一轮时间线接管
        let late = now.addingTimeInterval(10 * 60 * 60)
        #expect(ScheduleWidgetTimeline.entryDates(now: now, subscriptionExpiration: late) == noExpiry)
        #expect(ScheduleWidgetTimeline.reloadDate(now: now, entryDates: noExpiry, subscriptionExpiration: late) == noExpiry.last)

        // 已过期的到期时间不能把刷新点排到过去
        let past = now.addingTimeInterval(-60)
        #expect(ScheduleWidgetTimeline.entryDates(now: now, subscriptionExpiration: past) == noExpiry)
        #expect(ScheduleWidgetTimeline.reloadDate(now: now, entryDates: noExpiry, subscriptionExpiration: past) == noExpiry.last)
    }

    @Test("AC-7 订阅状态按 entry 的 date 读取：到期那一刻起 isActive == false")
    func iapStatusHonorsEntryDate() throws
    {
        let suite = "HealthAuditFixTests.iap.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let expiration = date(14, 12)
        IAPWidgetShared.saveStatus(
            IAPWidgetSubscriptionStatus(isActive: true, productID: "campus.pass", expiration: expiration.timeIntervalSince1970),
            defaults: defaults
        )

        #expect(IAPWidgetShared.loadStatus(at: date(14, 11), defaults: defaults).isActive)
        #expect(IAPWidgetShared.loadStatus(at: date(14, 12), defaults: defaults).isActive == false)
        #expect(IAPWidgetShared.loadStatus(at: date(14, 13), defaults: defaults).isActive == false)
        #expect(IAPWidgetShared.nextExpirationDate(after: date(14, 11), defaults: defaults) == expiration)
        #expect(IAPWidgetShared.nextExpirationDate(after: date(14, 12), defaults: defaults) == nil)
    }

    // MARK: - AC-12 学年选择持久化

    @Test("AC-12 体测学年 key 稳定，且 recent 保留不在近 5 年里的已选学年")
    func physicalTestSelectedYearPersistence()
    {
        #expect(PhysicalTestYear.selectedYearDefaultsKey == "physical_test_selected_year")
        #expect(PhysicalTestYear.recent(including: "2020-2021").last == "2020-2021")
        #expect(PhysicalTestYear.recent(including: "").count == 5)
        #expect(PhysicalTestYear.recent(including: nil).count == 5)
    }
}
