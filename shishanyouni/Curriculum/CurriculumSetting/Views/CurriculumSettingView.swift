import SwiftUI

/// 课表设置入口：切换当前学年，并按学年进入开学日期、课表导入、清除课程等详细设置。
struct CurriculumSettingView: View
{
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var userinfo: userInfo
    @EnvironmentObject private var iapStore: IAPStore
    @EnvironmentObject private var curriculumStore: CurriculumStore

    /// 打开设置时课表页正在显示的学期，作为“各学年设置”的默认目标。
    @State private var settingsSemester: CurriculumSemester

    init(initialSemester: CurriculumSemester)
    {
        _settingsSemester = State(initialValue: initialSemester)
    }

    @AppStorage(PreferenceKey.showNoonPeriod) private var showNoonPeriod = false
    @AppStorage(PreferenceKey.showEveningPeriod) private var showEveningPeriod = false
    @AppStorage(PreferenceKey.scheduleNotificationMinutes) private var notificationMinutes: Int = 10

    @State private var showSubscription = false
    @State private var pendingNotificationCount = 0

    private var enrollmentYear: Int?
    {
        guard userinfo.username.count >= 4,
              let year = Int(userinfo.username.prefix(4)),
              (2000 ... 2100).contains(year)
        else { return nil }
        return year
    }

    private var availableYears: [Int]
    {
        var years = Set(CurriculumSemester.nearbyYears(around: curriculumStore.currentYear))
        years.formUnion(curriculumStore.semesters.map(\.year))
        years.insert(curriculumStore.currentYear)
        return years.sorted(by: >)
    }

    private var currentYearBinding: Binding<Int>
    {
        Binding(
            get: { curriculumStore.currentYear },
            set: { year in
                guard year != curriculumStore.currentYear else { return }
                curriculumStore.setCurrentYear(year)
            }
        )
    }

    var body: some View
    {
        NavigationStack
        {
            Form
            {
                academicYearSection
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
                }
            }
        }
        .sheet(isPresented: $showSubscription)
        {
            SubscriptionView()
        }
        .onChange(of: curriculumStore.currentSemester)
        { newValue in
            // 在设置页切换当前学年后，“各学年设置”也默认进入刚选中的学年。
            settingsSemester = newValue
        }
    }

    private var academicYearSection: some View
    {
        Section
        {
            Picker("学年", selection: currentYearBinding)
            {
                ForEach(availableYears, id: \.self)
                { year in
                    Text(verbatim: "\(year)-\(year + 1) 学年").tag(year)
                }
            }
            .pickerStyle(.menu)

            NavigationLink
            {
                AcademicYearSettingsView(initialSemester: settingsSemester)
            }
            label:
            {
                VStack(alignment: .leading, spacing: 3)
                {
                    Text("各学年设置")
                    Text("开学日期、课表导入、清除课程")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 2)
            }
        }
        header:
        {
            Text("当前学年")
        }
        footer:
        {
            let automatic = curriculumStore.isUsingAutomaticSemester ? " · 随日期自动" : ""
            Text("当前学期：\(curriculumStore.currentSemester.title)\(automatic)。切换学年会保留当前上/下学期，并同步刷新课表、首页、提醒与 Widget。")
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
            { newValue in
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
                 : "尚未设置上课提醒，请在「全部课程」中为课程开启提醒")
                .font(.caption)
        }
        .onAppear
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
        .environmentObject(userInfo())
        .environmentObject(IAPStore.preview(hasActiveSubscription: true))
        .environmentObject(CurriculumStore.shared)
}
