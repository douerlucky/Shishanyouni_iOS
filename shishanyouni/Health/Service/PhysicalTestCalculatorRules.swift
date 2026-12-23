import Foundation

// MARK: - BMI 分级与得分（展示、评级、计分同源）

enum BMILevel: String, Equatable
{
    case underweight = "低体重"
    case normal = "正常"
    case overweight = "超重"
    case obese = "肥胖"

    /// 《国家学生体质健康标准（2014年修订）》大学生 BMI 单项得分：
    /// 正常 100 分；低体重、超重 80 分；肥胖 60 分。
    var score: Double
    {
        switch self
        {
        case .normal: return 100
        case .underweight, .overweight: return 80
        case .obese: return 60
        }
    }
}

struct BMIResult: Equatable
{
    /// 用于展示和评级的 BMI 值，已按一位小数四舍五入。
    let roundedValue: Double
    let level: BMILevel

    var score: Double { level.score }
}

enum PhysicalTestBMI
{
    /// BMI 先保留一位小数（和界面显示一致），再按官方区间评级。
    /// 否则 23.94 显示 23.9 却按 23.94 落入「超重 / 60 分」。
    static func roundedValue(heightCentimeters: Double, weightKilograms: Double) -> Double?
    {
        guard heightCentimeters > 0, weightKilograms > 0 else { return nil }
        let raw = weightKilograms / ((heightCentimeters / 100) * (heightCentimeters / 100))
        guard raw.isFinite, raw > 0 else { return nil }
        return (raw * 10).rounded() / 10
    }

    static func evaluate(heightCentimeters: Double, weightKilograms: Double, gender: String) -> BMIResult?
    {
        guard let rounded = roundedValue(heightCentimeters: heightCentimeters, weightKilograms: weightKilograms),
              let level = level(forRoundedValue: rounded, gender: gender)
        else
        {
            return nil
        }
        return BMIResult(roundedValue: rounded, level: level)
    }

    static func evaluate(height: String, weight: String, gender: String) -> BMIResult?
    {
        let h = Double(height.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
        let w = Double(weight.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
        return evaluate(heightCentimeters: h, weightKilograms: w, gender: gender)
    }

    /// 官方 BMI 区间（女生正常下限 17.2，男生 17.9；超重 24.0~27.9；肥胖 ≥28.0）。
    static func level(forRoundedValue value: Double, gender: String) -> BMILevel?
    {
        guard value > 0 else { return nil }
        switch gender
        {
        case "男":
            if value < 17.9 { return .underweight }
            if value <= 23.9 { return .normal }
            if value <= 27.9 { return .overweight }
            return .obese
        case "女":
            if value < 17.2 { return .underweight }
            if value <= 23.9 { return .normal }
            if value <= 27.9 { return .overweight }
            return .obese
        default:
            return nil
        }
    }
}

// MARK: - 体测计算器的必填项与权重

enum PhysicalTestCalculatorRules
{
    static let bmiProject = "BMI"

    /// 每个性别需要填完的 7 项（BMI 需要身高 + 体重）。
    static func requiredProjects(for gender: String) -> [String]
    {
        switch gender
        {
        case "男": return ["BMI", "肺活量", "50米跑", "1000米跑", "坐位体前屈", "立定跳远", "引体向上"]
        case "女": return ["BMI", "肺活量", "50米跑", "800米跑", "坐位体前屈", "立定跳远", "仰卧起坐"]
        default: return []
        }
    }

    /// 权重与官方「单项指标与权重」一致：BMI 15%、肺活量 15%、50m 20%、
    /// 坐位体前屈 10%、立定跳远 10%、引体向上/仰卧起坐 10%、1000m/800m 20%。
    static func weight(for project: String) -> Double?
    {
        switch project
        {
        case "BMI": return 0.15
        case "肺活量": return 0.15
        case "50米跑", "1000米跑", "800米跑": return 0.20
        case "坐位体前屈", "立定跳远", "引体向上", "仰卧起坐": return 0.10
        default: return nil
        }
    }

    /// 返回还没填好的必填项目；空数组表示 7 项齐全，可以结算总分。
    static func missingProjects(gender: String, height: String, weight: String, details: [CalcPhysicalDetail]) -> [String]
    {
        let required = requiredProjects(for: gender)
        guard !required.isEmpty else { return required }

        var missing: [String] = []
        for project in required
        {
            if project == bmiProject
            {
                if PhysicalTestBMI.evaluate(height: height, weight: weight, gender: gender) == nil
                {
                    missing.append(project)
                }
                continue
            }

            if let detail = details.first(where: { $0.project == project }),
               let value = Double(detail.result.trimmingCharacters(in: .whitespacesAndNewlines)),
               value.isFinite
            {
                continue
            }
            missing.append(project)
        }
        return missing
    }
}
