import SwiftUI

/// 各学年设置：通过学期下拉框选择当前学年前后各两个学年的任意学期，管理开学日期、课表导入与清除课程。
struct AcademicYearSettingsView: View
{
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var userinfo: userInfo
    @EnvironmentObject private var curriculumStore: CurriculumStore

    @State private var selectedSemester: CurriculumSemester
    @State private var courses: [Course] = []
    @State private var tempStartDate: Date?
    @State private var hasLoadedSemester = false
    @State private var hasUserSelectedDate = false
    @State private var showSaveConfirmation = false
    @State private var showImportPicker = false
    @State private var showSemesterStartDatePicker = false
    @State private var draftSemesterStartDate = Date()
    @State private var showClearImportedConfirmation = false
    @State private var showClearManualConfirmation = false
    @State private var showClearAllConfirmation = false
    @State private var hasPendingImportConfirmation = false
    @State private var showExitConfirmation = false

    init(initialSemester: CurriculumSemester)
    {
        _selectedSemester = State(
            initialValue: initialSemester.isValid ? initialSemester : CurriculumSemester.inferred(on: Date())
        )
    }

    private var enrollmentYear: Int?
    {
        guard userinfo.username.count >= 4,
              let year = Int(userinfo.username.prefix(4)),
              (2000 ... 2100).contains(year)
        else { return nil }
        return year
    }

    /// 当前学年前后各两个学年的 10 个学期，再合并已保存的学期、当前学期和入口学期。
    private var availableSemesters: [CurriculumSemester]
    {
        var result = Set(CurriculumSemester.nearbyCandidates(around: curriculumStore.currentYear))
        result.formUnion(curriculumStore.semesters.map(\.semester))
        result.insert(curriculumStore.currentSemester)
        result.insert(selectedSemester)
        return result.sorted(by: >)
    }

    private var semester: CurriculumSemester
    {
        selectedSemester
    }

    var body: some View
    {
        Form
        {
            termSection
            dateSection
            importSection
            clearSection
            saveSection
        }
        .navigationTitle("各学年设置")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar
        {
            ToolbarItem(placement: .navigationBarLeading)
            {
                Button(action: requestExit)
                {
                    Image(systemName: "chevron.left")
                        .fontWeight(.medium)
                }
                .accessibilityLabel("返回")
            }
        }
        .alert("是否保存当前设置？", isPresented: $showExitConfirmation)
        {
            Button("保存") { saveAndExit() }
            Button("取消", role: .cancel) {}
        }
        message:
        {
            Text(hasPendingImportConfirmation
                 ? "课表已导入，尚未手动保存。是否保存当前设置后离开？"
                 : "当前有尚未保存的设置，是否保存后离开？")
        }
        .sheet(isPresented: $showImportPicker)
        {
            CurriculumImportView(initialSemester: semester)
            { importedSemester, _ in
                // 课表数据已写入；这里只提示用户是否完成本页的保存确认。
                hasPendingImportConfirmation = true
                // 导入可能来自“继续下一学期”，关闭导入页后跟着显示最后导入的学期。
                if importedSemester != selectedSemester
                {
                    selectedSemester = importedSemester
                }
                else
                {
                    loadTimetable()
                }
            }
        }
        .sheet(isPresented: $showSemesterStartDatePicker)
        {
            semesterStartDatePickerView
        }
        .onAppear
        {
            loadTimetableIfNeeded()
        }
        .onChange(of: selectedSemester)
        { _ in
            loadTimetable()
        }
    }

    // MARK: - Section

    private var termSection: some View
    {
        Section
        {
            Picker("学期", selection: $selectedSemester)
            {
                ForEach(availableSemesters)
                { semester in
                    Text(semester.title).tag(semester)
                }
            }
            .pickerStyle(.menu)
        }
        header:
        {
            Text("选择学期")
        }
        footer:
        {
            Text("可选当前学年前后各两个学年的 10 个学期；下面的开学日期、课表导入和清除课程只影响所选学期。")
        }
    }

    private var dateSection: some View
    {
        Section
        {
            if tempStartDate == nil
            {
                Button
                {
                    draftSemesterStartDate = Calendar.current.startOfDay(for: Date())
                    showSemesterStartDatePicker = true
                }
                label:
                {
                    HStack
                    {
                        Text("开学日期")
                        Spacer()
                        Text("未设置")
                            .foregroundStyle(.secondary)
                    }
                }
                .listRowSeparator(.hidden)
            }
            else
            {
                DatePicker(
                    "开学日期",
                    selection: semesterStartDateBinding,
                    displayedComponents: [.date]
                )
                .environment(\.locale, Locale(identifier: "zh_CN"))
                .listRowSeparator(.hidden)
            }
        }
        header:
        {
            Text("开学日期 · \(semester.title)")
        }
    }

    private var importSection: some View
    {
        Section
        {
            Button
            {
                showImportPicker = true
            }
            label:
            {
                if userinfo.username.isEmpty
                {
                    Text("请先在个人页面登录")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity)
                }
                else
                {
                    HStack
                    {
                        Spacer()
                        Text("导入课表")
                            .fontWeight(.semibold)
                        Spacer()
                    }
                }
            }
            .disabled(userinfo.username.isEmpty)
            .listRowSeparator(.hidden)
        }
        header:
        {
            Text("课表导入")
        }
    }

    private var clearSection: some View
    {
        Section
        {
            Button(role: .destructive)
            {
                showClearImportedConfirmation = true
            }
            label:
            {
                HStack
                {
                    Spacer()
                    Text("清除导入的课程").fontWeight(.semibold)
                    Spacer()
                }
            }
            .disabled(courses.filter { !$0.isManual }.isEmpty)
            .listRowSeparator(.hidden)

            Button(role: .destructive)
            {
                showClearManualConfirmation = true
            }
            label:
            {
                HStack
                {
                    Spacer()
                    Text("清除手动添加的课程").fontWeight(.semibold)
                    Spacer()
                }
            }
            .disabled(courses.filter { $0.isManual }.isEmpty)
            .listRowSeparator(.hidden)

            Button(role: .destructive)
            {
                showClearAllConfirmation = true
            }
            label:
            {
                HStack
                {
                    Spacer()
                    Text("清除所有课程").fontWeight(.semibold)
                    Spacer()
                }
            }
            .disabled(courses.isEmpty)
            .listRowSeparator(.hidden)
        }
        header:
        {
            Text("清除课程")
        }
        footer:
        {
            let importedCount = courses.filter { !$0.isManual }.count
            let manualCount = courses.filter { $0.isManual }.count
            Text("导入课程 \(importedCount) 门 · 手动课程 \(manualCount) 门").font(.caption)
        }
        .alert("确认清除导入的课程", isPresented: $showClearImportedConfirmation)
        {
            Button("取消", role: .cancel) {}
            Button("清除", role: .destructive) { clearImportedCourses() }
        }
        message:
        {
            Text("将删除所有自动导入的课程，手动添加的课程不受影响。")
        }
        .alert("确认清除手动添加的课程", isPresented: $showClearManualConfirmation)
        {
            Button("取消", role: .cancel) {}
            Button("清除", role: .destructive) { clearManualCourses() }
        }
        message:
        {
            Text("将删除所有手动添加的课程，导入课程不受影响。")
        }
        .alert("确认清除所有课程", isPresented: $showClearAllConfirmation)
        {
            Button("取消", role: .cancel) {}
            Button("清除", role: .destructive) { clearAllCourses() }
        }
        message:
        {
            Text("此操作将删除全部课程，包括导入和手动添加的，无法恢复。")
        }
    }

    private var hasPendingSaveChanges: Bool
    {
        hasUserSelectedDate || hasPendingImportConfirmation
    }

    private var saveSection: some View
    {
        Section
        {
            AcceptButton("保存设置", action: saveSettings)
                .disabled(!hasPendingSaveChanges)
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 12, trailing: 16))
        }
        .alert("设置已保存", isPresented: $showSaveConfirmation)
        {
            Button("好的", role: .cancel) {}
        }
        message:
        {
            if let tempStartDate
            {
                Text("开学日期已更新为 \(formatDate(tempStartDate))")
            }
            else
            {
                Text("设置已保存")
            }
        }
    }

    private var semesterStartDatePickerView: some View
    {
        NavigationStack
        {
            VStack
            {
                DatePicker(
                    "本学期开学日期",
                    selection: $draftSemesterStartDate,
                    displayedComponents: [.date]
                )
                .datePickerStyle(.graphical)
                .environment(\.locale, Locale(identifier: "zh_CN"))
                .padding()

                Spacer()
            }
            .navigationTitle("设置开学日期")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar
            {
                ToolbarItem(placement: .navigationBarLeading)
                {
                    Button("取消") { showSemesterStartDatePicker = false }
                }
                ToolbarItem(placement: .navigationBarTrailing)
                {
                    Button("确定")
                    {
                        updateSemesterStartDate(draftSemesterStartDate)
                        showSemesterStartDatePicker = false
                    }
                }
            }
        }
        .presentationDetents([.medium])
        .interactiveDismissDisabled()
    }

    // MARK: - 数据读写

    private func persistCourses()
    {
        curriculumStore.saveCourses(courses, for: semester)
    }

    private func clearImportedCourses()
    {
        courses = courses.filter { $0.isManual }
        persistCourses()
        print("✅ 已清除导入课程，保留手动课程 \(courses.count) 门")
    }

    private func clearManualCourses()
    {
        courses = courses.filter { !$0.isManual }
        persistCourses()
        print("✅ 已清除手动课程，保留导入课程 \(courses.count) 门")
    }

    private func clearAllCourses()
    {
        courses = []
        persistCourses()
        print("✅ 所有课程已清空")
    }

    /// 将所选日期调整为该周的周一。
    private func adjustToMonday(_ date: Date)
    {
        var cal = Calendar.current
        cal.firstWeekday = 2
        let weekday = cal.component(.weekday, from: date)
        let offset = weekday == 1 ? -6 : -(weekday - 2)
        if offset != 0, let monday = cal.date(byAdding: .day, value: offset, to: date)
        {
            tempStartDate = monday
        }
    }

    private func saveSettings()
    {
        guard hasPendingSaveChanges else { return }
        guard persistPendingSettings() else { return }
        showSaveConfirmation = true
    }

    private func requestExit()
    {
        if hasPendingSaveChanges
        {
            showExitConfirmation = true
        }
        else
        {
            dismiss()
        }
    }

    private func saveAndExit()
    {
        if hasPendingSaveChanges
        {
            guard persistPendingSettings() else { return }
        }
        dismiss()
    }

    /// 保存已改动的开学日期，并清除“导入后待确认保存”的状态。
    @discardableResult
    private func persistPendingSettings() -> Bool
    {
        if hasUserSelectedDate
        {
            guard let tempStartDate,
                  curriculumStore.saveSemesterStartDate(tempStartDate, for: semester)
            else { return false }
        }
        hasUserSelectedDate = false
        hasPendingImportConfirmation = false
        return true
    }

    private var semesterStartDateBinding: Binding<Date>
    {
        Binding(
            get: { tempStartDate ?? Calendar.current.startOfDay(for: Date()) },
            set: updateSemesterStartDate
        )
    }

    private func updateSemesterStartDate(_ date: Date)
    {
        hasUserSelectedDate = true
        tempStartDate = date
        adjustToMonday(date)
    }

    private func loadTimetableIfNeeded()
    {
        guard !hasLoadedSemester else { return }
        loadTimetable()
    }

    private func loadTimetable()
    {
        hasLoadedSemester = true
        let timetable = curriculumStore.timetable(for: semester)
        courses = timetable?.courses ?? []
        tempStartDate = timetable?.startDate
        hasUserSelectedDate = false
    }

    private func formatDate(_ date: Date) -> String
    {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "zh_CN")
        fmt.dateFormat = "yyyy年MM月dd日 (EEEE)"
        return fmt.string(from: date)
    }
}


#Preview
{
    NavigationStack
    {
        AcademicYearSettingsView(initialSemester: CurriculumSemester(year: 2025, term: 1))
    }
    .environmentObject(userInfo())
    .environmentObject(CurriculumStore.shared)
}
