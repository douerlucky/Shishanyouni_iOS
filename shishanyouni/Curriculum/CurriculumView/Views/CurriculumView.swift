import Combine
import SwiftUI
import UIKit

// MARK: - CurriculumView

struct CurriculumView: View
{
    @EnvironmentObject var userinfo: userInfo
    @EnvironmentObject private var iapStore: IAPStore
    @EnvironmentObject private var curriculumStore: CurriculumStore
    @Environment(\.colorStyle) private var colorStyle
    @State private var showSettings = false
    @State private var showSemesterSetting = false
    @State var nowDisplayMonth: Int = -1
    @State private var courses: [Course] = []
    @State var datesCurWeek: [Int] = [-1, -1, -1, -1, -1, -1, -1]
    @State var weekDatesCurWeek: [Date] = Array(repeating: Date(), count: 7)
    @State var nowDisplayWeek: Int = -1
    /// 为空表示跟随当前学期；手选其他学期仅浏览，不改当前学期。
    @State private var displaySemester: CurriculumSemester?
    @State private var lastSeenEffectiveSemester: CurriculumSemester?
    @State private var hasDisplayDate = false
    @State private var pendingCurrentSemesterSync = false

    @State private var inputWeek: String = ""
    @FocusState private var isWeekFieldFocused: Bool

    @State private var dragOffset: CGFloat = 0
    @State private var isDragging: Bool = false

    @State private var showSaveSuccess = false
    @State private var backgroundImage: UIImage?

    @State private var addCourseContext: AddCourseContext?
    @State private var editCourseContext: Course?

    @AppStorage(PreferenceKey.enableLiquidGlassEffect) public var enableLiquidGlassEffect: Bool = false
    // 与 BackgroundSettingView 保持同一默认值；首次选择自定义背景时，课表默认可见。
    // 用户手动关闭后，AppStorage 中保存的 false 仍会优先于这个默认值。
    @AppStorage(PreferenceKey.curriculumBackgroundEnabled) private var curriculumBackgroundEnabled: Bool = true

    @AppStorage(PreferenceKey.showBottomControls) private var showBottomControls: Bool = true
    // Key 名称不变，只是集中在 PreferenceKey 管理；已保存的设置会继续生效。
    @AppStorage(PreferenceKey.scheduleBackgroundImageFilename) private var backgroundImageFilename: String = ""
    @AppStorage(PreferenceKey.scheduleBackgroundOpacity) private var backgroundOpacity: Double = 0.2
    @AppStorage(PreferenceKey.curriculumFontScale) private var curriculumFontScale: Double = 1.0
    @AppStorage(PreferenceKey.showNoonPeriod) private var showNoonPeriod = false
    @AppStorage(PreferenceKey.showEveningPeriod) private var showEveningPeriod = false

    let calendar = Calendar.current
    let minWeek = -9

    private var activeDisplaySemester: CurriculumSemester
    {
        displaySemester ?? curriculumStore.currentSemester
    }

    private var maxWeek: Int
    {
        max(curriculumStore.timetable(for: activeDisplaySemester)?.effectiveTotalWeeks
            ?? SemesterTimetable.defaultTotalWeeks, 1)
    }

    private var currentWeekNumber: Int?
    {
        curriculumStore.currentTimetable?.currentWeek()
    }

    private var isCurrentSemesterDisplayed: Bool
    {
        activeDisplaySemester == curriculumStore.currentSemester
    }

    private var isDisplayingCurrentWeek: Bool
    {
        isCurrentSemesterDisplayed && currentWeekNumber == nowDisplayWeek
    }

    private var canReturnToCurrentWeek: Bool
    {
        guard isCurrentSemesterDisplayed else { return true }
        return nowDisplayWeek != defaultDisplayWeek(for: curriculumStore.currentSemester)
    }

    private var enrollmentYear: Int?
    {
        guard userinfo.username.count >= 4,
              let year = Int(userinfo.username.prefix(4)),
              (2000 ... 2100).contains(year)
        else { return nil }
        return year
    }

    /// 可浏览的学期：随日期推算的候选、已保存的学期以及当前学期。
    private var displaySemesterCandidates: [CurriculumSemester]
    {
        var result = Set(CurriculumSemester.nearbyCandidates(around: curriculumStore.currentYear))
        result.formUnion(curriculumStore.semesters.map(\.semester))
        result.insert(curriculumStore.currentSemester)
        result.insert(activeDisplaySemester)
        return result.sorted(by: >)
    }

    /// 可浏览学年；菜单按学年折叠成二级菜单，避免一次展开十多个学期。
    private var displaySemesterYears: [Int]
    {
        Set(displaySemesterCandidates.map(\.year)).sorted(by: >)
    }

    private func displaySemesterCandidates(in year: Int) -> [CurriculumSemester]
    {
        displaySemesterCandidates.filter { $0.year == year }.sorted(by: >)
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

    private var weekBinding: Binding<String>
    {
        Binding(
            get: { inputWeek.isEmpty ? "\(nowDisplayWeek)" : inputWeek },
            set: { newValue in
                inputWeek = newValue.filter { "0123456789".contains($0) }
            }
        )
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
        VStack(spacing: 0)
        {
            // 顶部月份 + 星期头
            HStack(spacing: 0)
            {
                Text(nowDisplayMonth > 0 ? "\(nowDisplayMonth)月" : "——")
                    .font(.system(size: 13, weight: .medium))
                    .appTextOpacity()
                    .frame(width: 60)
                    .padding(.vertical, 8)

                WeekHeaderView(
                    weekDatesCurWeek: $weekDatesCurWeek,
                    datesCurWeek: $datesCurWeek,
                    hasDates: hasDisplayDate
                )
            }
            .curriculumGlassPanel(in: Capsule(), enabled: enableLiquidGlassEffect)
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
        .onChange(of: backgroundImageFilename)
        { _ in
            loadBackgroundImage()
        }
        .onChange(of: curriculumStore.currentSemester)
        { _ in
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
        .onChange(of: curriculumStore.semesters)
        { _ in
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
                Menu
                {
                    Section("浏览学期（不改当前学期）")
                    {
                        ForEach(displaySemesterYears, id: \.self)
                        { year in
                            Menu
                            {
                                ForEach(displaySemesterCandidates(in: year))
                                { semester in
                                    Button
                                    {
                                        selectDisplaySemester(semester)
                                    }
                                    label:
                                    {
                                        if semester == activeDisplaySemester
                                        {
                                            Label(semester.title, systemImage: "checkmark")
                                        }
                                        else
                                        {
                                            Text(semester.title)
                                        }
                                    }
                                }
                            }
                            label:
                            {
                                Text(verbatim: year == activeDisplaySemester.year
                                     ? "\(year)-\(year + 1) 学年（当前）"
                                     : "\(year)-\(year + 1) 学年")
                            }
                        }
                    }

                    Section("当前学期：\(curriculumStore.currentSemester.shortTitle)")
                    {
                        if activeDisplaySemester != curriculumStore.currentSemester
                        {
                            Button(action: followCurrentSemester)
                            {
                                Label("回到当前学期", systemImage: "arrow.uturn.backward")
                            }
                        }

                        Button
                        {
                            showSemesterSetting = true
                        }
                        label:
                        {
                            Label("切换当前学期…", systemImage: "calendar.badge.clock")
                        }
                    }
                }
                label:
                {
                    HStack(spacing: 5)
                    {
                        Text(activeDisplaySemester.shortTitle)
                            .font(.system(size: 17, weight: .bold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .appTextOpacity()
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 10, weight: .bold))
                    }
                    .foregroundStyle(.primary)
                    .contentShape(Capsule())
                }
                .menuStyle(.button)
                .modifier(CurriculumSemesterMenuButtonStyle())
                .accessibilityLabel("浏览学期或切换当前学期")
                .accessibilityValue(activeDisplaySemester.title)
            }
            ToolbarItemGroup(placement: .navigationBarTrailing)
            {
                Button(action: {
                    exportCurriculumAsImage(
                        courses: courses,
                        week: nowDisplayWeek,
                        datesCurWeek: datesCurWeek,
                        month: nowDisplayMonth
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
                .environmentObject(userinfo)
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
            Text("已成功将本周课表保存到相册")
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
                            .curriculumGlassPanel(in: Capsule(), enabled: enableLiquidGlassEffect)
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 10)
                    .padding(.top, 8)
                }

                if let timetable = curriculumStore.timetable(for: activeDisplaySemester),
                   timetable.startDate == nil,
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
                            .curriculumGlassPanel(in: Capsule(), enabled: enableLiquidGlassEffect)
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
                            .frame(width: curriculumTimeColumnWidth)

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
                    .padding(curriculumGridPadding)
                    .padding(.bottom, 140)
                }
                .gesture(
                    DragGesture()
                        .onChanged
                        { value in
                            isDragging = true
                            dragOffset = value.translation.width * 0.5
                        }
                        .onEnded
                        { value in
                            let threshold: CGFloat = 30
                            if value.translation.width < -threshold
                            {
                                nowDisplayWeek = min(nowDisplayWeek + 1, maxWeek)
                                updateDatesForDisplayWeek()
                                UINotificationFeedbackGenerator().notificationOccurred(.success)
                            }
                            else if value.translation.width > threshold
                            {
                                nowDisplayWeek = max(nowDisplayWeek - 1, minWeek)
                                updateDatesForDisplayWeek()
                                UINotificationFeedbackGenerator().notificationOccurred(.success)
                            }
                            dragOffset = 0
                            isDragging = false
                        }
                )
            }

            bottomControlBar
                .padding(.bottom, 12)
                .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    // 底部控制条

    @ViewBuilder
    private var bottomControlBar: some View
    {
        ZStack
        {
            // 1. 核心课表控制区
            HStack(spacing: 4)
            {
                WeekStepButton(
                    systemName: "chevron.left",
                    isDisabled: nowDisplayWeek <= minWeek
                )
                {
                    isWeekFieldFocused = false
                    inputWeek = ""
                    nowDisplayWeek -= 1
                    updateDatesForDisplayWeek()
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                }

                VStack(spacing: 4)
                {
                    if courses.isEmpty
                    {
                        Text("暂无课表")
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                    }
                    else
                    {
                        if nowDisplayWeek >= 1
                        {
                            HStack(spacing: 2)
                            {
                                Text("第")
                                    .font(.system(size: 16, weight: .bold, design: .rounded))
                                    .foregroundColor(colorStyle.resolve(appActionBlue))

                                TextField("", text: weekBinding)
                                    .font(.system(size: 16, weight: .bold, design: .rounded))
                                    .keyboardType(.numberPad)
                                    .multilineTextAlignment(.center)
                                    .frame(width: 24, height: 16)
                                    .background(Color(.systemGray6))
                                    .clipShape(Capsule())
                                    .foregroundColor(colorStyle.resolve(appActionBlue))
                                    .focused($isWeekFieldFocused)
                                    .textFieldStyle(.plain)
                                    .toolbar
                                    {
                                        ToolbarItemGroup(placement: .keyboard)
                                        {
                                            Spacer()
                                            Button("完成")
                                            {
                                                isWeekFieldFocused = false
                                                handleWeekJump()
                                                UINotificationFeedbackGenerator().notificationOccurred(.success)
                                            }
                                            .foregroundColor(colorStyle.resolve(appActionBlue))
                                        }
                                    }
                                    .onTapGesture { inputWeek = "" }
                                    .onSubmit { handleWeekJump() }

                                Text("周")
                                    .font(.system(size: 16, weight: .bold, design: .rounded))
                                    .foregroundColor(colorStyle.resolve(appActionBlue))
                            }
                        }
                        else
                        {
                            Text("距离开学\n还有 \(-nowDisplayWeek + 1) 周")
                                .font(.system(size: 12, weight: .bold, design: .rounded))
                        }

                        if isDisplayingCurrentWeek
                        {
                            Text("本周")
                                .font(.caption2)
                                .foregroundColor(colorStyle.resolve(appActionBlue))
                                .padding(.horizontal, 6)
                                .optionalLiquidGlass(
                                    allowsNesting: true,
                                    in: Capsule(),
                                    fallback: colorStyle.resolve(appActionBlue).opacity(0.05)
                                )
                        }
                    }
                }
                .frame(width: 80)

                WeekStepButton(
                    systemName: "chevron.right",
                    isDisabled: nowDisplayWeek >= maxWeek
                )
                {
                    isWeekFieldFocused = false
                    inputWeek = ""
                    nowDisplayWeek += 1
                    updateDatesForDisplayWeek()
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                }
            }
            .padding(.vertical, 8)
            .padding(.horizontal, 8)
            .curriculumGlassPanel(in: Capsule(), enabled: enableLiquidGlassEffect)
            .overlay(alignment: .top)
            {
                // 控制条上方：“本周” & “开学周”。放在上方避免遮挡周数切换箭头。
                VStack(spacing: 6)
                {
                    if canReturnToCurrentWeek
                    {
                        Button(action: {
                            followCurrentSemester()
                            UINotificationFeedbackGenerator().notificationOccurred(.success)
                        })
                        {
                            Text(isCurrentSemesterDisplayed ? "本周" : "回到本学期")
                                .font(.system(size: 12, weight: .medium, design: .rounded))
                        }
                        .nativeGlassButtonStyle(prominent: true)
                        .tint(colorStyle.resolve(appActionBlue))
                        .controlSize(.small)
                        .transition(.asymmetric(
                            insertion: .move(edge: .bottom).combined(with: .opacity),
                            removal: .move(edge: .bottom).combined(with: .opacity)
                        ))
                    }

                    if nowDisplayWeek < 1
                    {
                        Button(action: {
                            nowDisplayWeek = 1
                            updateDatesForDisplayWeek()
                            UINotificationFeedbackGenerator().notificationOccurred(.success)
                        })
                        {
                            Text("开学周")
                                .font(.system(size: 12, weight: .medium, design: .rounded))
                        }
                        .nativeGlassButtonStyle(prominent: true, backgroundTint: .green)
                        .tint(.green)
                        .controlSize(.small)
                        .transition(.asymmetric(
                            insertion: .move(edge: .bottom).combined(with: .opacity),
                            removal: .move(edge: .bottom).combined(with: .opacity)
                        ))
                    }
                }
                .fixedSize(horizontal: true, vertical: true)
                .padding(.bottom, 8)
                .alignmentGuide(.top) { $0[.bottom] }
                .animation(.spring(response: 0.35, dampingFraction: 0.75), value: nowDisplayWeek)
            }

            .opacity(showBottomControls ? 1 : 0) // 不透明度渐变
            .offset(y: showBottomControls ? 0 : 80) // 向下滑出屏幕 80px
            .scaleEffect(showBottomControls ? 1 : 0.95) // 微微缩放，更有呼吸感
            .allowsHitTesting(showBottomControls) // 隐藏时禁用点击，防止“幽灵触控”
            .animation(.spring(response: 0.4, dampingFraction: 0.75), value: showBottomControls) // 显式绑定动画

            // 周数收起后仍保留系统按钮，便于重新展开。
            NextButton(
                systemImage: showBottomControls ? "chevron.down" : "chevron.up",
                tint: showBottomControls ? .secondary : colorStyle.resolve(appActionBlue),
                size: 32,
                prominent: false
            ) {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                showBottomControls.toggle()
            }
            .accessibilityLabel(showBottomControls ? "隐藏周数" : "展开周数")
            .offset(x: showBottomControls ? -130 : 0)
            .animation(.spring(response: 0.4, dampingFraction: 0.75), value: showBottomControls)
        }
    }

    // 工具

    private func handleWeekJump()
    {
        let target = Int(inputWeek) ?? nowDisplayWeek
        nowDisplayWeek = min(max(target, 1), maxWeek)
        updateDatesForDisplayWeek()
        inputWeek = ""
    }

    private func defaultDisplayWeek(for semester: CurriculumSemester) -> Int
    {
        curriculumStore.timetable(for: semester)?.currentWeek() ?? 1
    }

    /// 页面首次出现，或从其他页面返回时，跟随当前学期并重新读取课表。
    private func handleAppearance()
    {
        let effective = curriculumStore.currentSemester
        if lastSeenEffectiveSemester != effective
        {
            lastSeenEffectiveSemester = effective
            displaySemester = nil
            nowDisplayWeek = defaultDisplayWeek(for: effective)
        }
        else if nowDisplayWeek < 0
        {
            nowDisplayWeek = defaultDisplayWeek(for: activeDisplaySemester)
        }
        loadTimetableForDisplay()
        updateDatesForDisplayWeek()
    }

    private func followCurrentSemester()
    {
        let effective = curriculumStore.currentSemester
        lastSeenEffectiveSemester = effective
        displaySemester = nil
        nowDisplayWeek = defaultDisplayWeek(for: effective)
        loadTimetableForDisplay()
        updateDatesForDisplayWeek()
    }

    private func selectDisplaySemester(_ semester: CurriculumSemester)
    {
        displaySemester = semester == curriculumStore.currentSemester ? nil : semester
        nowDisplayWeek = defaultDisplayWeek(for: semester)
        loadTimetableForDisplay()
        updateDatesForDisplayWeek()
    }

    private func reloadDisplayedTimetable()
    {
        loadTimetableForDisplay()
        nowDisplayWeek = min(max(nowDisplayWeek, minWeek), maxWeek)
        updateDatesForDisplayWeek()
    }

    private func loadTimetableForDisplay()
    {
        courses = curriculumStore.timetable(for: activeDisplaySemester)?.courses ?? []
        loadBackgroundImage()
    }

    func updateDatesForDisplayWeek()
    {
        let semester = activeDisplaySemester
        guard let targetMonday = curriculumStore
            .timetable(for: semester)?
            .weekStartDate(for: nowDisplayWeek)
        else
        {
            nowDisplayMonth = 0
            datesCurWeek = Array(repeating: 0, count: 7)
            weekDatesCurWeek = Array(repeating: Date(), count: 7)
            hasDisplayDate = false
            if semester == curriculumStore.currentSemester
            {
                CurriculumWidgetSync.saveCurrentWeek(nowDisplayWeek)
            }
            return
        }

        let cal = Calendar.current
        nowDisplayMonth = cal.component(.month, from: targetMonday)
        var newDates: [Int] = []
        var newWeekDates: [Date] = []
        for i in 0 ..< 7
        {
            if let date = cal.date(byAdding: .day, value: i, to: targetMonday)
            {
                newDates.append(cal.component(.day, from: date))
                newWeekDates.append(date)
            }
        }
        datesCurWeek = newDates
        weekDatesCurWeek = newWeekDates
        hasDisplayDate = true

        if semester == curriculumStore.currentSemester
        {
            CurriculumWidgetSync.saveCurrentWeek(nowDisplayWeek)
        }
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

/// 顶部学期选择器使用系统玻璃 Menu，与其他课表玻璃面板保持相同的无染色材质。
private struct CurriculumSemesterMenuButtonStyle: ViewModifier
{
    @AppStorage(PreferenceKey.enableLiquidGlassEffect) private var glassEnabled = true

    @ViewBuilder
    func body(content: Content) -> some View
    {
        if #available(iOS 26.0, *), glassEnabled
        {
            content
                .buttonStyle(.glass)
                .buttonBorderShape(.capsule)
        }
        else
        {
            content
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
        }
    }
}

extension CurriculumView
{
    private func loadBackgroundImage()
    {
        backgroundImage = BackgroundImageStore.loadImage(named: backgroundImageFilename)
    }
}
