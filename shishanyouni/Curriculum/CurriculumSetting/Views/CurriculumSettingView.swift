import SwiftUI

/// 当前学期只在这里设置。导入与管理可以单独选择目标学期。
struct CurriculumSettingView: View
{
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var iapStore: IAPStore
    @EnvironmentObject private var curriculumStore: CurriculumStore

    /// 管理课表时默认沿用打开设置前正在浏览的学期。
    @State private var settingsSemester: CurriculumSemester

    init(initialSemester: CurriculumSemester)
    {
        _settingsSemester = State(initialValue: initialSemester)
    }

    @AppStorage(PreferenceKey.showNoonPeriod) private var showNoonPeriod = false
    @AppStorage(PreferenceKey.showEveningPeriod) private var showEveningPeriod = false
    @AppStorage(PreferenceKey.scheduleNotificationMinutes) private var notificationMinutes: Int = 10

    @State private var pendingArchiveSemester: CurriculumSemester?
    @State private var showSubscription = false
    @State private var pendingNotificationCount = 0

    var body: some View
    {
        NavigationStack
        {
            Form
            {
                Section {
                    Picker("当前学期", selection: semesterSelection) {
                        Text("自动（\(curriculumStore.automaticSemester.shortTitle)）")
                            .tag(nil as CurriculumSemester?)
                        ForEach(curriculumStore.availableSemesters) { semester in
                            Text(semester.title).tag(Optional(semester))
                        }
                    }
                    .pickerStyle(.menu)

                    NavigationLink("导入与管理课表") {
                        AcademicYearSettingsView(initialSemester: settingsSemester)
                    }
                }

                if let pending = curriculumStore.pendingLegacyTimetable {
                    archiveSection(pending)
                }

                notificationSection
                periodSection
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar
            {
                ToolbarItem(placement: .navigationBarLeading)
                {
                    Button(action: { dismiss() }) { Image(systemName: "xmark") }
                        .accessibilityLabel("关闭设置")
                }
            }
        }
        .sheet(isPresented: $showSubscription)
        {
            SubscriptionView()
        }
        .onChange(of: curriculumStore.currentSemester)
        { _, newValue in
            settingsSemester = newValue
        }
    }

    private var semesterSelection: Binding<CurriculumSemester?>
    {
        Binding(get: { curriculumStore.manualSemester }, set: { semester in
            if let semester {
                curriculumStore.setCurrentSemester(semester)
            } else {
                curriculumStore.useAutomaticSemester()
            }
        })
    }

    private func archiveSection(_ pending: PendingLegacyTimetable) -> some View
    {
        Section("旧课表待确认") {
            Text("有 \(pending.courseCount) 门旧版课程需要确认所属学期。")
            if let date = pending.startDate {
                Text("原开学日期 \(date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, timeZone: Calendar.school.timeZone)))")
                    .foregroundStyle(.secondary)
            }
            Menu("选择归档学期", systemImage: "tray.and.arrow.down") {
                ForEach(curriculumStore.availableSemesters) { semester in
                    Button(semester.title) { pendingArchiveSemester = semester }
                }
            }
        }
        .confirmationDialog("确认归档学期", isPresented: Binding(
            get: { pendingArchiveSemester != nil },
            set: { if !$0 { pendingArchiveSemester = nil } }
        ), titleVisibility: .visible, presenting: pendingArchiveSemester) { semester in
            Button("归档到 \(semester.title)") {
                curriculumStore.confirmPendingLegacyTimetable(in: semester)
            }
            Button("取消", role: .cancel) {}
        }
    }

    private var notificationSection: some View
    {
        Section
        {
            Picker("提前提醒", selection: $notificationMinutes)
            {
                Text("5分钟").tag(5)
                Text("10分钟").tag(10)
                Text("15分钟").tag(15)
            }
            .onChange(of: notificationMinutes)
            { _, newValue in
                CurriculumNotificationManager.shared.reminderMinutesBefore = newValue
                curriculumStore.refreshCurrentTimetableDependents()
            }

            Button
            {
                CurriculumNotificationManager.shared.clearAllReminderPreferences()
                CurriculumNotificationManager.shared.cancelAllClassReminders()
                pendingNotificationCount = 0
            }
            label:
            {
                HStack
                {
                    Spacer()
                    Text("清除所有上课提醒")
                        .fontWeight(.semibold)
                        .foregroundColor(.red)
                    Spacer()
                }
            }
            .listRowSeparator(.hidden)
        }
        header:
        {
            Text("上课提醒")
        }
        footer:
        {
            Text(pendingNotificationCount > 0
                 ? "当前已设置 \(pendingNotificationCount) 个上课提醒"
                 : "请在「所有课程」中开启上课提醒")
                .font(.caption)
        }
        .onChange(of: curriculumStore.currentSemester, initial: true)
        {
            CurriculumNotificationManager.shared.pendingNotificationCount
            { count in
                pendingNotificationCount = count
            }
        }
    }

    private var periodSection: some View
    {
        Section
        {
            premiumPeriodToggle(
                title: "显示中午时段",
                time: "11:40–14:30",
                isOn: $showNoonPeriod
            )

            premiumPeriodToggle(
                title: "显示晚上时段",
                time: "18:10–19:00",
                isOn: $showEveningPeriod
            )
        }
        header:
        {
            Text("时段设置")
        }
        footer:
        {
            Text("中午和晚上时段属于校园通行证功能。关闭后仅隐藏对应行，已安排的课程不会被删除。")
                .font(.caption)
        }
    }

    private func premiumPeriodToggle(
        title: String,
        time: String,
        isOn: Binding<Bool>
    ) -> some View
    {
        Toggle(isOn: premiumPeriodBinding(isOn))
        {
            HStack(spacing: 10)
            {
                Image(systemName: iapStore.hasActiveSubscription ? "clock.badge.checkmark" : "lock.fill")
                    .foregroundStyle(iapStore.hasActiveSubscription ? .blue : .orange)

                VStack(alignment: .leading, spacing: 2)
                {
                    Text(title)
                    Text(time)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .tint(.accentColor)
        .listRowSeparator(.hidden)
    }

    /// 未开通时仍允许点击开关，以便直接进入购买页；运行时实际显示还会再次校验权益。
    private func premiumPeriodBinding(_ storage: Binding<Bool>) -> Binding<Bool>
    {
        Binding(
            get: { storage.wrappedValue && iapStore.hasActiveSubscription },
            set: { wantsToShow in
                guard wantsToShow else
                {
                    storage.wrappedValue = false
                    return
                }

                guard iapStore.hasActiveSubscription else
                {
                    showSubscription = true
                    return
                }

                storage.wrappedValue = true
            }
        )
    }
}

#Preview
{
    CurriculumSettingView(initialSemester: CurriculumSemester(year: 2025, term: 1))
        .environmentObject(User())
        .environmentObject(IAPStore.preview(hasActiveSubscription: true))
        .environmentObject(CurriculumStore.shared)
}
