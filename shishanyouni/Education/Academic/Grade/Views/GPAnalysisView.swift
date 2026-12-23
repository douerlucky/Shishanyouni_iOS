import SwiftUI
import Charts

// MARK: - GPA Analysis View

struct GPAnalysisView: View
{
    let sections: [AcademicSection]
    /// 当前学期筛选范围：分析页显式展示，避免把单学期/搜索子集误读成总绩点。
    let scope: AcademicScope
    let totalCourseCount: Int?
    @EnvironmentObject var iapStore: IAPStore
    @AppStorage(PreferenceKey.showCampusPassFeatures) private var showCampusPassFeatures = true

    var body: some View
    {
        Group
        {
            if !showCampusPassFeatures || !iapStore.hasActiveSubscription
            {
                SubscriptionView()
            }
            else
            {
                let vm = GPAnalysisViewModel(sections: sections)
                if vm.semesters.isEmpty
                {
                    ContentUnavailableView("暂无校内课程成绩", systemImage: "chart.bar.xaxis",
                        description: Text("请先导入并勾选要分析的课程。"))
                }
                else
                {
                    GradeAnalysisContent(vm: vm, scope: scope, totalCourseCount: totalCourseCount)
                }
            }
        }
        .navigationTitle("GPA 分析")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .background(Color(uiColor: .systemGroupedBackground))
    }
}

private struct GradeAnalysisContent: View
{
    @Environment(\.colorStyle) private var colorStyle
    let vm: GPAnalysisViewModel
    let scope: AcademicScope
    let totalCourseCount: Int?

    var body: some View
    {
        ScrollView
        {
            VStack(spacing: 16)
            {
                VStack(spacing: 4)
                {
                    Label(scope.caption, systemImage: "line.3.horizontal.decrease.circle")
                        .font(.subheadline.weight(.semibold))
                    Text("仅统计当前范围内已勾选的校内课程；列表搜索词不影响统计范围。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal)
                .accessibilityElement(children: .combine)
                overallSummaryCard
                gpaTrendChart
                creditPerSemesterChart
                scoreDistributionChart
            }
            .padding(.vertical)
        }
    }

    // MARK: - Overall Summary

    private var overallSummaryCard: some View
    {
        HStack(spacing: 0)
        {
            VStack(spacing: 4)
            {
                Text(vm.overall.gpaText)
                    .font(.system(size: 36, weight: .bold, design: .rounded))
                    .foregroundColor(vm.overall.hasGPA ? summaryGpaColor(vm.overall.gpa) : .secondary)
                Text("平均学分绩点")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity)

            Divider().frame(height: 50)

            VStack(spacing: 4)
            {
                Text(String(format: "%.1f", vm.overall.totalCredits))
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .foregroundColor(.blue)
                Text("已计入学分")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity)

            Divider().frame(height: 50)

            VStack(spacing: 4)
            {
                Text(vm.overall.includedCourseText(total: totalCourseCount ?? vm.overall.courseCount))
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .foregroundColor(.orange)
                Text("已计入课程")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity)
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
        )
        .padding(.horizontal)
    }

    // MARK: - GPA Trend Chart

    private var gpaTrendChart: some View
    {
        VStack(alignment: .leading, spacing: 12)
        {
            Label("绩点趋势", systemImage: "chart.line.uptrend.xyaxis")
                .font(.headline)
                .padding(.horizontal)

            if vm.semesters.count < 2
            {
                Text("需要至少 2 个学期才可展示趋势图")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 30)
            }
            else
            {
                Chart(vm.semesters, id: \.period)
                { semester in
                    LineMark(
                        x: .value("学期", semester.period.title),
                        y: .value("绩点", semester.stats.gpa)
                    )
                    .foregroundStyle(colorStyle.resolve(.blue).gradient)
                    .lineStyle(StrokeStyle(lineWidth: 3))

                    PointMark(
                        x: .value("学期", semester.period.title),
                        y: .value("绩点", semester.stats.gpa)
                    )
                    .foregroundStyle(colorStyle.resolve(.blue))
                    .annotation(position: .top)
                    {
                        Text(String(format: "%.2f", semester.stats.gpa))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(colorStyle.resolve(.blue))
                    }
                }
                .chartYScale(domain: 0...4.0)
                .chartXAxis
                {
                    AxisMarks(values: .automatic) { _ in
                        AxisValueLabel()
                            .font(.system(size: 10))
                    }
                }
                .chartYAxis
                {
                    AxisMarks(values: [0, 1, 2, 3, 4])
                    {
                        AxisValueLabel()
                            .font(.system(size: 10))
                    }
                }
                .frame(height: 220)
                .padding(.horizontal, 8)
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
        )
        .padding(.horizontal)
    }

    // MARK: - Credits Per Semester

    private var creditPerSemesterChart: some View
    {
        VStack(alignment: .leading, spacing: 12)
        {
            Label("学期学分", systemImage: "chart.bar.fill")
                .font(.headline)
                .padding(.horizontal)

            Chart(vm.semesters, id: \.period)
            { semester in
                BarMark(
                    x: .value("学期", semester.period.title),
                    y: .value("学分", semester.stats.totalCredits)
                )
                .foregroundStyle(.orange.gradient)
                .annotation(position: .top)
                {
                    Text(String(format: "%.0f", semester.stats.totalCredits))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(.secondary)
                }
            }
            .chartXAxis
            {
                AxisMarks(values: .automatic) { _ in
                    AxisValueLabel()
                        .font(.system(size: 10))
                }
            }
            .frame(height: 180)
            .padding(.horizontal, 8)
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
        )
        .padding(.horizontal)
    }

    // MARK: - Score Distribution

    private var scoreDistributionChart: some View
    {
        VStack(alignment: .leading, spacing: 12)
        {
            Label("分数段分布", systemImage: "chart.bar.xaxis.ascending")
                .font(.headline)
                .padding(.horizontal)

            if vm.distribution.allSatisfy({ $0.count == 0 })
            {
                Text("无百分制成绩数据")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 30)
            }
            else
            {
                Chart(vm.distribution, id: \.range)
                { item in
                    BarMark(
                        x: .value("分数段", item.range),
                        y: .value("门数", item.count)
                    )
                    .foregroundStyle(barColor(for: item.range).gradient)
                    .annotation(position: .top)
                    {
                        Text("\(item.count)")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(.secondary)
                    }
                }
                .chartXAxis
                {
                    AxisMarks(values: .automatic)
                    {
                        AxisValueLabel()
                            .font(.system(size: 9))
                    }
                }
                .frame(height: 180)
                .padding(.horizontal, 8)
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
        )
        .padding(.horizontal)
    }

    // MARK: - Helpers

    private func barColor(for range: String) -> Color
    {
        if range.hasSuffix("(A)") { return .green }
        if range.hasSuffix("(B)") { return .blue }
        if range.hasSuffix("(C)") { return .orange }
        if range.hasSuffix("(D)") { return .yellow }
        return .red
    }
}
