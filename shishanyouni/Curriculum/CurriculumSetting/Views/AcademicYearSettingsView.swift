import SwiftUI

/// 这里的学期只指定操作目标，切换它不会改变当前学期。
struct AcademicYearSettingsView: View
{
    @EnvironmentObject private var user: User
    @EnvironmentObject private var curriculumStore: CurriculumStore
    @State private var selectedSemester: CurriculumSemester
    @State private var showImportPicker = false
    @State private var editingDateFor: CurriculumSemester?
    @State private var draftStartDate = Date()
    @State private var dateSaveFailed = false
    @State private var showClearImportedConfirmation = false
    @State private var showClearManualConfirmation = false
    @State private var showClearAllConfirmation = false
    @State private var saveFailed = false

    init(initialSemester: CurriculumSemester)
    {
        _selectedSemester = State(initialValue: initialSemester)
    }

    private var semester: CurriculumSemester
    {
        curriculumStore.availableSemesters.contains(selectedSemester) ? selectedSemester : curriculumStore.currentSemester
    }

    var body: some View
    {
        let target = semester
        let timetable = curriculumStore.timetable(for: target)
        let courses = timetable?.courses ?? []
        let manual = courses.filter(\.isManual)
        let imported = courses.filter { !$0.isManual }

        Form {
            Section {
                Picker("管理学期", selection: Binding(get: { semester }, set: { selectedSemester = $0 })) {
                    ForEach(curriculumStore.availableSemesters) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.menu)

                Button("导入课表") { showImportPicker = true }
                    .disabled(user.account.school_id.isEmpty)
            } footer: {
                if user.account.school_id.isEmpty { Text("登录后可从学校导入课表。") }
            }

            Section {
                if let startDate = timetable?.startDate {
                    DatePicker("开学日期", selection: Binding(
                        get: { startDate },
                        set: { saveFailed = !curriculumStore.saveSemesterStartDate($0, for: target) }
                    ), displayedComponents: .date)
                    .datePickerStyle(.compact)
                    .environment(\.locale, Locale(identifier: "zh_CN"))
                } else {
                    Button {
                        draftStartDate = Date()
                        editingDateFor = target
                    } label: {
                        LabeledContent("开学日期", value: "未设置")
                    }
                }
            }

            Section {
                Button("清除导入的课程", role: .destructive) { showClearImportedConfirmation = true }
                    .disabled(imported.isEmpty)
                    .alert("清除\(semester.title)的导入课程？", isPresented: $showClearImportedConfirmation) {
                        Button("清除", role: .destructive) { saveCourses(manual) }
                        Button("取消", role: .cancel) {}
                    } message: { Text("手动添加的课程会保留。") }

                Button("清除手动添加的课程", role: .destructive) { showClearManualConfirmation = true }
                    .disabled(manual.isEmpty)
                    .alert("清除\(semester.title)的手动课程？", isPresented: $showClearManualConfirmation) {
                        Button("清除", role: .destructive) { saveCourses(imported) }
                        Button("取消", role: .cancel) {}
                    } message: { Text("学校导入的课程会保留。") }

                Button("清除所有课程", role: .destructive) { showClearAllConfirmation = true }
                    .disabled(courses.isEmpty)
                    .alert("清除\(semester.title)的所有课程？", isPresented: $showClearAllConfirmation) {
                        Button("清除", role: .destructive) { saveCourses([]) }
                        Button("取消", role: .cancel) {}
                    } message: { Text("将删除该学期导入和手动添加的全部课程，无法恢复。") }
            } footer: {
                Text("导入课程 \(imported.count) 条 · 手动课程 \(manual.count) 条")
            }
        }
        .environment(\.timeZone, Calendar.school.timeZone)
        .navigationTitle("导入与管理课表")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showImportPicker) {
            CurriculumImportView(initialSemester: semester) { selectedSemester = $0 }
        }
        .sheet(item: $editingDateFor) { target in
            NavigationStack {
                DatePicker("开学日期", selection: $draftStartDate, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .environment(\.locale, Locale(identifier: "zh_CN"))
                    .environment(\.timeZone, Calendar.school.timeZone)
                    .padding()
                    .navigationTitle("设置开学日期")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("取消") { editingDateFor = nil }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("确定") {
                                if curriculumStore.saveSemesterStartDate(draftStartDate, for: target) {
                                    editingDateFor = nil
                                } else {
                                    dateSaveFailed = true
                                }
                            }
                        }
                    }
                    .alert("开学日期保存失败，请重试", isPresented: $dateSaveFailed) {
                        Button("好的", role: .cancel) {}
                    }
            }
            .presentationDetents([.medium, .large])
        }
        .alert("保存失败，原课表已保留", isPresented: $saveFailed) {
            Button("好的", role: .cancel) {}
        }
    }

    private func saveCourses(_ courses: [Course])
    {
        saveFailed = !curriculumStore.saveCourses(courses, for: semester)
    }
}

#Preview
{
    NavigationStack
    {
        AcademicYearSettingsView(initialSemester: CurriculumSemester(year: 2025, term: 1))
    }
    .environmentObject(User())
    .environmentObject(CurriculumStore.shared)
}
