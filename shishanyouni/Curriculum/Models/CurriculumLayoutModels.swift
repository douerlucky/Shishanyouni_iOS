import Foundation

struct AddCourseContext: Identifiable
{
    let id = UUID()
    let day: Int
    let period: Int
}

/// 课表与设置预览共用的基础字号，教室和老师允许最多两行。
enum CurriculumTypography
{
    static let courseName: CGFloat = 11
    static let courseDetail: CGFloat = 9
    static let periodTitle: CGFloat = 15
    static let extraPeriodTitle: CGFloat = 12
    static let periodTime: CGFloat = 11
}

enum CurriculumLayout
{
    static let timeColumnWidth: CGFloat = 60
    static let gridPadding: CGFloat = 10
    static let scaleRange = 0.65 ... 1.5

    static func scale(_ value: Double) -> CGFloat
    {
        CGFloat(min(max(value, scaleRange.lowerBound), scaleRange.upperBound))
    }

    static func cellHeight(for fontScale: Double) -> CGFloat
    {
        58 * scale(fontScale)
    }
}
