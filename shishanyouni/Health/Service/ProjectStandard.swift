import Foundation

// MARK: - 按性别和年级计算体测单项分数

/// 阈值数据来自《国家学生体质健康标准（2014年修订）》大学生单项评分表：
/// https://ytxy.sicau.edu.cn/info/1042/5509.htm （表2 男生单项评分表 / 表3 女生单项评分表）。
/// 大一、大二共用一组；大三、大四（以及大五）共用另一组。
/// 引体向上官方表 78/74/70/66/62 档为空（没有独立门槛），这里只收录有明确门槛的 15 档。
/// 修改任何阈值前请同步更新 `HealthAuditFixTests` 里独立抄录的官方对照数据。
struct ProjectStandard
{
    enum Direction
    {
        case higherIsBetter
        case lowerIsBetter
    }

    enum GradeBand: String
    {
        case lower = "大一、大二"
        case upper = "大三、大四"
    }

    struct Threshold: Equatable
    {
        let score: Double
        let value: Double
    }

    struct Series: Equatable
    {
        let project: String
        let gender: String
        let band: GradeBand
        let direction: Direction
        let thresholds: [Threshold]
    }

    /// 24 张「性别 × 年级组 × 项目」阈值表（每张按得分从高到低排列）。
    static let allSeries: [Series] = [
        Series(project: "肺活量", gender: "男", band: .lower, direction: .higherIsBetter, thresholds: [
            .init(score: 100, value: 5040), .init(score: 95, value: 4920), .init(score: 90, value: 4800), .init(score: 85, value: 4550), .init(score: 80, value: 4300),
            .init(score: 78, value: 4180), .init(score: 76, value: 4060), .init(score: 74, value: 3940), .init(score: 72, value: 3820), .init(score: 70, value: 3700),
            .init(score: 68, value: 3580), .init(score: 66, value: 3460), .init(score: 64, value: 3340), .init(score: 62, value: 3220), .init(score: 60, value: 3100),
            .init(score: 50, value: 2940), .init(score: 40, value: 2780), .init(score: 30, value: 2620), .init(score: 20, value: 2460), .init(score: 10, value: 2300),
        ]),
        Series(project: "50米跑", gender: "男", band: .lower, direction: .lowerIsBetter, thresholds: [
            .init(score: 100, value: 6.7), .init(score: 95, value: 6.8), .init(score: 90, value: 6.9), .init(score: 85, value: 7), .init(score: 80, value: 7.1),
            .init(score: 78, value: 7.3), .init(score: 76, value: 7.5), .init(score: 74, value: 7.7), .init(score: 72, value: 7.9), .init(score: 70, value: 8.1),
            .init(score: 68, value: 8.3), .init(score: 66, value: 8.5), .init(score: 64, value: 8.7), .init(score: 62, value: 8.9), .init(score: 60, value: 9.1),
            .init(score: 50, value: 9.3), .init(score: 40, value: 9.5), .init(score: 30, value: 9.7), .init(score: 20, value: 9.9), .init(score: 10, value: 10.1),
        ]),
        Series(project: "坐位体前屈", gender: "男", band: .lower, direction: .higherIsBetter, thresholds: [
            .init(score: 100, value: 24.9), .init(score: 95, value: 23.1), .init(score: 90, value: 21.3), .init(score: 85, value: 19.5), .init(score: 80, value: 17.7),
            .init(score: 78, value: 16.3), .init(score: 76, value: 14.9), .init(score: 74, value: 13.5), .init(score: 72, value: 12.1), .init(score: 70, value: 10.7),
            .init(score: 68, value: 9.3), .init(score: 66, value: 7.9), .init(score: 64, value: 6.5), .init(score: 62, value: 5.1), .init(score: 60, value: 3.7),
            .init(score: 50, value: 2.7), .init(score: 40, value: 1.7), .init(score: 30, value: 0.7), .init(score: 20, value: -0.3), .init(score: 10, value: -1.3),
        ]),
        Series(project: "立定跳远", gender: "男", band: .lower, direction: .higherIsBetter, thresholds: [
            .init(score: 100, value: 273), .init(score: 95, value: 268), .init(score: 90, value: 263), .init(score: 85, value: 256), .init(score: 80, value: 248),
            .init(score: 78, value: 244), .init(score: 76, value: 240), .init(score: 74, value: 236), .init(score: 72, value: 232), .init(score: 70, value: 228),
            .init(score: 68, value: 224), .init(score: 66, value: 220), .init(score: 64, value: 216), .init(score: 62, value: 212), .init(score: 60, value: 208),
            .init(score: 50, value: 203), .init(score: 40, value: 198), .init(score: 30, value: 193), .init(score: 20, value: 188), .init(score: 10, value: 183),
        ]),
        Series(project: "引体向上", gender: "男", band: .lower, direction: .higherIsBetter, thresholds: [
            .init(score: 100, value: 19), .init(score: 95, value: 18), .init(score: 90, value: 17), .init(score: 85, value: 16), .init(score: 80, value: 15),
            .init(score: 76, value: 14), .init(score: 72, value: 13), .init(score: 68, value: 12), .init(score: 64, value: 11), .init(score: 60, value: 10),
            .init(score: 50, value: 9), .init(score: 40, value: 8), .init(score: 30, value: 7), .init(score: 20, value: 6), .init(score: 10, value: 5),
        ]),
        Series(project: "1000米跑", gender: "男", band: .lower, direction: .lowerIsBetter, thresholds: [
            .init(score: 100, value: 197), .init(score: 95, value: 202), .init(score: 90, value: 207), .init(score: 85, value: 214), .init(score: 80, value: 222),
            .init(score: 78, value: 227), .init(score: 76, value: 232), .init(score: 74, value: 237), .init(score: 72, value: 242), .init(score: 70, value: 247),
            .init(score: 68, value: 252), .init(score: 66, value: 257), .init(score: 64, value: 262), .init(score: 62, value: 267), .init(score: 60, value: 272),
            .init(score: 50, value: 292), .init(score: 40, value: 312), .init(score: 30, value: 332), .init(score: 20, value: 352), .init(score: 10, value: 372),
        ]),
        Series(project: "肺活量", gender: "男", band: .upper, direction: .higherIsBetter, thresholds: [
            .init(score: 100, value: 5140), .init(score: 95, value: 5020), .init(score: 90, value: 4900), .init(score: 85, value: 4650), .init(score: 80, value: 4400),
            .init(score: 78, value: 4280), .init(score: 76, value: 4160), .init(score: 74, value: 4040), .init(score: 72, value: 3920), .init(score: 70, value: 3800),
            .init(score: 68, value: 3680), .init(score: 66, value: 3560), .init(score: 64, value: 3440), .init(score: 62, value: 3320), .init(score: 60, value: 3200),
            .init(score: 50, value: 3030), .init(score: 40, value: 2860), .init(score: 30, value: 2690), .init(score: 20, value: 2520), .init(score: 10, value: 2350),
        ]),
        Series(project: "50米跑", gender: "男", band: .upper, direction: .lowerIsBetter, thresholds: [
            .init(score: 100, value: 6.6), .init(score: 95, value: 6.7), .init(score: 90, value: 6.8), .init(score: 85, value: 6.9), .init(score: 80, value: 7),
            .init(score: 78, value: 7.2), .init(score: 76, value: 7.4), .init(score: 74, value: 7.6), .init(score: 72, value: 7.8), .init(score: 70, value: 8),
            .init(score: 68, value: 8.2), .init(score: 66, value: 8.4), .init(score: 64, value: 8.6), .init(score: 62, value: 8.8), .init(score: 60, value: 9),
            .init(score: 50, value: 9.2), .init(score: 40, value: 9.4), .init(score: 30, value: 9.6), .init(score: 20, value: 9.8), .init(score: 10, value: 10),
        ]),
        Series(project: "坐位体前屈", gender: "男", band: .upper, direction: .higherIsBetter, thresholds: [
            .init(score: 100, value: 25.1), .init(score: 95, value: 23.3), .init(score: 90, value: 21.5), .init(score: 85, value: 19.9), .init(score: 80, value: 18.2),
            .init(score: 78, value: 16.8), .init(score: 76, value: 15.4), .init(score: 74, value: 14), .init(score: 72, value: 12.6), .init(score: 70, value: 11.2),
            .init(score: 68, value: 9.8), .init(score: 66, value: 8.4), .init(score: 64, value: 7), .init(score: 62, value: 5.6), .init(score: 60, value: 4.2),
            .init(score: 50, value: 3.2), .init(score: 40, value: 2.2), .init(score: 30, value: 1.2), .init(score: 20, value: 0.2), .init(score: 10, value: -0.8),
        ]),
        Series(project: "立定跳远", gender: "男", band: .upper, direction: .higherIsBetter, thresholds: [
            .init(score: 100, value: 275), .init(score: 95, value: 270), .init(score: 90, value: 265), .init(score: 85, value: 258), .init(score: 80, value: 250),
            .init(score: 78, value: 246), .init(score: 76, value: 242), .init(score: 74, value: 238), .init(score: 72, value: 234), .init(score: 70, value: 230),
            .init(score: 68, value: 226), .init(score: 66, value: 222), .init(score: 64, value: 218), .init(score: 62, value: 214), .init(score: 60, value: 210),
            .init(score: 50, value: 205), .init(score: 40, value: 200), .init(score: 30, value: 195), .init(score: 20, value: 190), .init(score: 10, value: 185),
        ]),
        Series(project: "引体向上", gender: "男", band: .upper, direction: .higherIsBetter, thresholds: [
            .init(score: 100, value: 20), .init(score: 95, value: 19), .init(score: 90, value: 18), .init(score: 85, value: 17), .init(score: 80, value: 16),
            .init(score: 76, value: 15), .init(score: 72, value: 14), .init(score: 68, value: 13), .init(score: 64, value: 12), .init(score: 60, value: 11),
            .init(score: 50, value: 10), .init(score: 40, value: 9), .init(score: 30, value: 8), .init(score: 20, value: 7), .init(score: 10, value: 6),
        ]),
        Series(project: "1000米跑", gender: "男", band: .upper, direction: .lowerIsBetter, thresholds: [
            .init(score: 100, value: 195), .init(score: 95, value: 200), .init(score: 90, value: 205), .init(score: 85, value: 212), .init(score: 80, value: 220),
            .init(score: 78, value: 225), .init(score: 76, value: 230), .init(score: 74, value: 235), .init(score: 72, value: 240), .init(score: 70, value: 245),
            .init(score: 68, value: 250), .init(score: 66, value: 255), .init(score: 64, value: 260), .init(score: 62, value: 265), .init(score: 60, value: 270),
            .init(score: 50, value: 290), .init(score: 40, value: 310), .init(score: 30, value: 330), .init(score: 20, value: 350), .init(score: 10, value: 370),
        ]),
        Series(project: "肺活量", gender: "女", band: .lower, direction: .higherIsBetter, thresholds: [
            .init(score: 100, value: 3400), .init(score: 95, value: 3350), .init(score: 90, value: 3300), .init(score: 85, value: 3150), .init(score: 80, value: 3000),
            .init(score: 78, value: 2900), .init(score: 76, value: 2800), .init(score: 74, value: 2700), .init(score: 72, value: 2600), .init(score: 70, value: 2500),
            .init(score: 68, value: 2400), .init(score: 66, value: 2300), .init(score: 64, value: 2200), .init(score: 62, value: 2100), .init(score: 60, value: 2000),
            .init(score: 50, value: 1960), .init(score: 40, value: 1920), .init(score: 30, value: 1880), .init(score: 20, value: 1840), .init(score: 10, value: 1800),
        ]),
        Series(project: "50米跑", gender: "女", band: .lower, direction: .lowerIsBetter, thresholds: [
            .init(score: 100, value: 7.5), .init(score: 95, value: 7.6), .init(score: 90, value: 7.7), .init(score: 85, value: 8), .init(score: 80, value: 8.3),
            .init(score: 78, value: 8.5), .init(score: 76, value: 8.7), .init(score: 74, value: 8.9), .init(score: 72, value: 9.1), .init(score: 70, value: 9.3),
            .init(score: 68, value: 9.5), .init(score: 66, value: 9.7), .init(score: 64, value: 9.9), .init(score: 62, value: 10.1), .init(score: 60, value: 10.3),
            .init(score: 50, value: 10.5), .init(score: 40, value: 10.7), .init(score: 30, value: 10.9), .init(score: 20, value: 11.1), .init(score: 10, value: 11.3),
        ]),
        Series(project: "坐位体前屈", gender: "女", band: .lower, direction: .higherIsBetter, thresholds: [
            .init(score: 100, value: 25.8), .init(score: 95, value: 24), .init(score: 90, value: 22.2), .init(score: 85, value: 20.6), .init(score: 80, value: 19),
            .init(score: 78, value: 17.7), .init(score: 76, value: 16.4), .init(score: 74, value: 15.1), .init(score: 72, value: 13.8), .init(score: 70, value: 12.5),
            .init(score: 68, value: 11.2), .init(score: 66, value: 9.9), .init(score: 64, value: 8.6), .init(score: 62, value: 7.3), .init(score: 60, value: 6),
            .init(score: 50, value: 5.2), .init(score: 40, value: 4.4), .init(score: 30, value: 3.6), .init(score: 20, value: 2.8), .init(score: 10, value: 2),
        ]),
        Series(project: "立定跳远", gender: "女", band: .lower, direction: .higherIsBetter, thresholds: [
            .init(score: 100, value: 207), .init(score: 95, value: 201), .init(score: 90, value: 195), .init(score: 85, value: 188), .init(score: 80, value: 181),
            .init(score: 78, value: 178), .init(score: 76, value: 175), .init(score: 74, value: 172), .init(score: 72, value: 169), .init(score: 70, value: 166),
            .init(score: 68, value: 163), .init(score: 66, value: 160), .init(score: 64, value: 157), .init(score: 62, value: 154), .init(score: 60, value: 151),
            .init(score: 50, value: 146), .init(score: 40, value: 141), .init(score: 30, value: 136), .init(score: 20, value: 131), .init(score: 10, value: 126),
        ]),
        Series(project: "仰卧起坐", gender: "女", band: .lower, direction: .higherIsBetter, thresholds: [
            .init(score: 100, value: 56), .init(score: 95, value: 54), .init(score: 90, value: 52), .init(score: 85, value: 49), .init(score: 80, value: 46),
            .init(score: 78, value: 44), .init(score: 76, value: 42), .init(score: 74, value: 40), .init(score: 72, value: 38), .init(score: 70, value: 36),
            .init(score: 68, value: 34), .init(score: 66, value: 32), .init(score: 64, value: 30), .init(score: 62, value: 28), .init(score: 60, value: 26),
            .init(score: 50, value: 24), .init(score: 40, value: 22), .init(score: 30, value: 20), .init(score: 20, value: 18), .init(score: 10, value: 16),
        ]),
        Series(project: "800米跑", gender: "女", band: .lower, direction: .lowerIsBetter, thresholds: [
            .init(score: 100, value: 198), .init(score: 95, value: 204), .init(score: 90, value: 210), .init(score: 85, value: 217), .init(score: 80, value: 224),
            .init(score: 78, value: 229), .init(score: 76, value: 234), .init(score: 74, value: 239), .init(score: 72, value: 244), .init(score: 70, value: 249),
            .init(score: 68, value: 254), .init(score: 66, value: 259), .init(score: 64, value: 264), .init(score: 62, value: 269), .init(score: 60, value: 274),
            .init(score: 50, value: 284), .init(score: 40, value: 294), .init(score: 30, value: 304), .init(score: 20, value: 314), .init(score: 10, value: 324),
        ]),
        Series(project: "肺活量", gender: "女", band: .upper, direction: .higherIsBetter, thresholds: [
            .init(score: 100, value: 3450), .init(score: 95, value: 3400), .init(score: 90, value: 3350), .init(score: 85, value: 3200), .init(score: 80, value: 3050),
            .init(score: 78, value: 2950), .init(score: 76, value: 2850), .init(score: 74, value: 2750), .init(score: 72, value: 2650), .init(score: 70, value: 2550),
            .init(score: 68, value: 2450), .init(score: 66, value: 2350), .init(score: 64, value: 2250), .init(score: 62, value: 2150), .init(score: 60, value: 2050),
            .init(score: 50, value: 2010), .init(score: 40, value: 1970), .init(score: 30, value: 1930), .init(score: 20, value: 1890), .init(score: 10, value: 1850),
        ]),
        Series(project: "50米跑", gender: "女", band: .upper, direction: .lowerIsBetter, thresholds: [
            .init(score: 100, value: 7.4), .init(score: 95, value: 7.5), .init(score: 90, value: 7.6), .init(score: 85, value: 7.9), .init(score: 80, value: 8.2),
            .init(score: 78, value: 8.4), .init(score: 76, value: 8.6), .init(score: 74, value: 8.8), .init(score: 72, value: 9), .init(score: 70, value: 9.2),
            .init(score: 68, value: 9.4), .init(score: 66, value: 9.6), .init(score: 64, value: 9.8), .init(score: 62, value: 10), .init(score: 60, value: 10.2),
            .init(score: 50, value: 10.4), .init(score: 40, value: 10.6), .init(score: 30, value: 10.8), .init(score: 20, value: 11), .init(score: 10, value: 11.2),
        ]),
        Series(project: "坐位体前屈", gender: "女", band: .upper, direction: .higherIsBetter, thresholds: [
            .init(score: 100, value: 26.3), .init(score: 95, value: 24.4), .init(score: 90, value: 22.4), .init(score: 85, value: 21), .init(score: 80, value: 19.5),
            .init(score: 78, value: 18.2), .init(score: 76, value: 16.9), .init(score: 74, value: 15.6), .init(score: 72, value: 14.3), .init(score: 70, value: 13),
            .init(score: 68, value: 11.7), .init(score: 66, value: 10.4), .init(score: 64, value: 9.1), .init(score: 62, value: 7.8), .init(score: 60, value: 6.5),
            .init(score: 50, value: 5.7), .init(score: 40, value: 4.9), .init(score: 30, value: 4.1), .init(score: 20, value: 3.3), .init(score: 10, value: 2.5),
        ]),
        Series(project: "立定跳远", gender: "女", band: .upper, direction: .higherIsBetter, thresholds: [
            .init(score: 100, value: 208), .init(score: 95, value: 202), .init(score: 90, value: 196), .init(score: 85, value: 189), .init(score: 80, value: 182),
            .init(score: 78, value: 179), .init(score: 76, value: 176), .init(score: 74, value: 173), .init(score: 72, value: 170), .init(score: 70, value: 167),
            .init(score: 68, value: 164), .init(score: 66, value: 161), .init(score: 64, value: 158), .init(score: 62, value: 155), .init(score: 60, value: 152),
            .init(score: 50, value: 147), .init(score: 40, value: 142), .init(score: 30, value: 137), .init(score: 20, value: 132), .init(score: 10, value: 127),
        ]),
        Series(project: "仰卧起坐", gender: "女", band: .upper, direction: .higherIsBetter, thresholds: [
            .init(score: 100, value: 57), .init(score: 95, value: 55), .init(score: 90, value: 53), .init(score: 85, value: 50), .init(score: 80, value: 47),
            .init(score: 78, value: 45), .init(score: 76, value: 43), .init(score: 74, value: 41), .init(score: 72, value: 39), .init(score: 70, value: 37),
            .init(score: 68, value: 35), .init(score: 66, value: 33), .init(score: 64, value: 31), .init(score: 62, value: 29), .init(score: 60, value: 27),
            .init(score: 50, value: 25), .init(score: 40, value: 23), .init(score: 30, value: 21), .init(score: 20, value: 19), .init(score: 10, value: 17),
        ]),
        Series(project: "800米跑", gender: "女", band: .upper, direction: .lowerIsBetter, thresholds: [
            .init(score: 100, value: 196), .init(score: 95, value: 202), .init(score: 90, value: 208), .init(score: 85, value: 215), .init(score: 80, value: 222),
            .init(score: 78, value: 227), .init(score: 76, value: 232), .init(score: 74, value: 237), .init(score: 72, value: 242), .init(score: 70, value: 247),
            .init(score: 68, value: 252), .init(score: 66, value: 257), .init(score: 64, value: 262), .init(score: 62, value: 267), .init(score: 60, value: 272),
            .init(score: 50, value: 282), .init(score: 40, value: 292), .init(score: 30, value: 302), .init(score: 20, value: 312), .init(score: 10, value: 322),
        ]),
    ]

    private static let index: [String: Series] = Dictionary(
        uniqueKeysWithValues: allSeries.map { (key(project: $0.project, gender: $0.gender, band: $0.band), $0) }
    )

    private static func key(project: String, gender: String, band: GradeBand) -> String
    {
        "\(gender)|\(band.rawValue)|\(project)"
    }

    static func gradeBand(for gradeLevel: String) -> GradeBand
    {
        switch gradeLevel.suffix(1)
        {
        case "三", "四", "五": return .upper
        default: return .lower
        }
    }

    static func series(for project: String, gender: String, gradeLevel: String) -> Series?
    {
        index[key(project: project, gender: gender, band: gradeBand(for: gradeLevel))]
    }

    static func getGrade(from score: Double) -> String
    {
        switch score
        {
        case 90 ... 100: return "优秀"
        case 80 ..< 90: return "良好"
        case 60 ..< 80: return "及格"
        default: return "不及格"
        }
    }

    static func score(for project: String, value: Double, gender: String, gradeLevel: String) -> (Double, String)
    {
        guard let series = series(for: project, gender: gender, gradeLevel: gradeLevel) else
        {
            return (0, getGrade(from: 0))
        }

        let matched: Double
        switch series.direction
        {
        case .higherIsBetter:
            matched = series.thresholds.first(where: { value >= $0.value })?.score ?? 0
        case .lowerIsBetter:
            matched = series.thresholds.first(where: { value <= $0.value })?.score ?? 0
        }
        return (matched, getGrade(from: matched))
    }

    static func totalGrade(score: Double) -> String
    {
        if score >= 90 { return "优秀" }
        if score >= 80 { return "良好" }
        if score >= 60 { return "及格" }
        return "不及格"
    }
}
