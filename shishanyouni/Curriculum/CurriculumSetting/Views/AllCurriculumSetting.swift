//
//  AllCurriculumSetting.swift
//  shishanyouni
//
//  Created by douer_lucky on 2026/4/23.
//

import EventKit
import SwiftUI
import UIKit

struct AllCurriculumSetting: View
{
    @State private var courses: [Course] = []
    @State private var backgroundImage: UIImage?
    @State private var addCourseContext: AddCourseContext?
    @State private var editingGroup: CourseGroup?
    @State private var pendingDeleteGroup: CourseGroup?
    @State private var showDeleteConfirm = false
    @State private var semesterStartDate: Date?
    @State private var reminderStates: [String: Bool] = [:]
    /// 为空时跟随当前学期；手选其他学期只改变“所有课程”的查看目标。
    @State private var selectedSemester: CurriculumSemester?
    @State private var navigateToSubscription = false
    @State private var showCalendarImportConfirmation = false // 确认导入弹窗
    @State private var showCalendarDeleteConfirmation = false
    @State private var isCalendarOperationInProgress = false
    @State private var showCalendarAlert = false
    @State private var calendarAlertTitle = ""
    @State private var calendarAlertMessage = ""
    @State private var navigateToAdvancedStats = false
    @AppStorage("scheduleBackgroundImageFilename") private var backgroundImageFilename: String = ""
    @AppStorage("scheduleBackgroundOpacity") private var backgroundOpacity: Double = 0.2
    @Environment(\.colorStyle) private var colorStyle
    @AppStorage(PreferenceKey.showCampusPassFeatures) private var showCampusPassFeatures = true

    @EnvironmentObject var iapStore: IAPStore
    @EnvironmentObject private var curriculumStore: CurriculumStore
    @EnvironmentObject private var userinfo: userInfo

    private var activeSemester: CurriculumSemester
    {
        selectedSemester ?? curriculumStore.currentSemester
    }

    private var activeTimetable: SemesterTimetable?
    {
        curriculumStore.timetable(for: activeSemester)
    }

    private var enrollmentYear: Int?
    {
        guard userinfo.username.count >= 4,
              let year = Int(userinfo.username.prefix(4)),
              (2000 ... 2100).contains(year)
        else { return nil }
        return year
    }

    private var semesterCandidates: [CurriculumSemester]
    {
        var result = Set(CurriculumSemester.nearbyCandidates(around: curriculumStore.currentYear))
        result.formUnion(curriculumStore.semesters.map(\.semester))
        result.insert(curriculumStore.currentSemester)
        result.insert(activeSemester)
        return result.sorted(by: >)
    }

    private var calendarTitle: String
    {
        if let semesterStartDate
        {
            return CurriculumToSystemCalendar.calendarTitle(for: semesterStartDate)
        }
        return "\(activeSemester.title) 课表"
    }

    private var hidesCampusPassContent: Bool
    {
        !showCampusPassFeatures
    }

    /// `courses` 是保存用的扁平数组；只有“所有课程”页按课程身份合并展示。
    private var courseGroups: [CourseGroup]
    {
        courses.groupedForCourseManagement()
    }

    var body: some View
    {
        ZStack
        {
            if let backgroundImage
            {
                // 背景图必须限制在屏幕尺寸内再裁切；直接 scaledToFill 会把
                // ZStack 撑得比屏幕更宽，导致列表卡片左右溢出、文字被裁掉。
                GeometryReader { proxy in
                    Image(uiImage: backgroundImage)
                        .resizable()
                        .scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped()
                        .opacity(backgroundOpacity)
                }
                .ignoresSafeArea()
            }

            List
            {
                Section
                {
                    HStack
                    {
                        Text("查看学期")
                        Spacer()
                        Menu
                        {
                            ForEach(semesterCandidates)
                            { semester in
                                Button
                                {
                                    selectSemester(semester)
                                }
                                label:
                                {
                                    if semester == activeSemester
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
                            HStack(spacing: 4)
                            {
                                Text(activeSemester.title)
                                Image(systemName: "chevron.up.chevron.down")
                                    .font(.caption)
                            }
                        }
                    }
                }

                // 学期统计属于通行证内容；无通行证模式下连入口也不展示。
                if !hidesCampusPassContent
                {
                    Button(action: {
                        if iapStore.hasActiveSubscription
                        {
                            navigateToAdvancedStats = true
                        }
                        else
                        {
                            navigateToSubscription = true
                        }
                    })
                    {
                        HStack(spacing: 12)
                        {
                            Image(systemName: "chart.bar.xaxis.ascending")
                                .font(.title2)
                                .foregroundColor(.white)
                                .frame(width: 40, height: 40)
                                .background { Color.white.opacity(0.18).componentBackgroundOpacity() }
                                .clipShape(RoundedRectangle(cornerRadius: 12))

                            VStack(alignment: .leading, spacing: 4)
                            {
                                Text("学期统计")
                                    .font(.title2)
                                    .fontWeight(.semibold)
                                    .foregroundColor(.white)
                                    .appTextOpacity()
                                Text("学时分析 · 科目占比 · 空档热力图")
                                    .font(.subheadline)
                                    .foregroundColor(.white.opacity(0.7))
                                    .appTextOpacity()
                            }

                            Spacer()

                            Image(systemName: "chevron.right")
                                .font(.body)
                                .foregroundColor(.white.opacity(0.5))
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                    }
                    .nativeGlassButtonStyle(prominent: true, shape: .roundedRectangle(radius: 24), fillsWidth: true)
                    .tint(.accentColor)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                }

                if courses.isEmpty
                {
                    Text("暂无已导入课程")
                        .foregroundColor(.secondary)
                        .padding(.vertical, 40)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                }
                else
                {
                    ForEach(courseGroups)
                    { group in
                        courseGroupCard(group)
                            .swipeActions(edge: .trailing, allowsFullSwipe: false)
                            {
                                Button(role: .destructive)
                                {
                                    pendingDeleteGroup = group
                                    showDeleteConfirm = true
                                }
                                label:
                                {
                                    Label("删除课程", systemImage: "trash")
                                }

                                Button
                                {
                                    editingGroup = group
                                }
                                label:
                                {
                                    Label("编辑课程", systemImage: "pencil")
                                }
                                .tint(.accentColor)
                            }
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                            .listRowInsets(
                                EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12)
                            )
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .safeAreaInset(edge: .top)
            {
                Color.clear.frame(height: 60)
            }
            .safeAreaInset(edge: .bottom)
            {
                Color.clear.frame(height: 60)
            }
        }
        .navigationTitle("所有课程")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar
        {
            // 导入、删除系统日历都是通行证工具；无通行证模式下隐藏整个入口。
            if !hidesCampusPassContent
            {
                ToolbarItem(placement: .navigationBarTrailing)
                {
                    Menu
                    {
                        Button
                        {
                            if !iapStore.hasActiveSubscription
                            {
                                navigateToSubscription = true
                            }
                            else if semesterStartDate == nil
                            {
                                showCalendarAlert(
                                    title: "无法导入",
                                    message: "请先在课表设置中设置「\(activeSemester.title)」的开学日期。"
                                )
                            }
                            else
                            {
                                showCalendarImportConfirmation = true
                            }
                        }
                        label:
                        {
                            Label("导入到系统日历", systemImage: "calendar.badge.plus")
                        }

                        Button(role: .destructive)
                        {
                            if semesterStartDate == nil
                            {
                                showCalendarAlert(
                                    title: "无法删除",
                                    message: "请先在课表设置中确认「\(activeSemester.title)」的开学日期。"
                                )
                            }
                            else
                            {
                                showCalendarDeleteConfirmation = true
                            }
                        }
                        label:
                        {
                            Label("删除已导入的课表日历", systemImage: "trash")
                        }
                    }
                    label:
                    {
                        Image(systemName: isCalendarOperationInProgress ? "hourglass" : "ellipsis.circle")
                            .fontWeight(.medium)
                    }
                    .disabled(isCalendarOperationInProgress)
                }
            }

            // 保留原来的新增课程按钮
            ToolbarItem(placement: .navigationBarTrailing)
            {
                Button(action: { addCourseContext = AddCourseContext(day: 1, period: 1) })
                {
                    Image(systemName: "plus.circle").fontWeight(.medium)
                }
            }
        }

        .onAppear
        {
            loadTimetable()
            loadBackgroundImage()
        }
        .onChange(of: selectedSemester)
        { _ in
            loadTimetable()
        }
        .onChange(of: curriculumStore.currentSemester)
        { _ in
            if selectedSemester == nil
            {
                loadTimetable()
            }
        }
        .onChange(of: curriculumStore.semesters)
        { _ in
            loadTimetable()
        }
        .onChange(of: backgroundImageFilename)
        { _ in
            loadBackgroundImage()
        }
        .sheet(item: $editingGroup, onDismiss: {
            sortCoursesByNameAndTime()
            saveCourses()
        })
        { group in
            CourseGroupEditorView(courses: $courses, mode: .edit(group), semester: activeSemester)
        }
        .sheet(item: $addCourseContext)
        { context in
            CourseGroupEditorView(
                courses: $courses,
                mode: .add(prefillWeekday: context.day, prefillPeriod: context.period),
                semester: activeSemester
            )
        }
        .alert("确认删除课程", isPresented: $showDeleteConfirm)
        {
            Button("取消", role: .cancel)
            {
                pendingDeleteGroup = nil
            }
            Button("删除", role: .destructive)
            {
                confirmDeleteGroup()
            }
        }
        message:
        {
            Text("将删除「\(pendingDeleteGroup?.name ?? "该课程")」的全部时间段及其提醒，此操作不可撤销。")
        }
        .navigationDestination(isPresented: $navigateToAdvancedStats)
        {
            CurriculumAdvancedStatsView(
                courses: courses,
                semesterStartDate: semesterStartDate ?? Date(),
                currentWeek: activeTimetable?.currentWeek() ?? 1
            )
        }
        .sheet(isPresented: $navigateToSubscription)
        {
            SubscriptionView()
        }
        .confirmationDialog(
            "导入到系统日历",
            isPresented: $showCalendarImportConfirmation,
            titleVisibility: .visible
        )
        {
            Button("继续导入")
            {
                importCoursesToSystemCalendar()
            }

            Button("取消", role: .cancel)
            {
            }
        }
        message:
        {
            Text("课程会写入“狮山有你”专属课表日历，不会添加系统提醒。")
        }
        .confirmationDialog(
            "删除已导入的课表日历",
            isPresented: $showCalendarDeleteConfirmation,
            titleVisibility: .visible
        )
        {
            Button("删除课表日历", role: .destructive)
            {
                deleteImportedSystemCalendar()
            }

            Button("取消", role: .cancel)
            {
            }
        }
        message:
        {
            Text("将删除“\(calendarTitle)”及其中的全部课程事件。此操作不会删除其他日历。")
        }
        .alert(calendarAlertTitle, isPresented: $showCalendarAlert)
        {
            Button("好的", role: .cancel)
            {
            }
        }
        message:
        {
            Text(calendarAlertMessage)
        }
    }

    /// 一张“课程组”卡片：公共资料只显示一次，时间段逐条显示。
    @ViewBuilder
    private func courseGroupCard(_ group: CourseGroup) -> some View
    {
        let color = courseColor(for: group)
        VStack(alignment: .leading, spacing: 10)
        {
            let shortName = group.shortName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

            VStack(alignment: .leading, spacing: 2)
            {
                Text(shortName.isEmpty ? group.name : shortName)
                    .font(.title2)
                    .fontWeight(.semibold)
                    .lineLimit(2)
                    .foregroundColor(.white)
                    .appTextOpacity()

                if !shortName.isEmpty
                {
                    Text(group.name)
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.75))
                        .lineLimit(1)
                        .appTextOpacity()
                }
            }

            courseDetailRow(systemImage: "tag.fill", caption: "类型", text: group.courseType.title)

            if let room = group.room, !room.isEmpty
            {
                courseDetailRow(
                    systemImage: "location.fill",
                    caption: "教室",
                    text: room
                )
            }

            if let teacher = group.teacher, !teacher.isEmpty
            {
                courseDetailRow(
                    systemImage: "person.fill",
                    caption: "老师",
                    text: teacher
                )
            }

            // 用下标而不是 Course.id，兼容旧数据中可能重复的 id。
            ForEach(group.courses.indices, id: \.self)
            { index in
                let course = group.courses[index]
                if course.hasScheduledTime
                {
                    courseTimeSlotRow(course, number: index + 1)
                }
                else
                {
                    courseDetailRow(systemImage: "calendar", caption: "周次", text: course.weeks ?? "未指定周次")
                }
            }

            if !group.courses.contains(where: \.hasScheduledTime)
            {
                Text("无固定上课时段")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.8))
                    .appTextOpacity()
            }

            if let assessment = group.assessmentMethod,!assessment.isEmpty
            {
                courseDetailRow(
                    systemImage: "checkmark.seal.fill",
                    caption: "考查形式",
                    text: assessment
                )
            }
        }
        // 课程卡片始终是彩色深底，整张卡片统一白字，避免任何一行退回系统黑字。
        .foregroundColor(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        // 课程卡片固定使用纯色底：玻璃和“组件不透明度”都会把颜色洗淡，
        // 导致不同课程看起来几乎一样。课程色不参与组件透明度。
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(color)
        )
    }

    /// 所有资料行都复用相同的左侧信息列：图标在上、说明在下。
    /// 这样教室、老师、时间段的图标和文字能完整地纵向对齐。
    @ViewBuilder
    private func courseDetailRow(
        systemImage: String,
        caption: String,
        text: String
    ) -> some View
    {
        HStack(alignment: .center, spacing: 10)
        {
            courseInfoColumn(systemImage: systemImage, caption: caption)

            Text(text)
                .font(.subheadline)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .multilineTextAlignment(.leading)
                .appTextOpacity()
        }
        .foregroundColor(.white.opacity(0.9))
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 每一行共用这个窄列，既对齐又不把内容推得太右。
    @ViewBuilder
    private func courseInfoColumn(
        systemImage: String,
        caption: String
    ) -> some View
    {
        VStack(spacing: 3)
        {
            Image(systemName: systemImage)
                .font(.system(size: 16, weight: .medium))

            Text(caption)
                .font(.caption2.weight(.medium))
                .lineLimit(1)
                .appTextOpacity()
        }
        .frame(width: 56)
    }

    /// 一个时间段仍对应一条底层 Course，因此提醒开关也必须放在这里。
    @ViewBuilder
    private func courseTimeSlotRow(
        _ course: Course,
        number: Int
    ) -> some View
    {
        let reminderOnBinding = Binding<Bool>(
            get:
            {
                reminderStates[course.id]
                    ?? CurriculumNotificationManager.shared
                        .isReminderEnabled(for: course.id, in: activeSemester)
            },
            set:
            {
                newValue in

                if !iapStore.hasActiveSubscription
                {
                    navigateToSubscription = true
                    return
                }

                reminderStates[course.id] = newValue
                CurriculumNotificationManager.shared.toggleReminder(
                    for: course.id,
                    in: activeSemester,
                    enabled: newValue
                )
                if activeSemester == curriculumStore.currentSemester
                {
                    curriculumStore.refreshCurrentTimetableDependents()
                }
            }
        )

        HStack(alignment: .center, spacing: 10)
        {
            courseInfoColumn(
                systemImage: "clock.fill",
                caption: "时间段 \(number)"
            )
            .foregroundColor(.white.opacity(0.9))

            VStack(alignment: .leading, spacing: 4)
            {
                Text(course.weeks ?? "未知周次")
                    .font(.subheadline.weight(.medium))
                    .foregroundColor(.white)
                    .appTextOpacity()

                Text(
                    "周\(toWeekday(course.day)) \(CurriculumClassSchedule.periodText(start: course.start, end: course.endPeriod))"
                )
                .font(.subheadline)
                .foregroundColor(.white.opacity(0.9))
                .appTextOpacity()
            }

            Spacer(minLength: 0)

            if !hidesCampusPassContent
            {
                NextButton(
                    systemImage: reminderOnBinding.wrappedValue ? "bell.fill" : "bell.slash",
                    tint: reminderOnBinding.wrappedValue ? .orange : .gray,
                    size: 36
                ) {
                    reminderOnBinding.wrappedValue.toggle()
                }
                .accessibilityLabel(reminderOnBinding.wrappedValue ? "关闭课程提醒" : "开启课程提醒")
            }
        }
    }

    private func toWeekday(_ day: Int) -> String
    {
        switch day
        {
        case 1:
            return "一"
        case 2:
            return "二"
        case 3:
            return "三"
        case 4:
            return "四"
        case 5:
            return "五"
        case 6:
            return "六"
        case 7:
            return "日"
        default:
            return "未知"
        }
    }

    private func courseColor(for group: CourseGroup) -> Color
    {
        // 和 CurriculumView 保持一致：优先用户自定义颜色
        if let hex = group.courses.first?.customColorHex, let custom = Color(hex: hex)
        {
            return custom
        }

        // 用课程名固定 hash 取色：同一门课无论列表顺序怎么变都保持同色。
        if let course = group.courses.first,
           let color = colorStyle.courseColor(for: course.colorRandom)
        {
            return color
        }

        // 和 CurriculumView 同一套调色板
        let colors: [Color] = [
            .blue, .green, .orange, .purple,
            .pink, .red, .yellow, .gray,
            .teal, .indigo, .cyan, .mint,
            .brown,
            Color.adaptive(light: Color(red: 0.5, green: 0.2, blue: 0.8), dark: Color(red: 0.65, green: 0.35, blue: 0.88)),
            Color.adaptive(light: Color(red: 0.9, green: 0.3, blue: 0.5), dark: Color(red: 0.94, green: 0.45, blue: 0.60)),
            Color.adaptive(light: Color(red: 0.2, green: 0.6, blue: 0.4), dark: Color(red: 0.35, green: 0.70, blue: 0.50)),
            Color.adaptive(light: Color(red: 0.4, green: 0.7, blue: 0.9), dark: Color(red: 0.55, green: 0.78, blue: 0.92)),
            Color.adaptive(light: Color(red: 0.7, green: 0.5, blue: 0.9), dark: Color(red: 0.78, green: 0.60, blue: 0.92)),
            Color.adaptive(light: Color(red: 0.9, green: 0.6, blue: 0.4), dark: Color(red: 0.94, green: 0.68, blue: 0.50)),
            Color.adaptive(light: Color(red: 0.5, green: 0.8, blue: 0.6), dark: Color(red: 0.60, green: 0.85, blue: 0.68)),
            Color.adaptive(light: Color(red: 0.9, green: 0.5, blue: 0.6), dark: Color(red: 0.94, green: 0.60, blue: 0.68)),
            Color.adaptive(light: Color(red: 0.6, green: 0.4, blue: 0.7), dark: Color(red: 0.72, green: 0.52, blue: 0.78)),
            Color.adaptive(light: Color(red: 0.3, green: 0.5, blue: 0.7), dark: Color(red: 0.45, green: 0.62, blue: 0.78)),
            Color.adaptive(light: Color(red: 0.8, green: 0.6, blue: 0.3), dark: Color(red: 0.88, green: 0.68, blue: 0.42)),
            Color.adaptive(light: Color(red: 0.2, green: 0.3, blue: 0.5), dark: Color(red: 0.38, green: 0.48, blue: 0.65)),
            Color.adaptive(light: Color(red: 0.3, green: 0.5, blue: 0.3), dark: Color(red: 0.45, green: 0.62, blue: 0.42)),
            Color.adaptive(light: Color(red: 0.6, green: 0.3, blue: 0.2), dark: Color(red: 0.75, green: 0.48, blue: 0.38)),
            Color.adaptive(light: Color(red: 0.5, green: 0.2, blue: 0.4), dark: Color(red: 0.68, green: 0.38, blue: 0.55)),
            Color.adaptive(light: Color(red: 0.2, green: 0.5, blue: 0.5), dark: Color(red: 0.38, green: 0.62, blue: 0.62)),
            Color.adaptive(light: Color(red: 0.5, green: 0.4, blue: 0.2), dark: Color(red: 0.65, green: 0.55, blue: 0.35)),
            Color.adaptive(light: Color(red: 0.4, green: 0.2, blue: 0.5), dark: Color(red: 0.58, green: 0.38, blue: 0.65)),
            Color.adaptive(light: Color(red: 0.6, green: 0.2, blue: 0.3), dark: Color(red: 0.75, green: 0.38, blue: 0.48)),
        ]
        return colors[(group.courses.first?.colorRandom ?? 0) % colors.count]
    }

    private func selectSemester(_ semester: CurriculumSemester)
    {
        selectedSemester = semester == curriculumStore.currentSemester ? nil : semester
    }

    private func loadTimetable()
    {
        let timetable = curriculumStore.timetable(for: activeSemester)
        courses = timetable?.courses ?? []
        semesterStartDate = timetable?.startDate
        sortCoursesByNameAndTime()
        loadReminderStates()
    }

    private func confirmDeleteGroup()
    {
        guard let group = pendingDeleteGroup else { return }

        // 删除一门合并展示的课程，必须同时删掉它全部时间段的提醒偏好。
        let reminderIDs = Set(group.courses.map(\.id))
        CurriculumNotificationManager.shared.removeReminderPreferences(for: reminderIDs, in: activeSemester)
        courses.removeAll { CourseGroupKey(course: $0) == group.id }
        reminderIDs.forEach { reminderStates[$0] = nil }
        pendingDeleteGroup = nil
        saveCourses()
    }

    private func saveCourses()
    {
        curriculumStore.saveCourses(courses, for: activeSemester)
    }

    private func sortCoursesByNameAndTime()
    {
        courses.sort
        {
            let lhsInitial = nameInitialKey($0.name)
            let rhsInitial = nameInitialKey($1.name)
            if lhsInitial != rhsInitial { return lhsInitial < rhsInitial }

            let lhsName = normalizedName($0.name)
            let rhsName = normalizedName($1.name)
            if lhsName != rhsName { return lhsName < rhsName }

            if $0.day != $1.day { return $0.day < $1.day }
            return $0.start < $1.start
        }
    }

    // 把中文转拼音后取首字母；英文字母直接取首字母
    private func nameInitialKey(_ name: String) -> String
    {
        let normalized = normalizedName(name)
        guard let first = normalized.first else { return "#" }
        return String(first)
    }

    private func normalizedName(_ name: String) -> String
    {
        let mutable = NSMutableString(string: name) as CFMutableString
        CFStringTransform(mutable, nil, kCFStringTransformToLatin, false)
        CFStringTransform(mutable, nil, kCFStringTransformStripDiacritics, false)
        return (mutable as String)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
    }

    private func loadReminderStates()
    {
        reminderStates = [:]
        for course in courses
        {
            reminderStates[course.id] = CurriculumNotificationManager.shared
                .isReminderEnabled(for: course.id, in: activeSemester)
        }
    }

    private func loadBackgroundImage()
    {
        backgroundImage = BackgroundImageStore.loadImage(named: backgroundImageFilename)
    }



    // MARK: - 系统日历

    /// 开始导入流程。IAP 拦截发生在工具栏按钮，这里只处理已经确认的会员操作。
    private func importCoursesToSystemCalendar()
    {
        guard !isCalendarOperationInProgress else { return }
        guard let semesterStartSnapshot = semesterStartDate else
        {
            showCalendarAlert(
                title: "无法导入",
                message: "请先在课表设置中设置「\(activeSemester.title)」的开学日期。"
            )
            return
        }

        isCalendarOperationInProgress = true
        let coursesSnapshot = courses

        Task
        { @MainActor in
            defer { isCalendarOperationInProgress = false }

            do
            {
                let count = try await CurriculumToSystemCalendar.importCourses(
                    in: EKEventStore(),
                    courses: coursesSnapshot,
                    semesterStartDate: semesterStartSnapshot
                )
                showCalendarAlert(
                    title: "导入成功",
                    message: "已将 \(count) 次课程安排导入“\(CurriculumToSystemCalendar.calendarTitle(for: semesterStartSnapshot))”。"
                )
            }
            catch
            {
                showCalendarAlert(title: "导入失败", message: error.localizedDescription)
            }
        }
    }

    /// 删除由 App 创建的当前学期专属日历；该操作不受 IAP 限制。
    private func deleteImportedSystemCalendar()
    {
        guard !isCalendarOperationInProgress else { return }
        guard let semesterStartSnapshot = semesterStartDate else
        {
            showCalendarAlert(
                title: "无法删除",
                message: "请先在课表设置中确认「\(activeSemester.title)」的开学日期。"
            )
            return
        }

        isCalendarOperationInProgress = true

        Task
        { @MainActor in
            defer { isCalendarOperationInProgress = false }

            do
            {
                let title = try await CurriculumToSystemCalendar.deleteImportedCalendar(
                    in: EKEventStore(),
                    semesterStartDate: semesterStartSnapshot
                )
                showCalendarAlert(title: "删除成功", message: "已删除“\(title)”及其中的课程事件。")
            }
            catch
            {
                showCalendarAlert(title: "删除失败", message: error.localizedDescription)
            }
        }
    }

    /// 统一设置结果提示，避免导入和删除流程各自维护一套 Alert 状态。
    private func showCalendarAlert(title: String, message: String)
    {
        calendarAlertTitle = title
        calendarAlertMessage = message
        showCalendarAlert = true
    }

}

#Preview
{
    AllCurriculumSetting()
        .environmentObject(IAPStore.preview(hasActiveSubscription: true))
        .environmentObject(CurriculumStore.shared)
        .environmentObject(userInfo())
}
