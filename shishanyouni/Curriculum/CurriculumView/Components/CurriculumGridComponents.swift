import Combine
import SwiftUI
import UIKit

extension View
{
    func curriculumGlassPanel() -> some View
    {
        optionalLiquidGlass(in: Capsule(), fallback: Color(.secondarySystemBackground).opacity(0.5))
    }
}

// 星期头

struct WeekHeaderView: View
{
    @Environment(\.colorStyle) private var colorStyle
    /// 未设置开学日期时为空，日期列显示占位符。
    let dates: [Date]
    private let calendar = Calendar.school

    var body: some View
    {
        HStack(spacing: 0)
        {
            ForEach(0 ..< 7, id: \.self)
            { index in
                let date = dates.indices.contains(index) ? dates[index] : nil
                let isToday = date.map { calendar.isDateInToday($0) } ?? false
                VStack(spacing: 4)
                {
                    Text(Weekday.short[index])
                        .font(.system(size: 13, weight: isToday ? .bold : .medium, design: .rounded))
                        .foregroundColor(isToday ? .white : .secondary)
                        .appTextOpacity()
                        .frame(maxWidth: .infinity)
                    Text(date.map { "\(calendar.component(.day, from: $0))" } ?? "—")
                        .font(.system(size: 10, weight: isToday ? .bold : .regular, design: .rounded))
                        .foregroundColor(isToday ? .white : .secondary)
                        .appTextOpacity()
                }
                .padding(.vertical, 8)
                .background
                {
                    // 保留系统蓝的状态语义，但不在玻璃下面另铺蓝色实底。
                    if isToday
                    {
                        Color.clear
                            .optionalLiquidGlass(
                                allowsNesting: true,
                                in: Capsule(),
                                tint: colorStyle.resolve(appActionBlue),
                                fallback: colorStyle.resolve(appActionBlue)
                            )
                    }
                    else
                    {
                        Capsule().fill(Color.clear)
                    }
                }
            }
        }
    }

}

// CourseGridView
// 每天一个 VStack，按统一的显示顺序渲染：1–4 节、中午、5–8 节、晚上、9–12 节。
// 课程起始节次渲染课程卡片，跳过后续被占节次
// 空白节次渲染空白格子
// 所有元素在同一个vstack里，同一层级无任何重叠
// 课程卡片内部用background 没有ZStack了

struct CourseGridView: View
{
    let courses: [Course]
    let nowdisplayWeek: Int
    let fontScale: Double
    let visiblePeriods: [Int]
    let isExporting: Bool

    var onDeleteCourse: ((Course) -> Void)?
    var onEditCourse: ((Course) -> Void)?
    var onLongPressEmptyCell: ((Int, Int) -> Void)?
    var onAddCourseFromCard: ((Course) -> Void)?
    /// 课程卡片把整个冲突组一并交回父 View，父 View 负责持久化 priority。
    var onSetCoursePriority: ((Course, [Course]) -> Void)?
    @Environment(\.colorStyle) private var colorStyle

    init(
        courses: [Course],
        nowdisplayWeek: Int,
        fontScale: Double = 1.0,
        visiblePeriods: [Int] = CurriculumClassSchedule.displayOrder,
        isExporting: Bool = false,
        onDeleteCourse: ((Course) -> Void)? = nil,
        onEditCourse: ((Course) -> Void)? = nil,
        onLongPressEmptyCell: ((Int, Int) -> Void)? = nil,
        onAddCourseFromCard: ((Course) -> Void)? = nil,
        onSetCoursePriority: ((Course, [Course]) -> Void)? = nil
    )
    {
        self.courses = courses
        self.nowdisplayWeek = nowdisplayWeek
        self.fontScale = fontScale
        self.visiblePeriods = visiblePeriods
        self.isExporting = isExporting
        self.onDeleteCourse = onDeleteCourse
        self.onEditCourse = onEditCourse
        self.onLongPressEmptyCell = onLongPressEmptyCell
        self.onAddCourseFromCard = onAddCourseFromCard
        self.onSetCoursePriority = onSetCoursePriority
    }

    var body: some View
    {
        HStack(spacing: 0)
        {
            ForEach(1 ... 7, id: \.self)
            { day in
                let dayCourses = coursesForDay(day)
                // 把day传进去，这样空白格子的day一定是正确的
                let slots = buildSlots(day: day, dayCourses: dayCourses)

                VStack(spacing: 0)
                {
                    ForEach(slots, id: \.id)
                    { slot in
                        switch slot.kind
                        {
                        case let .course(course, conflicts):
                            courseCardView(course: course, conflicts: conflicts)

                        case let .empty(emptyDay, period):
                            emptyCellView(day: emptyDay, period: period)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    // MARK: - Slot 数据结构

    struct RenderSlot: Identifiable
    {
        let id: String
        let kind: SlotKind
    }

    enum SlotKind
    {
        /// winner 全宽显示，conflicts 为同时段被压住的课程（不渲染卡片，仅 Preview 展示）
        case course(Course, conflicts: [Course])
        case empty(day: Int, period: Int)
    }

    private func coursesForDay(_ day: Int) -> [Course]
    {
        return courses.filter { $0.hasScheduledTime && $0.day == day && $0.parsedWeeks.contains(nowdisplayWeek) }
    }

    // 按正式显示顺序扫描，生成渲染列表。
    // day从外层ForEach传入，保证空白格子的day永远正确
    private func buildSlots(day: Int, dayCourses: [Course]) -> [RenderSlot]
    {
        // 将冲突解析结果映射到 startPeriod
        // key = 胜者的 start，value = (winner, [conflicts])
        var startMap: [Int: (Course, [Course])] = [:]
        let resolved = CurriculumClassSchedule.resolveConflicts(forDay: dayCourses)
        for (winner, conflicts) in resolved
        {
            startMap[winner.start] = (winner, conflicts)
        }

        var slots: [RenderSlot] = []
        var displayIndex = 0

        while displayIndex < visiblePeriods.count
        {
            let period = visiblePeriods[displayIndex]

            if let (winner, conflicts) = startMap[period]
            {
                slots.append(RenderSlot(
                    id: "c_\(winner.id)_\(period)",
                    kind: .course(winner, conflicts: conflicts)
                ))
                let span = CurriculumClassSchedule.displayPeriods(
                        start: winner.start,
                        end: winner.endPeriod
                    )
                    .filter(visiblePeriods.contains)
                    .count
                guard span > 0
                else
                {
                    displayIndex += 1
                    continue
                }
                displayIndex += span
            }
            else
            {
                slots.append(RenderSlot(
                    id: "e_\(day)_\(period)",
                    kind: .empty(day: day, period: period)
                ))
                displayIndex += 1
            }
        }

        return slots
    }

    // 两种格子都通过同一层玻璃调节底板透明度。导出图片没有实时背景，使用静态配色。
    @ViewBuilder
    private func cellBackground(tint: Color? = nil) -> some View
    {
        let fallback = tint ?? Color(.systemGray6).opacity(0.4)
        if isExporting {
            RoundedRectangle(cornerRadius: 12).fill(fallback).componentBackgroundOpacity()
        } else {
            Color.clear.optionalLiquidGlass(cornerRadius: 12, tint: tint, fallback: fallback)
        }
    }

    // 空白格子

    @ViewBuilder
    private func emptyCellView(day: Int, period: Int) -> some View
    {
        cellBackground()
            .frame(height: CurriculumLayout.cellHeight(for: fontScale))
            .padding(1)
            .contentShape(Rectangle())
            .contextMenu
            {
                Button
                {
                    onLongPressEmptyCell?(day, period)
                } label: {
                    Label("添加课程", systemImage: "plus.circle")
                }
            } preview: {
                emptyCellPreview(day: day, period: period)
            }
    }

    @ViewBuilder
    private func emptyCellPreview(day: Int, period: Int) -> some View
    {
        emptyCellPreviewContent(day: day, period: period)
            .optionalLiquidGlass(
                in: RoundedRectangle(cornerRadius: 22, style: .continuous),
                fallback: Color(uiColor: .secondarySystemBackground)
            )
            .environment(\.isInsideLiquidGlassSurface, false)
    }

    private func emptyCellPreviewContent(day: Int, period: Int) -> some View
    {
        VStack(spacing: 4)
        {
            Image(systemName: "plus.circle.fill")
                .font(.largeTitle)
                .foregroundColor(colorStyle.resolve(appActionBlue))
            Text("\(Weekday.title(for: day) ?? "—") \(CurriculumClassSchedule.displayName(for: period))")
                .font(.headline)
        }
        .padding(20)
    }

    // MARK: - 课程卡片

    @ViewBuilder
    private func courseCardView(course: Course, conflicts: [Course] = []) -> some View
    {
        // 时段设置隐藏中午或晚上后，课程卡片也必须只占可见行的高度，
        // 否则跨过该时段的课程会与后面的网格错位。
        let spans = CGFloat(max(
            CurriculumClassSchedule.displayPeriods(
                start: course.start,
                end: course.endPeriod
            )
            .filter(visiblePeriods.contains)
            .count,
            1
        ))
        let cellHeight = CurriculumLayout.cellHeight(for: fontScale)
        let cardHeight = spans * cellHeight + (spans - 1) * 2
        let color = colorStyle.courseColor(for: course)
        let scale = CurriculumLayout.scale(fontScale)

        VStack(spacing: 4 * scale)
        {
            Spacer(minLength: 2 * scale)

            Text(course.displayName)
                .font(.system(size: CurriculumTypography.courseName * scale, weight: .bold))
                .foregroundColor(.white)
                .lineLimit(4)
                .minimumScaleFactor(0.7)
                .multilineTextAlignment(.center)
                .appTextOpacity()
                .frame(maxWidth: .infinity, alignment: .center)

            // 极紧凑的单节格优先保留课程名；完整信息仍可在长按预览中查看。
            if cardHeight >= 55, let room = course.room
            {
                HStack(alignment: .center, spacing: 2 * scale)
                {
                    Image(systemName: "location.fill")
                        // 图标随缩小比例变化，放大时最多保持 100% 的尺寸。
                        .font(.system(size: CurriculumTypography.courseDetail * min(scale, 1)))
                    Text(room)
                        .lineLimit(2)
                        .minimumScaleFactor(0.6)
                        .multilineTextAlignment(.center)
                        .appTextOpacity()
                }
                .font(.system(size: CurriculumTypography.courseDetail * scale))
                .foregroundColor(.white)
                .frame(maxWidth: .infinity, alignment: .center)
            }

            if cardHeight >= 55, let teacher = course.teacher
            {
                HStack(alignment: .center, spacing: 2 * scale)
                {
                    Image(systemName: "person.fill")
                        .font(.system(size: CurriculumTypography.courseDetail * min(scale, 1)))
                    Text(teacher)
                        .lineLimit(2)
                        .minimumScaleFactor(0.6)
                        .multilineTextAlignment(.center)
                        .appTextOpacity()
                }
                .font(.system(size: CurriculumTypography.courseDetail * scale))
                .foregroundColor(.white)
                .frame(maxWidth: .infinity, alignment: .center)
            }
            Spacer(minLength: 2 * scale)
        }
        .foregroundColor(.white)
        .padding(.horizontal, 2)
        .frame(maxWidth: .infinity)
        .frame(height: cardHeight)

        .clipShape(RoundedRectangle(cornerRadius: 12))
        .background { cellBackground(tint: color) }
        .overlay(alignment: .topTrailing)
        {
            if !conflicts.isEmpty
            {
                Text("\(conflicts.count + 1)")
                    .font(.system(size: CurriculumTypography.courseDetail * scale, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 16 * scale, height: 16 * scale)
                    .background(Circle().fill(Color.orange))
                    .padding(4 * scale)
            }
        }

        .padding(1)
        .contentShape(Rectangle())

        .contextMenu
        {
            if !conflicts.isEmpty
            {
                let conflictGroup = [course] + conflicts
                Menu
                {
                    ForEach(conflictGroup)
                    { candidate in
                        Button
                        {
                            onSetCoursePriority?(candidate, conflictGroup)
                        } label: {
                            Label(
                                candidate.displayName,
                                systemImage: candidate.displayPriority == 1 ? "checkmark.star.fill" : "star"
                            )
                        }
                    }
                } label: {
                    Label("优先显示课程", systemImage: "star")
                }
            }

            Button
            {
                onEditCourse?(course)
            } label: {
                Label("编辑", systemImage: "pencil")
            }

            Button
            {
                onAddCourseFromCard?(course)
            } label: {
                Label("添加课程", systemImage: "plus.circle")
            }

            Button(role: .destructive)
            {
                onDeleteCourse?(course)
            } label: {
                Label("删除", systemImage: "trash")
            }
        } preview: {
            CourseCardPreview(course: course, week: nowdisplayWeek, color: color, conflicts: conflicts)
        }
    }

}

// 让课表和所有课程共用取色入口，Core 无需依赖 Course。
extension ColorStyle
{
    func courseColor(for course: Course) -> Color
    {
        CoursePalette.color(index: course.colorRandom, customHex: course.customColorHex, palette: palette)
    }
}

// MARK: - 长按课程卡片预览

struct CourseCardPreview: View
{
    let course: Course
    let week: Int
    let color: Color
    var conflicts: [Course] = []

    var body: some View
    {
        VStack(spacing: 0)
        {
            previewRow(course)
            ForEach(conflicts) { other in
                Divider().padding(.horizontal, 20)
                previewRow(other, isConflict: true)
            }
        }
        .foregroundStyle(.white)
        .background(color)
    }

    private func previewRow(_ course: Course, isConflict: Bool = false) -> some View
    {
        HStack(spacing: 16)
        {
            VStack(alignment: .center, spacing: 6)
            {
                Text("第 \(week) 周")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                Text(CurriculumClassSchedule.periodText(
                    start: course.start,
                    end: course.endPeriod
                ))
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                Text(Weekday.title(for: course.day) ?? "未排课")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
            }
            .frame(width: 72)
            .padding(.vertical, 4)

            if isConflict
            {
                Rectangle()
                    .fill(Color.secondary.opacity(0.25))
                    .frame(width: 1)
                    .padding(.vertical, 4)
            }

            VStack(alignment: .leading, spacing: 8)
            {
                if isConflict
                {
                    Label("同时段其他课程", systemImage: "square.on.square")
                        .font(.system(size: 12))
                }
                Text(course.displayName)
                    .font(.system(size: 17, weight: .bold))
                    .lineLimit(2)

                if course.displayName != course.name
                {
                    Text(course.name)
                        .font(.system(size: 12))
                        .lineLimit(1)
                }
                if let room = course.room, !room.isEmpty
                {
                    Label(room, systemImage: "location.fill")
                        .font(.system(size: 14, weight: .medium))
                }
                if let teacher = course.teacher, !teacher.isEmpty
                {
                    Label(teacher, systemImage: "person.fill")
                        .font(.system(size: 14, weight: .medium))
                }
                if let assessmentMethod = course.assessmentMethod,
                   !assessmentMethod.isEmpty
                {
                    Label(assessmentMethod, systemImage: "checkmark.seal.fill")
                        .font(.system(size: 13, weight: .medium))
                }
                if course.isManual
                {
                    Label("手动添加", systemImage: "hand.tap.fill")
                        .font(.system(size: 12))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        .frame(width: 320)

    }
}

struct TimeCurriculumView: View
{
    @Environment(\.colorStyle) private var colorStyle
    let fontScale: Double
    let visiblePeriods: [Int]

    init(
        fontScale: Double = 1.0,
        visiblePeriods: [Int] = CurriculumClassSchedule.displayOrder
    )
    {
        self.fontScale = fontScale
        self.visiblePeriods = visiblePeriods
    }

    @State private var now = Date()
    private let timer = Timer.publish(every: 30, on: .main, in: .common).autoconnect()

    private var classPeriods: [CurriculumClassPeriod]
    {
        visiblePeriods.compactMap { CurriculumClassSchedule.period(number: $0) }
    }

    var body: some View
    {
        VStack(spacing: 0)
        {
            let current = CurriculumClassSchedule.highlightedPeriod(at: now, visible: visiblePeriods)
            ForEach(classPeriods)
            { period in
                periodRow(period, isCurrent: current == period.number)
            }
        }
        .optionalLiquidGlass(
            in: Capsule(),
            fallback: Color(.secondarySystemBackground).opacity(0.85)
        )
        .onReceive(timer)
        { input in
            now = input
        }
    }

    @ViewBuilder
    private func periodRow(_ period: CurriculumClassPeriod, isCurrent: Bool) -> some View
    {
        let scale = CurriculumLayout.scale(fontScale)

        VStack(spacing: 2 * scale)
        {
            Text(period.title)
                .font(.system(
                    size: (CurriculumClassSchedule.isExtraPeriod(period.number)
                        ? CurriculumTypography.extraPeriodTitle
                        : CurriculumTypography.periodTitle) * scale,
                    weight: isCurrent ? .bold : .medium,
                    design: .rounded
                ))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .foregroundColor(isCurrent ? .white : .secondary)
            Text(period.startTime)
                .font(.system(size: CurriculumTypography.periodTime * scale, weight: .regular, design: .rounded))
                .foregroundColor(isCurrent ? .white : .secondary)
            Text(period.endTime)
                .font(.system(size: CurriculumTypography.periodTime * scale, weight: .regular, design: .rounded))
                .foregroundColor(isCurrent ? .white : .secondary)
        }
        .frame(
            maxWidth: .infinity,
            minHeight: CurriculumLayout.cellHeight(for: fontScale),
            maxHeight: CurriculumLayout.cellHeight(for: fontScale)
        )
        .padding(.horizontal, 2)
        .padding(.vertical, 1)
        .appTextOpacity()
        // 当前节与整条时间轴共用 Capsule 轮廓，首节和末节不会出现直角边。
        // 状态颜色通过系统 tint 提供，玻璃浓淡仍跟随系统。
        .background
        {
            if isCurrent
            {
                Color.clear
                    .optionalLiquidGlass(
                        allowsNesting: true,
                        in: Capsule(),
                        tint: colorStyle.resolve(appActionBlue),
                        fallback: colorStyle.resolve(appActionBlue)
                    )
            }
            else
            {
                Capsule().fill(Color.clear)
            }
        }
    }
}

#Preview
{
    CurriculumView()
        .environmentObject(User())
        .environmentObject(IAPStore.preview(hasActiveSubscription: true))
}
