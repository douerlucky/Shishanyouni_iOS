import SwiftUI

struct ManualAcademicForm: View
{
    struct Request: Identifiable
    {
        let id = UUID()
        let kind: AcademicQueryKind
        let period: AcademicPeriod
        let record: AcademicRecord?
        let account: String
    }

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var user: User
    @EnvironmentObject private var iapStore: IAPStore
    @AppStorage(PreferenceKey.showCampusPassFeatures) private var showCampusPassFeatures = true
    @State private var draft: ManualAcademicEntry
    @State private var errorMessage: String?
    @State private var showSubscription = false

    let request: Request
    let onSaved: (UUID, AcademicPeriod) -> Void

    init(request: Request, onSaved: @escaping (UUID, AcademicPeriod) -> Void)
    {
        self.request = request
        self.onSaved = onSaved
        _draft = State(initialValue: ManualAcademicEntry(period: request.period, record: request.record,
                                                        hasExam: request.kind == .exam))
    }

    private var needsGrade: Bool { request.kind == .grade || request.record?.grade != nil }
    private var hasScore: Bool { !draft.score.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var canSave: Bool {
        !draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && (!needsGrade || hasScore)
    }

    var body: some View
    {
        NavigationStack
        {
            Form
            {
                Section("考试信息")
                {
                    Picker("考试学期", selection: $draft.period) {
                        ForEach(AcademicPeriod.options(in: user.account.studyPeriod), id: \.self) { Text($0.title) }
                    }
                    .onChange(of: draft.period) {
                        if request.record == nil {
                            draft.start = draft.period.initialExamStart()
                            draft.end = draft.start.addingTimeInterval(7200)
                        }
                    }
                    TextField("考试名称，如大学英语四级", text: $draft.name)
                    if request.kind == .grade, request.record?.exams.first == nil {
                        Toggle("同时记录考试安排", isOn: $draft.hasExam)
                    }
                    if draft.hasExam {
                        DatePicker("考试日期", selection: $draft.start, displayedComponents: .date)
                            .environment(\.timeZone, Calendar.school.timeZone)
                        DatePicker("开始时间", selection: $draft.start, displayedComponents: .hourAndMinute)
                            .environment(\.timeZone, Calendar.school.timeZone)
                        DatePicker("结束时间", selection: $draft.end, displayedComponents: .hourAndMinute)
                            .environment(\.timeZone, Calendar.school.timeZone)
                        TextField("考试地点（选填）", text: $draft.location)
                        TextField("座位号（选填）", text: $draft.seat)
                    }
                }

                Section {
                    LabeledContent("考试分数") {
                        TextField(needsGrade ? "分数或等级" : "未出分可留空", text: $draft.score)
                            .multilineTextAlignment(.trailing)
                    }
                    LabeledContent("考试满分") {
                        TextField("选填，如 710", text: $draft.fullScore)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }
                    Toggle("置顶成绩", isOn: $draft.isPinned)
                        .disabled(!hasScore)
                        .onChange(of: hasScore) { if !hasScore { draft.isPinned = false } }
                } header: {
                    Text("成绩")
                } footer: {
                    Text("手动成绩不计入平均分、学分和 GPA。置顶后会显示在成绩页最上方。")
                }
                if let errorMessage { Text(errorMessage).foregroundStyle(.red) }
            }
            .navigationTitle(draft.id == nil ? "手动添加\(request.kind.title)" : "编辑\(request.kind.title)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("保存", action: save).disabled(!canSave) }
            }
            .navigationDestination(isPresented: $showSubscription) { SubscriptionView() }
            .onChange(of: user.account.school_id) { dismiss() }
        }
    }

    private func save()
    {
        guard showCampusPassFeatures, iapStore.hasActiveSubscription else { showSubscription = true; return }
        do {
            if draft.hasExam {
                // 与 Exam 的解析、同一天校验保持同一学校时区。
                let calendar = Calendar.school
                guard let end = calendar.date(bySettingHour: calendar.component(.hour, from: draft.end),
                                              minute: calendar.component(.minute, from: draft.end), second: 0,
                                              of: draft.start) else { throw AcademicStore.StoreError.invalidTime }
                draft.end = end
            }
            let id = try user.saveManualEntry(draft, username: request.account)
            onSaved(id, draft.period)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
