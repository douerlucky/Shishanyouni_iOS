//
//  ScheduleWidget.swift
//  ScheduleWidget
//
//  Created by douer_lucky on 2026/4/23.
//

import WidgetKit
import SwiftUI
import UIKit

//保存某个时间点要显示的数据
struct SimpleEntry: TimelineEntry
{
    let date: Date
    let currentWeek: Int
    let semesterLabel: String
    let currentMonth: Int
    let weekDates: [Int] // 周一到周日日期
    let todayIndex: Int // 周一=1 ... 周日=7
    let currentPeriod: Int?
    let weeklyCourses: [WidgetCourse]
    let backgroundFilename: String
    let backgroundOpacity: Double
    let isCampusPassActive: Bool
    let imageColorPalette: String
}

//告诉系统什么时候生成数据
struct Provider: TimelineProvider
{
    func placeholder(in context: Context) -> SimpleEntry
    {
        SimpleEntry(
            date: Date(),
            currentWeek: 1,
            semesterLabel: "",
            currentMonth: 1,
            weekDates: [1, 2, 3, 4, 5, 6, 7],
            todayIndex: 1,
            currentPeriod: nil,
            weeklyCourses: [],
            backgroundFilename: "",
            backgroundOpacity: 0.2,
            isCampusPassActive: false,
            imageColorPalette: ""
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (SimpleEntry) -> ())
    {
        completion(buildEntry(at: Date()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SimpleEntry>) -> ())
    {
        let now = Date()
        let expiration = IAPWidgetShared.nextExpirationDate(after: now)
        let dates = ScheduleWidgetTimeline.entryDates(now: now, subscriptionExpiration: expiration)
        let entries = dates.map { buildEntry(at: $0) }
        let reloadDate = ScheduleWidgetTimeline.reloadDate(now: now, entryDates: dates, subscriptionExpiration: expiration)
        completion(Timeline(entries: entries, policy: .after(reloadDate)))
    }

    private func buildEntry(at date: Date) -> SimpleEntry
    {
        let courses = CurriculumWidgetShared.loadCourses()
        let semesterStartDate = CurriculumWidgetShared.semesterStartDate()
        let calculatedWeek = CurriculumWidgetShared.calculatedWeek(at: date)
        let week = calculatedWeek ?? CurriculumWidgetShared.currentWeek()
        let isCurrentTeachingWeek = calculatedWeek != nil || semesterStartDate == nil
        let calendar = Calendar.school
        let firstDay = isCurrentTeachingWeek ? TeachingWeek.monday(of: date) : CurriculumWidgetShared.weekStartDate(for: week)
        let monday = firstDay ?? TeachingWeek.monday(of: date) ?? date
        let month = calendar.component(.month, from: monday)
        let dates = (0..<7).map { offset in
            calendar.date(byAdding: .day, value: offset, to: monday).map { calendar.component(.day, from: $0) } ?? 0
        }
        let today = isCurrentTeachingWeek ? Weekday.number(on: date, calendar: calendar) : 0
        let period = isCurrentTeachingWeek ? CurriculumClassSchedule.highlightedPeriod(at: date) : nil
        let semesterLabel = CurriculumWidgetShared.semesterLabel()
        let (bgName, bgOpacity) = CurriculumWidgetShared.backgroundMetadata()
        // 按 entry 自身的时间读状态：过期后生成的 entry 会立即切到 locked，而不是沿用 now 的状态。
        let isCampusPassActive = IAPWidgetShared.loadStatus(at: date).isActive

        let weeklyCourses = courses
            .filter { $0.weekList.contains(week) }
            .sorted
            {
                if $0.day != $1.day { return $0.day < $1.day }
                return $0.start < $1.start
            }

        return SimpleEntry(
            date: date,
            currentWeek: week,
            semesterLabel: semesterLabel,
            currentMonth: month,
            weekDates: dates,
            todayIndex: today,
            currentPeriod: period,
            weeklyCourses: weeklyCourses,
            backgroundFilename: bgName,
            backgroundOpacity: bgOpacity,
            isCampusPassActive: isCampusPassActive,
            imageColorPalette: PaletteTheme.effectiveValue(
                WidgetAppGroup.defaults?.string(forKey: PaletteTheme.storageKey) ?? "",
                selectionID: WidgetAppGroup.defaults?.string(forKey: PaletteTheme.selectionKey) ?? "",
                hasCampusPass: isCampusPassActive
            )
        )
    }

}

struct ScheduleWidgetEntryView: View
{
    var entry: Provider.Entry
    @Environment(\.widgetRenderingMode) private var widgetRenderingMode

    private let periodOrder = CurriculumClassSchedule.displayOrder
    private let rowSpacing: CGFloat = 1.5
    private let columnSpacing: CGFloat = 2
    private let periodColumnWidth: CGFloat = 20
    
    private var isAccentedMode: Bool
    {
        if #available(iOS 17.0, *)
        {
            return widgetRenderingMode == .accented
        }
        return false
    }

    private var periodCount: Int { periodOrder.count }

    var body: some View
    {
        GeometryReader
        { geo in
            ZStack(alignment: .topLeading)
            {
                backgroundImageView(in: geo.size)
                // 在系统 accented/Liquid Glass 渲染下，增加轻微覆盖以保证可读性
                if isAccentedMode
                {
                    Color.black.opacity(0.12)
                }

                let horizontalPadding: CGFloat = 8
                let verticalPadding: CGFloat = 6
                let topBarHeight: CGFloat = 18
                let headerHeight: CGFloat = 30
                let availableHeight = max(
                    geo.size.height - verticalPadding * 2 - topBarHeight - headerHeight - 3,
                    108
                )
                let cellHeight = max(
                    (availableHeight - rowSpacing * CGFloat(periodCount - 1)) / CGFloat(periodCount),
                    5
                )

                VStack(alignment: .center, spacing: 3)
                {
                    HStack
                    {
                        Spacer()
                        Text(entry.semesterLabel.isEmpty
                             ? "第 \(entry.currentWeek) 周"
                             : "\(entry.semesterLabel) · 第 \(entry.currentWeek) 周")
                            .font(.system(size: 12, weight: .bold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        Spacer()
                    }
                    .frame(height: topBarHeight)

                    HStack(spacing: 0)
                    {
                        Text("\(entry.currentMonth)月")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundColor(.secondary)
                            .frame(width: periodColumnWidth, height: headerHeight, alignment: .center)
                            .widgetAccentable()

                        ForEach(1 ... 7, id: \.self)
                        { day in
                            let isToday = day == entry.todayIndex
                            VStack(spacing: 1)
                            {
                                Text(Weekday.short[day - 1])
                                    .font(.system(size: 8, weight: isToday ? .bold : .medium))
                                    .foregroundColor(isToday ? .white : .secondary)
                                Text("\(entry.weekDates[safe: day - 1] ?? 0)")
                                    .font(.system(size: 6, weight: isToday ? .bold : .regular))
                                    .foregroundColor(isToday ? .white : .secondary)
                            }
                            .frame(maxWidth: .infinity, minHeight: headerHeight, maxHeight: headerHeight)
                            .background(isToday ? Capsule().fill(Color.blue) : Capsule().fill(Color.clear))
                            .widgetAccentable()
                        }
                    }
                    .padding(.horizontal, 4)
                    .background(
                        Capsule()
                            .fill(isAccentedMode ? Color.white.opacity(0.12) : Color.gray.opacity(0.08))
                    )
                    .clipShape(Capsule())

                    HStack(spacing: 0)
                    {
                        VStack(spacing: rowSpacing)
                        {
                            ForEach(periodOrder, id: \.self)
                            { period in
                                let isCurrent = entry.currentPeriod == period
                                Text(CurriculumClassSchedule.timeAxisTitle(for: period))
                                    .font(.system(
                                        size: CurriculumClassSchedule.isExtraPeriod(period) ? 6 : 7,
                                        weight: isCurrent ? .bold : .medium
                                    ))
                                    .foregroundColor(isCurrent ? .white : .secondary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                                    .frame(width: periodColumnWidth, height: cellHeight)
                                    .background(
                                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                                            .fill(isCurrent ? Color.blue : Color.clear)
                                    )
                                    .widgetAccentable()
                            }
                        }
                        .background(isAccentedMode ? Color.white.opacity(0.10) : Color.gray.opacity(0.08))
                        .clipShape(Capsule())
                        

                        HStack(spacing: columnSpacing)
                        {
                            ForEach(1 ... 7, id: \.self)
                            { day in
                                dayColumn(day: day, cellHeight: cellHeight, availableHeight: availableHeight)
                            }
                        }
                        .padding(.leading, 4.5)
                    }
                }
                .padding(.horizontal, horizontalPadding)
                .padding(.vertical, verticalPadding)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
        }
    }

    @ViewBuilder
    private func backgroundImageView(in size: CGSize) -> some View
    {
        if let image = loadSharedBackgroundImage(filename: entry.backgroundFilename)
        {
            Group
            {
                if #available(iOS 18.0, *), isAccentedMode
                {
                    Image(uiImage: image)
                        .resizable()
                        .widgetAccentedRenderingMode(.accentedDesaturated)
                        .scaledToFill()
                }
                else
                {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                }
            }
            .frame(width: size.width, height: size.height)
            .clipped()
            .opacity(entry.backgroundOpacity)
        }
        else
        {
            (isAccentedMode ? Color.white.opacity(0.08) : Color.clear)
                .frame(width: size.width, height: size.height)
        }
    }

    private func loadSharedBackgroundImage(filename: String) -> UIImage?
    {
        guard !filename.isEmpty,
              let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: WidgetAppGroup.identifier)
        else
        {
            return nil
        }
        let fileURL = dir.appendingPathComponent(filename)
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return UIImage(data: data)
    }

    @ViewBuilder
    private func dayColumn(day: Int, cellHeight: CGFloat, availableHeight: CGFloat) -> some View
    {
        let dayCourses = CurriculumClassSchedule.resolveConflicts(
            forDay: entry.weeklyCourses.filter { $0.day == day }
        ).map(\.winner)
            .filter { periodOrder.contains($0.start) && periodOrder.contains($0.endPeriod) }

        ZStack(alignment: .top)
        {
            VStack(spacing: rowSpacing)
            {
                ForEach(periodOrder, id: \.self)
                { _ in
                    emptyCell(cellHeight: cellHeight)
                }
            }

            ForEach(dayCourses)
            { course in
                courseCell(course: course, cellHeight: cellHeight)
                    .offset(y: yOffset(for: course, cellHeight: cellHeight))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: availableHeight, alignment: .top)
    }

    private func yOffset(for course: WidgetCourse, cellHeight: CGFloat) -> CGFloat
    {
        let index = periodOrder.firstIndex(of: course.start) ?? 0
        return CGFloat(index) * (cellHeight + rowSpacing)
    }

    @ViewBuilder
    private func emptyCell(cellHeight: CGFloat) -> some View
    {
        RoundedRectangle(cornerRadius: 4)
            .fill(isAccentedMode ? Color.white.opacity(0.08) : Color.gray.opacity(0.14))
            .frame(height: cellHeight)
    }

    @ViewBuilder
    private func courseCell(course: WidgetCourse, cellHeight: CGFloat) -> some View
    {
        let span = max(
            CurriculumClassSchedule.displayPeriods(
                start: course.start,
                end: course.endPeriod
            ).count,
            1
        )
        let height = CGFloat(span) * cellHeight + CGFloat(max(span - 1, 0)) * rowSpacing

        VStack(spacing: 1)
        {
            Text(course.name)
                .font(.system(size: 8, weight: .bold))
                .lineLimit(2)
                .minimumScaleFactor(0.8)
            Text(course.room ?? " ")
                .font(.system(size:6, weight: .medium))
                .lineLimit(2)
        }
        .foregroundColor(.white)
        .frame(maxWidth: .infinity, minHeight: height, maxHeight: height)
        .padding(.horizontal, 1.5)
        .background(
            RoundedRectangle(cornerRadius: 4)
                .fill(isAccentedMode ? Color.white.opacity(0.22) : courseColor(for: course).opacity(0.9))
        )
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .widgetAccentable()
        
    }

    private func courseColor(for course: WidgetCourse) -> Color
    {
        CoursePalette.color(index: course.colorRandom, customHex: course.customColorHex, palette: entry.imageColorPalette)
    }
}

struct ScheduleWidget: Widget
{
    let kind: String = WidgetAppGroup.Kind.curriculum

    var body: some WidgetConfiguration
    {
        StaticConfiguration(kind: kind, provider: Provider())
        { entry in
            if #available(iOS 17.0, *)
            {
                if entry.isCampusPassActive
                {
                    ScheduleWidgetEntryView(entry: entry)
                        .containerBackground(.clear, for: .widget)
                }
                else
                {
                    ScheduleWidgetUnavailableView(
                        title: "校园通行证未生效",
                        subtitle: "开通校园通行证后显示当前周课表。"
                    )
                    .containerBackground(.clear, for: .widget)
                }
                
            }
            else
            {
                if entry.isCampusPassActive
                {
                    ScheduleWidgetEntryView(entry: entry)
                        .padding()
                        .background()
                }
                else
                {
                    ScheduleWidgetUnavailableView(
                        title: "校园通行证未生效",
                        subtitle: "开通校园通行证后显示当前周课表。"
                    )
                    .padding()
                    .background()
                }
            }
        }
        .configurationDisplayName("课表")
        .description("完整显示当周课表")
        .supportedFamilies([.systemLarge])
        .contentMarginsDisabled()
    }

}

private struct ScheduleWidgetUnavailableView: View
{
    let title: String
    let subtitle: String

    var body: some View
    {
        VStack(spacing: 10)
        {
            Image(systemName: "widget.small.badge.plus")
                .font(.system(size: 28, weight: .semibold))
                .foregroundColor(.blue)

            Text(title)
                .font(.system(size: 16, weight: .bold))
                .multilineTextAlignment(.center)

            Text(subtitle)
                .font(.system(size: 12))
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private extension Array
{
    subscript(safe index: Int) -> Element?
    {
        indices.contains(index) ? self[index] : nil
    }
}

#Preview(as: .systemLarge)
{
    ScheduleWidget()
} timeline: {
    SimpleEntry(
        date: .now,
        currentWeek: 8,
        semesterLabel: "25–26 一",
        currentMonth: 4,
        weekDates: [21, 22, 23, 24, 25, 26, 27],
        todayIndex: 4,
        currentPeriod: 9,
        weeklyCourses: [
            WidgetCourse(id: "1", name: "编译原理", day: 2, start: 3, step: 2, room: nil, weekList: [8], colorRandom: 1, customColorHex: nil, isManual: false, priority: nil),
            WidgetCourse(id: "2", name: "智慧农业", day: 5, start: 9, step: 2, room: nil, weekList: [8], colorRandom: 3, customColorHex: nil, isManual: false, priority: nil),
        ],
        backgroundFilename: "",
        backgroundOpacity: 0.2,
        isCampusPassActive: true,
        imageColorPalette: ""
    )
}
