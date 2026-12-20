import SwiftUI

// MARK: - 绩点圆环

private struct GPARing: View {
    let gpa: Double
    let color: Color
    var isSummary: Bool = false

    private var progress: Double { min(gpa / 4.0, 1.0) }

    var body: some View {
        ZStack {
            Circle()
                .stroke(color.opacity(0.18), lineWidth: isSummary ? 9 : 7)

            Circle()
                .trim(from: 0, to: progress)
                .stroke(color, style: StrokeStyle(lineWidth: isSummary ? 9 : 7, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: 0.6), value: gpa)

            VStack(spacing: 4) {
                Text(String(format: "%.2f", gpa))
                    .font(.system(size: isSummary ? 23 : 17, weight: .bold, design: .rounded))
                    .foregroundColor(color)
                if isSummary {
                    Text("平均学分绩点")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundColor(color.opacity(0.7))
                }
            }
        }
    }
}

// MARK: - 单门课程卡片

struct GradeCard: View
{
    let grade: Grade
    var onToggleGPA: (() -> Void)?

    private var included: Bool { onToggleGPA == nil || grade.countsTowardGPA }
    private var color: Color { included ? gpaColor(grade.gpa) : .gray }

    var body: some View
    {
        VStack(alignment: .leading, spacing: 7)
        {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                if grade.isPinned == true, onToggleGPA != nil {
                    Image(systemName: "pin.fill").font(.caption2).foregroundStyle(.tint)
                        .accessibilityLabel("已置顶")
                }
                Text(grade.kcmc)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.trailing, onToggleGPA == nil ? 0 : 30)
            .frame(maxWidth: .infinity, minHeight: 36, alignment: .topLeading)

            GPARing(gpa: grade.gpa, color: color)
                .frame(width: 56, height: 56)
                .frame(maxWidth: .infinity)

            HStack {
                metric("成绩", grade.cj, color)
                Spacer(minLength: 4)
                metric("学分", grade.xf, included ? .primary : .secondary)
            }
            .padding(.horizontal, 4)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .academicCard(padding: 11)
        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(alignment: .topTrailing) {
            if let onToggleGPA {
                Button(action: onToggleGPA) {
                    Image(systemName: included ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(included ? color : .secondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(included ? "从统计和下载中排除" : "计入统计和下载")
                .accessibilityValue(included ? "已勾选" : "未勾选")
            }
        }
        .animation(.easeInOut(duration: 0.2), value: included)
    }

    private func metric(_ label: String, _ value: String, _ color: Color) -> some View
    {
        VStack(spacing: 1) {
            Text(value)
                .font(.system(size: 17, weight: .bold, design: .rounded))
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
    }
}

// MARK: - 顶部汇总卡片

struct GradeSummaryCard: View
{
    /// 仅传入已勾选的课程
    let includedGrades: [Grade]
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View
    {
        let stats = GradeStatistics(includedGrades)
        VStack(spacing: 12)
        {
            GPARing(gpa: stats.gpa, color: summaryGpaColor(stats.gpa), isSummary: true)
                .frame(width: 108, height: 108)

            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: 14))
                : AnyLayout(HStackLayout(spacing: 0))
            layout {
                metric("平均分", stats.averageScore.map { String(format: "%.2f", $0) })
                metric("加权平均分", stats.weightedScore.map { String(format: "%.2f", $0) })
                metric("记录课程", "\(stats.courseCount) 门")
                metric("总学分", String(format: "%.1f", stats.totalCredits))
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .academicCard(padding: 13)
        .padding(.horizontal, 16)
    }

    private func metric(_ title: String, _ value: String?) -> some View
    {
        VStack(spacing: 4)
        {
            Text(value ?? "—")
                .font(.system(.title2, design: .rounded, weight: .bold))
                .foregroundStyle(value == nil ? .secondary : .primary)
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}
