import Combine
import SwiftUI
import UIKit

// MARK: - CurriculumView

struct CurriculumView: View
{
    @EnvironmentObject var user: User
    @EnvironmentObject private var iapStore: IAPStore
    @EnvironmentObject private var curriculumStore: CurriculumStore
    @Environment(\.colorStyle) private var colorStyle
    @State private var showSettings = false
    @State private var showSemesterSetting = false
    @State private var courses: [Course] = []
    /// 未手动翻周时跟随今天。0 和负数表示开学前的周次。
    @State private var selectedWeek: Int?
    @State private var today = Date()
    /// 为空表示跟随当前学期；手选其他学期仅浏览，不改当前学期。
    @State private var displaySemester: CurriculumSemester?
    @State private var lastSeenEffectiveSemester: CurriculumSemester?
    @State private var pendingCurrentSemesterSync = false

    @State private var showSaveSuccess = false
    @State private var backgroundImage: UIImage?

    @State private var addCourseContext: AddCourseContext?
    @State private var editCourseContext: Course?

    // 与 BackgroundSettingView 保持同一默认值；首次选择自定义背景时，课表默认可见。
    // 用户手动关闭后，AppStorage 中保存的 false 仍会优先于这个默认值。
    @AppStorage(PreferenceKey.curriculumBackgroundEnabled) private var curriculumBackgroundEnabled: Bool = true

    @AppStorage(PreferenceKey.showBottomControls) private var showBottomControls: Bool = true
    // Key 名称不变，只是集中在 PreferenceKey 管理；已保存的设置会继续生效。
    @AppStorage(PreferenceKey.scheduleBackgroundImageFilename) private var backgroundImageFilename: String = ""
    @AppStorage(PreferenceKey.backgroundImageOpacity) private var backgroundOpacity: Double = PaletteTheme.defaultBackgroundOpacity
    @AppStorage(PreferenceKey.curriculumFontScale) private var curriculumFontScale: Double = 1.0
    @AppStorage(PreferenceKey.showNoonPeriod) private var showNoonPeriod = false
    @AppStorage(PreferenceKey.showEveningPeriod) private var showEveningPeriod = false

    private var activeDisplaySemester: CurriculumSemester
    {
        displaySemester ?? curriculumStore.currentSemester
    }

    private var displayedTimetable: SemesterTimetable?
    {
        curriculumStore.timetable(for: activeDisplaySemester)
    }

    private var currentWeekNumber: Int?
    {
        displayedTimetable?.currentWeek(on: today, includingBreaks: true)
    }

    private var nowDisplayWeek: Int
    {
        selectedWeek ?? currentWeekNumber ?? 1
    }

    /// 关闭开关或校园通行证失效时只隐藏行，不会删除已经创建的课程。
    private var visiblePeriods: [Int]
    {
        CurriculumClassSchedule.displayOrder.filter
        { period in
            switch period
            {
            case CurriculumClassSchedule.noonPeriod:
                return showNoonPeriod && iapStore.hasActiveSubscription
            case CurriculumClassSchedule.eveningPeriod:
                return showEveningPeriod && iapStore.hasActiveSubscription
            default:
                return true
            }
        }
    }

    private func saveCourses()
    {
        curriculumStore.saveCourses(courses, for: activeDisplaySemester)
    }

    /// 课表格按单个时间段渲染；长按其中一段时，编辑器需要拿到整门课。
    private func courseGroup(for course: Course) -> CourseGroup
    {
        let key = CourseGroupKey(course: course)
        let groupCourses = courses.filter { CourseGroupKey(course: $0) == key }
        return CourseGroup(id: key, courses: groupCourses)
    }

    /// 将冲突组内被用户点选的课程设为唯一优先项。
    /// 保存会触发 Widget 同步，因此 App、桌面、锁屏只会使用同一份选择结果。
    private func setDisplayPriority(for selectedCourse: Course, in conflictGroup: [Course])
    {
        let conflictIDs = Set(conflictGroup.map(\.id))
        guard conflictIDs.contains(selectedCourse.id) else { return }

        for index in courses.indices where conflictIDs.contains(courses[index].id)
        {
            courses[index].priority = courses[index].id == selectedCourse.id ? 1 : 0
        }

        saveCourses()
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    var body: some View
    {
        let calendar = Calendar.school
        let dates = displayedTimetable?.dates(forWeek: nowDisplayWeek) ?? []
        let month = dates.first.map { calendar.component(.month, from: $0) }
        VStack(spacing: 0)
        {
            // 顶部月份 + 星期头
            HStack(spacing: 0)
            {
                Text(month.map { "\($0)月" } ?? "——")
                    .font(.system(size: 13, weight: .medium))
                    .appTextOpacity()
                    .frame(width: 60)
                    .padding(.vertical, 8)

                WeekHeaderView(dates: dates)
            }
            .curriculumGlassPanel()
            .clipShape(Capsule())
            .padding(.horizontal, 10)
            .padding(.top, 10)

            // 课表主体 + 底部控制条
            pageBodyView
        }
        .background
        {
            PageBackgroundView(
                image: backgroundImage,
                isEnabled: curriculumBackgroundEnabled,
                opacity: backgroundOpacity
            )
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification))
        { _ in
            today = Date()
        }
        .onChange(of: backgroundImageFilename)
        { _, _ in
            loadBackgroundImage()
        }
        .onChange(of: curriculumStore.currentSemester)
        { _, _ in
            if showSettings
            {
                // 设置页内切换当前学期时，等它关闭后再切换正在编辑的查看目标。
                pendingCurrentSemesterSync = true
            }
            else
            {
                followCurrentSemester()
            }
        }
        .onChange(of: curriculumStore.studyPeriod)
        { _, period in
            if let displaySemester, !period.contains(year: displaySemester.year, term: displaySemester.term)
            {
                followCurrentSemester()
            }
        }
        .onChange(of: curriculumStore.semesters)
        { _, _ in
            reloadDisplayedTimetable()
        }
        .toolbar
        {
            ToolbarItem(placement: .navigationBarLeading)
            {
                Button(action: { showSettings = true })
                { Image(systemName: "gearshape").fontWeight(.medium) }
            }
            ToolbarItem(placement: .principal)
            {
                CurriculumSemesterMenu(
                    semester: activeDisplaySemester,
                    select: selectDisplaySemester,
                    showSettings: { showSemesterSetting = true }
                )
            }
            ToolbarItemGroup(placement: .navigationBarTrailing)
            {
                Button(action: {
                    exportCurriculumAsImage(
                        courses: courses,
                        week: nowDisplayWeek,
                        datesCurWeek: dates.map { calendar.component(.day, from: $0) },
                        month: month
                    )
                    {
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                        showSaveSuccess = true
                    }
                })
                { Image(systemName: "square.and.arrow.down").fontWeight(.medium) }

                NavigationLink(destination: AllCurriculumSetting())
                {
                    Image(systemName: "rectangle.stack")
                        .fontWeight(.medium)
                }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showSettings, onDismiss: {
            if pendingCurrentSemesterSync
            {
                pendingCurrentSemesterSync = false
                followCurrentSemester()
            }
            else
            {
                reloadDisplayedTimetable()
            }
        })
        {
            CurriculumSettingView(initialSemester: activeDisplaySemester)
                .environmentObject(user)
                // 课表设置统一通过左上角叉号关闭，避免下滑误触。
                .interactiveDismissDisabled()
        }
        .sheet(isPresented: $showSemesterSetting)
        {
            NavigationStack
            {
                SemesterSettingView()
            }
            .presentationDetents([.medium, .large])
        }
        .sheet(item: $editCourseContext)
        { course in
            CourseGroupEditorView(
                courses: $courses,
                mode: .edit(courseGroup(for: course)),
                semester: activeDisplaySemester
            )
        }
        .sheet(item: $addCourseContext)
        { context in
            CourseGroupEditorView(
                courses: $courses,
                mode: .add(prefillWeekday: context.day, prefillPeriod: context.period),
                semester: activeDisplaySemester
            )
        }
        .onAppear
        {
            handleAppearance()
            CurriculumNotificationManager.shared.requestPermission()
        }
        .alert("保存成功", isPresented: $showSaveSuccess)
        {
            Button("好的", role: .cancel) {}
        } message: {
            Text("已将所选周的课表保存到相册")
        }
    }

    // 页面主体

    @ViewBuilder
    private var pageBodyView: some View
    {
        ZStack(alignment: .bottom)
        {
            VStack
            {
                if curriculumStore.pendingLegacyTimetable != nil
                {
                    Button
                    {
                        showSemesterSetting = true
                    }
                    label:
                    {
                        Label("检测到旧课表，点击确认所属学期", systemImage: "tray.and.arrow.down")
                            .font(.caption.weight(.medium))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .padding(.horizontal, 12)
                            .curriculumGlassPanel()
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 10)
                    .padding(.top, 8)
                }

                if displayedTimetable?.startDate == nil,
                   !courses.isEmpty
                {
                    Button
                    {
                        showSettings = true
                    }
                    label:
                    {
                        Label("未设置开学日期，点击补录", systemImage: "calendar.badge.exclamationmark")
                            .font(.caption.weight(.medium))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .padding(.horizontal, 12)
                            .curriculumGlassPanel()
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 10)
                    .padding(.top, 8)
                }

                ScrollView
                {
                    HStack(alignment: .top, spacing: 0)
                    {
                        TimeCurriculumView(
                            fontScale: curriculumFontScale,
                            visiblePeriods: visiblePeriods
                        )
                            .frame(width: CurriculumLayout.timeColumnWidth)

                        CourseGridView(
                            courses: courses,
                            nowdisplayWeek: nowDisplayWeek,
                            fontScale: curriculumFontScale,
                            visiblePeriods: visiblePeriods,
                            onDeleteCourse: { course in
                                removeCourseOccurrence(course, in: nowDisplayWeek)
                            },
                            onEditCourse: { course in
                                editCourseContext = course
                            },
                            onLongPressEmptyCell: { dayOfWeek, period in
                                addCourseContext = AddCourseContext(day: dayOfWeek, period: period)
                            },
                            onAddCourseFromCard: { course in
                                addCourseContext = AddCourseContext(day: course.day, period: course.start)
                            },
                            onSetCoursePriority: { selectedCourse, conflictGroup in
                                setDisplayPriority(for: selectedCourse, in: conflictGroup)
                            }
                        )
                    }
                    .padding(CurriculumLayout.gridPadding)
                    .padding(.bottom, 140)
                }
                .simultaneousGesture(
                    DragGesture(minimumDistance: 30).onEnded { value in
                        let delta = value.translation
                        guard abs(delta.width) > abs(delta.height) else { return }
                        selectWeek(nowDisplayWeek + (delta.width < 0 ? 1 : -1))
                    }
                )
            }

            bottomControlBar
                .padding(.bottom, 12)
        }
    }

    // 底部控制条

    private let weekControlHeight: CGFloat = 44

    private var bottomControlBar: some View
    {
        // 两侧等宽，让菜单保持居中，收起按钮也在实际布局范围内。
        let sideWidth: CGFloat = 56
        return HStack(spacing: 8)
        {
            NextButton(
                systemImage: showBottomControls ? "chevron.down" : "chevron.up",
                tint: showBottomControls ? .secondary : colorStyle.resolve(appActionBlue),
                size: weekControlHeight,
                prominent: false
            ) {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                showBottomControls.toggle()
            }
            .accessibilityLabel(showBottomControls ? "隐藏周数" : "展开周数")
            .frame(width: sideWidth)

            if showBottomControls
            {
                HStack(spacing: 4)
                {
                    NextButton(systemImage: "chevron.left", size: weekControlHeight) { selectWeek(nowDisplayWeek - 1) }
                        .accessibilityLabel("上一周")
                    weekMenu
                    NextButton(systemImage: "chevron.right", size: weekControlHeight) { selectWeek(nowDisplayWeek + 1) }
                        .accessibilityLabel("下一周")
                }

                weekShortcuts
                    .fixedSize()
                    .frame(width: sideWidth, height: weekControlHeight)
            }
        }
        .padding(.vertical, 4)
        .animation(.snappy(duration: 0.25), value: showBottomControls)
    }

    private var weekMenu: some View
    {
        let current = currentWeekNumber
        let weeks = displayedTimetable?.selectableWeeks(on: today) ?? 1 ... SemesterTimetable.defaultTotalWeeks
        let selected = nowDisplayWeek
        func weekTitle(_ week: Int) -> String {
            if week < 1 { return "开学前\n\(1 - week) 周" }
            return week == current ? "第 \(week) 周\n本周" : "第 \(week) 周"
        }
        let title = weekTitle(selected)
        return Menu
        {
            ForEach(weeks, id: \.self)
            { week in
                let name = weekTitle(week)
                Button { selectWeek(week) } label: {
                    if week == selected { Label(name, systemImage: "checkmark") }
                    else { Text(name) }
                }
            }
        }
        label:
        {
            VStack(spacing: 0) {
                if selected < 1 {
                    Text(title)
                        .font(.system(size: 13, weight: .bold))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                } else {
                    Text("第 \(selected) 周")
                        .font(.system(size: 17, weight: .bold))
                        .lineLimit(1)
                    if selected == current {
                        Text("本周")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .minimumScaleFactor(0.7)
            .allowsTightening(true)
            .appTextOpacity()
            .padding(.horizontal, 6)
            .frame(minWidth: 84, maxWidth: 92)
            .frame(height: weekControlHeight)
            .selectorCapsule()
        }
        .menuOrder(.fixed)
        .menuIndicator(.hidden)
        .menuStyle(.button)
        .buttonStyle(.plain)
        .accessibilityLabel("跳转到教学周")
        .accessibilityValue(title)
    }

    private var weekShortcuts: some View
    {
        VStack(spacing: 6)
        {
            if activeDisplaySemester != curriculumStore.currentSemester
            {
                Button("本学期") { followCurrentSemester() }
                    .accessibilityLabel("回到本学期")
            }
            else if let currentWeekNumber, nowDisplayWeek != currentWeekNumber
            {
                Button("本周") { selectWeek(currentWeekNumber) }
            }

            if nowDisplayWeek < 1
            {
                Button("开学周") { selectWeek(1) }
                    .nativeGlassButtonStyle(prominent: true, backgroundTint: .green)
            }
        }
        .font(.system(size: 12, weight: .medium, design: .rounded))
        .nativeGlassButtonStyle(prominent: true)
        .controlSize(.small)
    }

    private func selectWeek(_ week: Int)
    {
        selectedWeek = week == currentWeekNumber ? nil : week
        // 只有缺少开学日时，组件才需要用浏览周次代替日期推算。
        if activeDisplaySemester == curriculumStore.currentSemester,
           let displayedTimetable, displayedTimetable.startDate == nil,
           (1 ... displayedTimetable.effectiveTotalWeeks).contains(week)
        {
            CurriculumWidgetSync.saveCurrentWeek(week)
        }
        UISelectionFeedbackGenerator().selectionChanged()
    }

    private func handleAppearance()
    {
        today = Date()
        if lastSeenEffectiveSemester != curriculumStore.currentSemester
            || !curriculumStore.availableSemesters.contains(activeDisplaySemester)
        {
            followCurrentSemester()
        }
        else
        {
            reloadDisplayedTimetable()
        }
    }

    private func followCurrentSemester()
    {
        lastSeenEffectiveSemester = curriculumStore.currentSemester
        displaySemester = nil
        selectedWeek = nil
        reloadDisplayedTimetable()
    }

    private func selectDisplaySemester(_ semester: CurriculumSemester)
    {
        guard curriculumStore.availableSemesters.contains(semester) else { return }
        displaySemester = semester == curriculumStore.currentSemester ? nil : semester
        selectedWeek = nil
        reloadDisplayedTimetable()
    }

    private func reloadDisplayedTimetable()
    {
        courses = displayedTimetable?.courses ?? []
        loadBackgroundImage()
    }

    /// 仅删除当前显示周的一次课程出现：
    /// - 若该课还有其他周次，保留课程并移除当前周
    /// - 若仅剩当前周，则删除整门课
    private func removeCourseOccurrence(_ course: Course, in week: Int)
    {
        guard let index = courses.firstIndex(where: { $0.id == course.id })
        else
        {
            return
        }

        let target = courses[index]

        guard target.weekList.contains(week)
        else
        {
            // 兜底：如果未命中周次，按旧逻辑整门删除
            courses.remove(at: index)
            saveCourses()
            return
        }

        let newWeekList = target.weekList.filter { $0 != week }

        if newWeekList.isEmpty
        {
            courses.remove(at: index)
        }
        else
        {
            let updatedCourse = Course(
                id: target.id,
                name: target.name,
                shortName: target.shortName,
                day: target.day,
                start: target.start,
                step: target.step,
                room: target.room,
                teacher: target.teacher,
                weekList: newWeekList,
                weeks: weekText(from: newWeekList),
                term: target.term,
                colorRandom: target.colorRandom,
                customColorHex: target.customColorHex,
                isManual: target.isManual,
                assessmentMethod: target.assessmentMethod,
                priority: target.priority,
                courseType: target.courseType
            )
            courses[index] = updatedCourse
        }

        saveCourses()
    }

    private func weekText(from weekList: [Int]) -> String
    {
        weekList.sorted().map { "\($0)" }.joined(separator: ",") + "周"
    }
}

extension CurriculumView
{
    private func loadBackgroundImage()
    {
        backgroundImage = BackgroundImageStore.loadImage(named: backgroundImageFilename)
    }
}
