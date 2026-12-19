import SwiftUI

/// 各学年设置入口：按学年查看第一、第二学期的开学日期、课表导入和清除课程。
struct AcademicYearSettingsView: View
{
    @EnvironmentObject private var userinfo: userInfo
    @EnvironmentObject private var curriculum: CurriculumStore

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
        var years = Set(CurriculumSemester.candidateYears(enrollmentYear: enrollmentYear))
        years.formUnion(curriculum.semesters.map(\.year))
        years.insert(curriculum.currentYear)
        return years.sorted
        { lhs, rhs in
            if lhs == curriculum.currentYear { return true }
            if rhs == curriculum.currentYear { return false }
            return lhs > rhs
        }
    }

    var body: some View
    {
        List
        {
            Section
            {
                ForEach(availableYears, id: \.self)
                { year in
                    NavigationLink
                    {
                        AcademicYearTermSettingsView(
                            year: year,
                            initialTerm: year == curriculum.currentYear ? curriculum.currentTerm : 1
                        )
                    }
                    label:
                    {
                        HStack(alignment: .firstTextBaseline, spacing: 8)
                        {
                            VStack(alignment: .leading, spacing: 3)
                            {
                                Text(verbatim: "\(year)-\(year + 1) 学年")
                                Text(summary(for: year))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            if year == curriculum.currentYear
                            {
                                Text("当前")
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
            header:
            {
                Text("选择学年")
            }
            footer:
            {
                Text("每个学年的第一、第二学期分别设置开学日期、导入课表和清除课程。")
            }
        }
        .navigationTitle("各学年设置")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func summary(for year: Int) -> String
    {
        let first = curriculum.timetable(for: CurriculumSemester(year: year, term: 1))
        let second = curriculum.timetable(for: CurriculumSemester(year: year, term: 2))
        let firstText = first.map { "\($0.courses.count) 门" } ?? "暂无课表"
        let secondText = second.map { "\($0.courses.count) 门" } ?? "暂无课表"
        return "第一学期 \(firstText) · 第二学期 \(secondText)"
    }
}

/// 单个学年的详细设置：在上下学期之间切换，管理开学日期、课表导入与清除课程。
private struct AcademicYearTermSettingsView: View
{
    let year: Int
    @State private var selectedTerm: Int

    @EnvironmentObject private var userinfo: userInfo
    @EnvironmentObject private var curriculumStore: CurriculumStore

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

    init(year: Int, initialTerm: Int = 1)
    {
        self.year = year
        _selectedTerm = State(initialValue: (1 ... 2).contains(initialTerm) ? initialTerm : 1)
    }

    private var semester: CurriculumSemester
    {
        CurriculumSemester(year: year, term: selectedTerm)
    }

    private var academicYearTitle: String
    {
        "\(year)-\(year + 1) 学年"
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
        .navigationTitle(academicYearTitle)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showImportPicker)
        {
            CurriculumImportView(initialSemester: semester)
            { importedSemester, _ in
                if importedSemester == semester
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
        .onChange(of: selectedTerm)
        { _ in
            loadTimetable()
        }
    }

    // MARK: - Section

    private var termSection: some View
    {
        Section
        {
            Picker("学期", selection: $selectedTerm)
            {
                Text("第一学期").tag(1)
                Text("第二学期").tag(2)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
        header:
        {
            Text("学期")
        }
        footer:
        {
            Text("开学日期、课表导入和清除课程只影响所选学期。")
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

    private var saveSection: some View
    {
        Section
        {
            AcceptButton("保存设置", action: saveSettings)
                .disabled(!hasUserSelectedDate)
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
        guard hasUserSelectedDate, let tempStartDate else { return }
        guard curriculumStore.saveSemesterStartDate(tempStartDate, for: semester) else { return }
        hasUserSelectedDate = false
        showSaveConfirmation = true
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
        AcademicYearSettingsView()
    }
    .environmentObject(userInfo())
    .environmentObject(CurriculumStore.shared)
}
