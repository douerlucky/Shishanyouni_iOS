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
    @State private var backgroundImage: UIImage?
    @State private var editor: CourseEditorContext?
    @State private var groupToMove: CourseGroup?
    @State private var pendingDeleteGroup: CourseGroup?
    @State private var showDeleteConfirm = false
    @State private var reminderStates: [String: Bool] = [:]
    /// 为空时跟随当前学期；手选其他学期只改变“所有课程”的查看目标。
    @State private var selectedSemester: CurriculumSemester?
    @State private var navigateToSubscription = false
    @State private var showCalendarImportConfirmation = false // 确认导入弹窗
    @State private var showCalendarDeleteConfirmation = false
    @State private var isCalendarOperationInProgress = false
    @State private var showAlert = false
    @State private var alertTitle = ""
    @State private var alertMessage = ""
    @State private var navigateToAdvancedStats = false
    @AppStorage(PreferenceKey.curriculumBackgroundEnabled) private var curriculumBackgroundEnabled = true
    @AppStorage(PreferenceKey.scheduleBackgroundImageFilename) private var backgroundImageFilename: String = ""
    @AppStorage(PreferenceKey.backgroundImageOpacity) private var backgroundOpacity: Double = PaletteTheme.defaultBackgroundOpacity
    @Environment(\.colorStyle) private var colorStyle
    @AppStorage(PreferenceKey.showCampusPassFeatures) private var showCampusPassFeatures = true

    @EnvironmentObject var iapStore: IAPStore
    @EnvironmentObject private var curriculumStore: CurriculumStore

    init(initialSemester: CurriculumSemester? = nil)
    {
        _selectedSemester = State(initialValue: initialSemester)
    }

    private var courses: [Course] { activeTimetable?.courses ?? [] }
    private var semesterStartDate: Date? { activeTimetable?.startDate }

    private var activeSemester: CurriculumSemester
    {
        selectedSemester ?? curriculumStore.currentSemester
    }

    private var activeTimetable: SemesterTimetable?
    {
        curriculumStore.timetable(for: activeSemester)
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
        List
        {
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
                Text("该学期暂无课程")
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
                        .swipeActions(edge: .leading, allowsFullSwipe: false)
                        {
                            if activeSemester != curriculumStore.currentSemester, group.isManual
                            {
                                Button("移至当前学期", systemImage: "arrow.right.square") {
                                    groupToMove = group
                                }
                                .tint(.accentColor)
                            }
                        }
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
                                editor = CourseEditorContext(semester: activeSemester, group: group)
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
        .background {
            PageBackgroundView(image: backgroundImage, isEnabled: curriculumBackgroundEnabled, opacity: backgroundOpacity)
        }
        .navigationTitle("所有课程")
        .navigationBarTitleDisplayMode(.large)
        .toolbar(.hidden, for: .tabBar)
        .toolbar
        {
            ToolbarItemGroup(placement: .topBarTrailing)
            {
                CurriculumSemesterMenu(semester: activeSemester, select: selectSemester)

                if !hidesCampusPassContent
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
                                showAlert(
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
                                showAlert(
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

                Button("添加课程", systemImage: "plus") {
                    editor = CourseEditorContext(semester: activeSemester)
                }
            }
        }
        .onAppear(perform: loadBackgroundImage)
        .onChange(of: activeTimetable, initial: true) { loadReminderStates() }
        .onChange(of: curriculumStore.studyPeriod, initial: true)
        { _, period in
            if let selectedSemester, !period.contains(year: selectedSemester.year, term: selectedSemester.term)
            {
                self.selectedSemester = nil
            }
        }
        .onChange(of: backgroundImageFilename)
        { _, _ in
            loadBackgroundImage()
        }
        .sheet(item: $editor) { context in
            CourseGroupEditorView(context: context, onSemesterChange: selectSemester)
        }
        .confirmationDialog(
            "移至当前学期",
            isPresented: Binding(get: { groupToMove != nil }, set: { if !$0 { groupToMove = nil } }),
            titleVisibility: .visible,
            presenting: groupToMove
        ) { group in
            Button("移至\(curriculumStore.currentSemester.title)") {
                do {
                    try curriculumStore.saveCourseGroup(group.courses, replacing: group, from: activeSemester,
                                                        to: curriculumStore.currentSemester)
                } catch {
                    showAlert(title: "未移动课程", message: error.localizedDescription)
                }
            }
            Button("取消", role: .cancel) {}
        } message: { group in
            Text("将「\(group.name)」的全部时段和上课提醒从\(activeSemester.title)移至当前学期，周次保持不变。")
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
        .alert(alertTitle, isPresented: $showAlert)
        {
            Button("好的", role: .cancel)
            {
            }
        }
        message:
        {
            Text(alertMessage)
        }
    }

    /// 一张“课程组”卡片：公共资料只显示一次，时间段逐条显示。
    @ViewBuilder
    private func courseGroupCard(_ group: CourseGroup) -> some View
    {
        let color = colorStyle.courseColor(for: group.representative)
        VStack(alignment: .leading, spacing: 10)
        {
            VStack(alignment: .leading, spacing: 2)
            {
                Text(group.displayName)
                    .font(.title2)
                    .fontWeight(.semibold)
                    .lineLimit(2)
                    .foregroundColor(.white)
                    .appTextOpacity()

                if group.displayName != group.name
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
                    "\(Weekday.title(for: course.day) ?? "未知") \(CurriculumClassSchedule.periodText(start: course.start, end: course.endPeriod))"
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

    private func selectSemester(_ semester: CurriculumSemester)
    {
        guard curriculumStore.availableSemesters.contains(semester) else { return }
        selectedSemester = semester == curriculumStore.currentSemester ? nil : semester
    }

    private func confirmDeleteGroup()
    {
        guard let group = pendingDeleteGroup else { return }
        pendingDeleteGroup = nil
        do {
            try curriculumStore.saveCourseGroup([], replacing: group, from: activeSemester, to: activeSemester)
        } catch {
            showAlert(title: "未删除课程", message: error.localizedDescription)
        }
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
            showAlert(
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
                showAlert(
                    title: "导入成功",
                    message: "已将 \(count) 次课程安排导入“\(CurriculumToSystemCalendar.calendarTitle(for: semesterStartSnapshot))”。"
                )
            }
            catch
            {
                showAlert(title: "导入失败", message: error.localizedDescription)
            }
        }
    }

    /// 删除由 App 创建的当前学期专属日历；该操作不受 IAP 限制。
    private func deleteImportedSystemCalendar()
    {
        guard !isCalendarOperationInProgress else { return }
        guard let semesterStartSnapshot = semesterStartDate else
        {
            showAlert(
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
                showAlert(title: "删除成功", message: "已删除“\(title)”及其中的课程事件。")
            }
            catch
            {
                showAlert(title: "删除失败", message: error.localizedDescription)
            }
        }
    }

    /// 统一设置结果提示，避免导入和删除流程各自维护一套 Alert 状态。
    private func showAlert(title: String, message: String)
    {
        alertTitle = title
        alertMessage = message
        showAlert = true
    }

}

#Preview
{
    AllCurriculumSetting()
        .environmentObject(IAPStore.preview(hasActiveSubscription: true))
        .environmentObject(CurriculumStore.shared)
        .environmentObject(User())
}
