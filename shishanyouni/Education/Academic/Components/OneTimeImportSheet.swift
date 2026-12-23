import SwiftUI

struct OneTimeImportSheet: View
{
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var user: User
    @EnvironmentObject private var iapStore: IAPStore
    @AppStorage(PreferenceKey.showCampusPassFeatures) private var showCampusPassFeatures = true
    @AppStorage(PreferenceKey.academicImportSource) private var source = AcademicSource.shishanyouni
    @StateObject private var importer = OneTimeImport()
    @StateObject private var schoolLogin = AcademicLogin()
    @StateObject private var backendMFA = ShishanyouniMFAPresenter()
    @State private var kind: AcademicQueryKind?
    @State private var range = AcademicImportRange()
    @State private var expanded = false
    @State private var mode = OneTimeImport.Mode.records
    @State private var showSubscription = false
    @State private var task: Task<Void, Never>?
    @State private var showAuthorization = false
    @State private var approved = false
    @State private var showResults = false
    @State private var errorMessage: String?

    let account: String

    private var hasPass: Bool { showCampusPassFeatures && iapStore.hasActiveSubscription }
    private var showComponentOptions: Bool { showCampusPassFeatures && kind != .exam }

    private var selectedSource: Binding<AcademicSource> {
        Binding(get: { source }, set: { value in
            source = value
            if value != .direct { mode = .records }
            reset()
        })
    }

    private var includeComponents: Binding<Bool> {
        Binding(get: { mode != .records }, set: { enabled in
            if enabled { source = .direct }
            mode = enabled ? .recordsWithComponents : .records
            reset()
        })
    }

    private var buttonTitle: String {
        if importer.canResume { return "继续导入剩余项目" }
        if importer.hasUnavailable { return "重新检查未开放学期" }
        let period = range.year == nil ? "所有学期" : range.title
        return "一键导入\(period)\(kind?.title ?? "考试和成绩")"
    }

    var body: some View
    {
        NavigationStack
        {
            Form
            {
                importOptions
                    .disabled(task != nil)

                if task != nil {
                    Section {
                        let progress = importer.componentProgress
                        let done = progress?.done ?? importer.processedCount
                        let total = progress?.total ?? importer.total
                        ProgressView(value: Double(done), total: Double(max(total, 1))) {
                            Text(progress.map { "成绩组成 · \($0.course)" } ?? importer.current?.title ?? "正在准备导入")
                        } currentValueLabel: {
                            Text("\(done) / \(total)")
                        }
                    }
                } else if let errorMessage {
                    Section("导入未完成") {
                        Text(errorMessage).foregroundStyle(.secondary)
                        if importer.hasUnavailable {
                            Text("未开放项目已跳过，不再算作剩余项目；学期开放后可点下方按钮重新检查。")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        if let summary = importer.componentSummary { Text(summary).font(.footnote) }
                        if !importer.completed.isEmpty {
                            Button("查看已保存的结果") { showResults = true }
                        }
                    }
                }
            }
            .navigationTitle("导入考试或成绩")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(isPresented: $showSubscription) { SubscriptionView() }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(task == nil ? "取消" : "停止") {
                        if task != nil { cancel() }
                        else { dismiss() }
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if task == nil {
                    AcceptButton(buttonTitle, action: authorize)
                        .padding(.horizontal, 22)
                        .padding(.vertical, 12)
                }
            }
        }
        .presentationDetents([expanded || errorMessage != nil ? .fraction(0.72) : .medium, .large])
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(task != nil)
        .onChange(of: kind) {
            if kind == .exam { mode = .records }
            reset()
        }
        .onChange(of: range, reset)
        .onChange(of: hasPass) {
            if !hasPass && mode != .records {
                cancel()
                mode = .records
                reset()
            }
        }
        .onChange(of: user.account.school_id) { cancel(); dismiss() }
        .onChange(of: user.account.studyDuration) { cancel(); dismiss() }
        .sheet(isPresented: $showAuthorization, onDismiss: {
            if approved { start() }
        }) {
            let scopes = missingScopes
            if let first = scopes.first {
                FeatureAuthorizationSheet(scope: first, additionalScope: scopes.dropFirst().first) { remember in
                    guard user.account.school_id == account else { return }
                    if remember {
                        for scope in scopes { FeatureAuthorizationStore.rememberAuthorization(scope, account: account) }
                    }
                    approved = true
                }
            }
        }
        .sheet(isPresented: $schoolLogin.showCode) { AcademicLoginSheet(login: schoolLogin) }
        .shishanyouniMFA(backendMFA)
        .sheet(isPresented: $showResults, onDismiss: {
            if errorMessage == nil { dismiss() }
        }) {
            if user.account.school_id == account {
                ImportResultsSheet(changes: importer.changes(in: user.academic), kind: kind,
                                   componentSummary: importer.componentSummary)
            }
        }
        .onDisappear(perform: cancel)
    }

    private var importOptions: some View
    {
        Section
        {
            Picker("选择数据源", selection: selectedSource) {
                Text(SchoolServiceName.shishanyouni).tag(AcademicSource.shishanyouni)
                Text("学校直连").tag(AcademicSource.direct)
            }
            .pickerStyle(.menu)

            if showComponentOptions {
                if hasPass {
                    Toggle("导入成绩组成", isOn: includeComponents)
                } else {
                    Button { showSubscription = true } label: {
                        HStack {
                            Text("导入成绩组成").foregroundStyle(.primary)
                            Spacer()
                            Image(systemName: "lock.fill").foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("导入成绩组成，需校园通行证")
                }
            }

            DisclosureGroup("高级选项", isExpanded: $expanded)
            {
                Picker("导入内容", selection: $kind) {
                    Text("全部").tag(AcademicQueryKind?.none)
                    Text("考试").tag(Optional(AcademicQueryKind.exam))
                    Text("成绩").tag(Optional(AcademicQueryKind.grade))
                }
                .pickerStyle(.menu)
                AcademicImportPicker(selection: $range)

                if showComponentOptions {
                    Toggle("重新导入成绩组成", isOn: Binding(
                        get: { mode == .refreshComponents },
                        set: { enabled in
                            mode = enabled ? .refreshComponents : .recordsWithComponents
                            reset()
                        }
                    ))
                    .disabled(!hasPass || mode == .records)
                }
            }
        } footer: {
            if showComponentOptions {
                Text("狮山有你无法导入成绩组成。开启后自动切换至学校直连，逐门查询较慢，默认跳过已有的成绩组成。")
                if expanded {
                    Text("开启「重新导入成绩组成」后，将重新查询所选学期内每门课的成绩组成。")
                }
            } else {
                Text("仅导入已开始的学期，重复记录自动跳过。")
            }
        }
    }

    private var missingScopes: [FeatureAuthorizationScope]
    {
        let requested: [FeatureAuthorizationScope]
        switch kind {
        case .exam: requested = [.exams]
        case .grade: requested = [.grades]
        case nil: requested = [.exams, .grades]
        }
        return requested.filter { !FeatureAuthorizationStore.isAuthorized($0, account: account) }
    }

    private func authorize()
    {
        guard account == user.account.school_id, !account.isEmpty else {
            errorMessage = "请先登录后再导入。"
            return
        }
        if approved || missingScopes.isEmpty { start() }
        else { showAuthorization = true }
    }

    private func start()
    {
        guard task == nil, account == user.account.school_id else { return }
        guard mode == .records || hasPass else { showSubscription = true; return }
        errorMessage = nil
        task = Task {
            defer { task = nil }
            do {
                try await importer.run(user: user, source: source, kind: kind, range: range,
                                       mode: mode, login: schoolLogin, mfa: backendMFA.provider)
                try Task.checkCancellation()
                showResults = true
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            } catch {
                guard account == user.account.school_id else { return }
                if Task.isCancelled {
                    errorMessage = "已停止导入，已保存的记录会保留。"
                } else if error is CancellationError || (error as? CASMFAError) == .cancelled {
                    errorMessage = "已取消验证，之前导入的记录已保存。"
                } else {
                    let title = importer.componentProgress.map { "成绩组成 · \($0.course)" } ?? importer.current?.title
                    errorMessage = [title, error.localizedDescription].compactMap { $0 }.joined(separator: "\n")
                }
            }
        }
    }

    private func reset()
    {
        approved = false
        errorMessage = nil
        importer.reset()
    }

    private func cancel()
    {
        task?.cancel()
        schoolLogin.finishMFA(nil)
        backendMFA.cancel()
    }
}
