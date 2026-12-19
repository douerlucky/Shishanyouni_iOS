import SwiftUI

private enum CurriculumImportScope: String, CaseIterable, Identifiable
{
    case single
    case academicYear
    case enrollmentPlan

    var id: Self { self }

    var title: String
    {
        switch self
        {
        case .single: return "单个学期"
        case .academicYear: return "整个学年"
        case .enrollmentPlan: return "入学起 5 年"
        }
    }
}

/// 两种来源各自完成认证和取数；只有选中的来源会写入本地课表。
struct CurriculumImportView: View
{
    @StateObject private var backendMFA = ShishanyouniMFAPresenter()
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var userinfo: userInfo
    @EnvironmentObject private var curriculumStore: CurriculumStore

    let initialSemester: CurriculumSemester
    /// 导入成功后回报目标学期与导入来源提供的开学日期。
    let onImported: (CurriculumSemester, Date?) -> Void

    @AppStorage(PreferenceKey.curriculumImportSource) private var importSourceRawValue = CurriculumImportSource.shishanyouni.rawValue
    @State private var scope: CurriculumImportScope = .single
    @State private var year: String
    @State private var term: String
    @State private var isImporting = false
    @State private var progressText = ""
    @State private var resultMessage = ""
    @State private var importedSemesters: [CurriculumSemester] = []
    @State private var importedCourseIDsBySemester: [CurriculumSemester: Set<String>] = [:]
    @State private var importTask: Task<Void, Never>?
    @State private var showAssessmentOffer = false
    @State private var showImportNotice = false

    @State private var showMFASheet = false
    @State private var mfaFromBackend = false
    @State private var mfaPhone = ""
    @State private var mfaCode = ""
    @State private var sendCodeAction: (() async -> String?)?
    @State private var codeContinuation: CheckedContinuation<String?, Never>?
    @State private var pendingMFACode: String?

    init(initialSemester: CurriculumSemester, onImported: @escaping (CurriculumSemester, Date?) -> Void)
    {
        self.initialSemester = initialSemester
        self.onImported = onImported
        _year = State(initialValue: String(initialSemester.year))
        _term = State(initialValue: String(initialSemester.term))
    }

    /// 记住上次选择的导入来源，避免每次重复切换。
    private var source: CurriculumImportSource
    {
        get { CurriculumImportSource(rawValue: importSourceRawValue) ?? .shishanyouni }
        nonmutating set { importSourceRawValue = newValue.rawValue }
    }

    private var sourceBinding: Binding<CurriculumImportSource>
    {
        Binding(get: { source }, set: { source = $0 })
    }

    private var enrollmentYear: Int?
    {
        guard userinfo.username.count >= 4,
              let year = Int(userinfo.username.prefix(4)),
              (2000 ... 2100).contains(year)
        else { return nil }
        return year
    }

    private var availableYears: [String]
    {
        var years = Set(CurriculumSemester.nearbyYears(around: curriculumStore.currentYear))
        years.insert(initialSemester.year)
        years.formUnion(curriculumStore.semesters.map(\.year))
        return years.sorted().map(String.init)
    }

    private var targetSemester: CurriculumSemester
    {
        CurriculumSemester(
            year: Int(year) ?? initialSemester.year,
            term: Int(term) ?? initialSemester.term
        )
    }

    /// 发起导入时固定这些学期；单个学期、整学年或从入学起的 5 个学年。
    private var targetSemesters: [CurriculumSemester]
    {
        switch scope
        {
        case .single:
            return [targetSemester]

        case .academicYear:
            let selectedYear = Int(year) ?? initialSemester.year
            return [CurriculumSemester(year: selectedYear, term: 1), CurriculumSemester(year: selectedYear, term: 2)]

        case .enrollmentPlan:
            return CurriculumSemester.fiveYearPlan(enrollmentYear: enrollmentYear)
        }
    }

    /// 单个学期成功导入后可一键继续下一个学期；完成第二学期后接下一学年的第一学期。
    private var nextImportSemester: CurriculumSemester?
    {
        guard scope == .single, !isImporting,
              importedSemesters.count == 1,
              let imported = importedSemesters.first
        else { return nil }

        if imported.term == 1
        {
            return CurriculumSemester(year: imported.year, term: 2)
        }

        let nextYear = imported.year + 1
        guard availableYears.contains(String(nextYear)) else { return nil }
        return CurriculumSemester(year: nextYear, term: 1)
    }

    private func continueImportingNextSemester()
    {
        guard let next = nextImportSemester else { return }
        year = String(next.year)
        term = String(next.term)
        beginImport()
    }

    private var scopeDescription: String
    {
        switch scope
        {
        case .single:
            return "只导入所选的一个学期。"
        case .academicYear:
            return "连续导入该学年的第一、第二学期。"
        case .enrollmentPlan:
            return "从入学学年开始连续 5 年，共 10 个学期。"
        }
    }

    private var yearPicker: some View
    {
        Picker("学年", selection: $year)
        {
            ForEach(availableYears, id: \.self)
            { value in
                Text(verbatim: "\(value)-\((Int(value) ?? 0) + 1)").tag(value)
            }
        }
    }

    private var termPicker: some View
    {
        Picker("学期", selection: $term)
        {
            Text("第一学期").tag("1")
            Text("第二学期").tag("2")
        }
    }

    var body: some View
    {
        NavigationStack
        {
            ScrollViewReader
            { proxy in
            Form
            {
                Section("导入来源")
                {
                    DataSourceTabs(selection: sourceBinding)
                    Text(source == .shishanyouni
                         ? "通过狮山有你获取课表。完成后可选择登录\(SchoolServiceName.academicPlatform)补充考核方式。"
                         : "使用\(SchoolServiceName.unifiedIdentity)账号直接登录\(SchoolServiceName.academicPlatform)。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .disabled(isImporting)

                Section("导入范围")
                {
                    Picker("范围", selection: $scope)
                    {
                        ForEach(CurriculumImportScope.allCases)
                        { scope in
                            Text(scope.title).tag(scope)
                        }
                    }
                    Text(scopeDescription)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .disabled(isImporting)

                Section("导入学期")
                {
                    switch scope
                    {
                    case .single:
                        yearPicker
                        termPicker
                    case .academicYear:
                        yearPicker
                    case .enrollmentPlan:
                        if let first = targetSemesters.first, let last = targetSemesters.last
                        {
                            Text("\(first.title) 至 \(last.title)")
                        }
                    }
                }
                .disabled(isImporting)

                Section
                {
                    AcceptButton(isImporting ? "处理中…" : "导入课表")
                    {
                        beginImport()
                    }
                    .disabled(isImporting)
                    .listRowBackground(Color.clear)
                }
                footer:
                {
                    Text("导入只替换所选学期的导入课程，不会叠加两种来源；手动课程和可匹配的简称、颜色、优先级会保留。导入不会自动切换当前学期。")
                }

                if isImporting
                {
                    VStack(spacing: 10)
                    {
                        ProgressView()
                        Text(progressText.isEmpty ? "正在处理，请稍候" : progressText)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 8)
                    .accessibilityElement(children: .combine)
                }
                if !resultMessage.isEmpty
                {
                    Section("导入结果")
                    {
                        Text(resultMessage)
                            .font(.subheadline)
                            .textSelection(.enabled)

                        if let next = nextImportSemester
                        {
                            Button
                            {
                                continueImportingNextSemester()
                            }
                            label:
                            {
                                HStack
                                {
                                    Spacer()
                                    Text("继续导入 \(next.title)")
                                        .fontWeight(.semibold)
                                    Spacer()
                                }
                            }
                            .listRowSeparator(.hidden)
                        }
                    }
                    .id("importResult")
                }
            }
            .navigationTitle("导入课表")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar
            {
                ToolbarItem(placement: .cancellationAction)
                {
                    Button("完成") { dismiss() }
                        .disabled(isImporting)
                }
            }
            .alert("是否使用\(SchoolServiceName.unifiedIdentity)账号登录\(SchoolServiceName.academicPlatform)？", isPresented: $showAssessmentOffer)
            {
                Button("继续补充考核方式")
                {
                    importTask = Task { await supplementAssessmentMethods() }
                }
                if let next = nextImportSemester
                {
                    Button("继续导入 \(next.title)")
                    {
                        continueImportingNextSemester()
                    }
                }
                Button("暂不补充", role: .cancel) {}
            }
            message:
            {
                Text("狮山有你课表已导入。可继续从\(SchoolServiceName.academicPlatform)补充“考试／考查”，可能需要短信验证；跳过不影响已导入的课表。")
            }
            .alert("课表导入结果", isPresented: $showImportNotice)
            {
                if let next = nextImportSemester
                {
                    Button("继续导入 \(next.title)")
                    {
                        continueImportingNextSemester()
                    }
                }
                Button("确定", role: .cancel) {}
            }
            message: { Text(resultMessage) }
            .sheet(isPresented: $showMFASheet, onDismiss: finishCodeRequest)
            {
                MFACodeInputSheet(
                    maskedPhone: mfaPhone, code: $mfaCode, fromShishanyouni: mfaFromBackend,
                    onSendCode: $sendCodeAction,
                    onCancel: { dismissMFASheet(with: nil) },
                    onConfirm: { dismissMFASheet(with: mfaCode.trimmingCharacters(in: .whitespacesAndNewlines)) }
                )
            }
            .onChange(of: resultMessage)
            { newValue in
                guard !newValue.isEmpty else { return }
                withAnimation(.easeOut(duration: 0.25))
                {
                    proxy.scrollTo("importResult", anchor: .top)
                }
            }
            }
        }
        .shishanyouniMFA(backendMFA)
        .interactiveDismissDisabled(isImporting)
        .onDisappear
        {
            importTask?.cancel()
            pendingMFACode = nil
            showMFASheet = false
            finishCodeRequest()
        }
    }

    @MainActor
    private func beginImport()
    {
        guard !isImporting else { return }
        isImporting = true
        progressText = "准备导入…"
        resultMessage = ""
        importedSemesters = []
        importedCourseIDsBySemester = [:]

        // 发起请求时固定目标学期列表，避免请求过程中界面选择变化导致写错学期。
        let targets = targetSemesters
        importTask = Task
        {
            defer
            {
                isImporting = false
                progressText = ""
            }
            let username = userinfo.username
            let selectedSource = source
            var emptySemesters: [String] = []
            var failures: [String] = []

            do
            {
                guard !username.isEmpty else { throw CurriculumError.apiError("请先登录账号。") }

                // 直连只需登录一次，随后逐学期读取；狮山有你按学期分别取数。
                let directCookie: String?
                if selectedSource == .direct
                {
                    directCookie = try await academicCookie()
                }
                else
                {
                    directCookie = nil
                }

                for (index, target) in targets.enumerated()
                {
                    try Task.checkCancellation()
                    guard username == userinfo.username else
                    {
                        throw CurriculumError.apiError("账号已更换，已停止导入，请重新导入。")
                    }
                    progressText = "正在导入 \(target.title)（\(index + 1)/\(targets.count)）"

                    do
                    {
                        let result = try await fetchTimetable(
                            for: target,
                            source: selectedSource,
                            directCookie: directCookie
                        )
                        try Task.checkCancellation()
                        guard username == userinfo.username else
                        {
                            throw CurriculumError.apiError("账号已更换，已停止导入，请重新导入。")
                        }
                        guard !result.courses.isEmpty else
                        {
                            emptySemesters.append(target.title)
                            continue
                        }
                        guard curriculumStore.replaceImportedCourses(
                            result.courses,
                            for: target,
                            semesterStart: result.startDate,
                            source: selectedSource
                        ) else
                        {
                            failures.append("\(target.title)：保存失败，原课表未更改")
                            continue
                        }

                        importedSemesters.append(target)
                        importedCourseIDsBySemester[target] = Set(result.courses.map(\.id))
                        onImported(target, result.startDate)
                    }
                    catch is CancellationError
                    {
                        throw CancellationError()
                    }
                    catch
                    {
                        failures.append("\(target.title)：\(error.localizedDescription)")
                    }
                }

                resultMessage = importSummary(
                    targets: targets,
                    source: selectedSource,
                    emptySemesters: emptySemesters,
                    failures: failures
                )

                if selectedSource == .shishanyouni, !importedSemesters.isEmpty
                {
                    showAssessmentOffer = true
                }
                else
                {
                    showImportNotice = true
                }
            }
            catch is CancellationError
            {
                resultMessage = importedSemesters.isEmpty
                    ? "导入已取消，课表未更改。"
                    : "导入已取消，已完成 \(importedSemesters.count) 个学期的导入，其余学期未更改。"
                showImportNotice = true
            }
            catch
            {
                let partial = importedSemesters.isEmpty
                    ? ""
                    : "\n\n已完成 \(importedSemesters.count) 个学期的导入，其余学期未更改。"
                resultMessage = "导入失败：\(error.localizedDescription)\(partial)"
                showImportNotice = true
            }
        }
    }

    @MainActor
    private func fetchTimetable(
        for target: CurriculumSemester,
        source selectedSource: CurriculumImportSource,
        directCookie: String?
    ) async throws -> (courses: [Course], startDate: Date?)
    {
        switch selectedSource
        {
        case .shishanyouni:
            return try await fetchFromShishanyouni(
                year: String(target.year),
                term: String(target.term)
            )
        case .direct:
            // 教务导入只使用 CAS 凭据和学校接口，不依赖狮山有你的绑定或 Token。
            guard let directCookie else
            {
                throw CurriculumError.apiError("缺少\(SchoolServiceName.unifiedIdentity)登录信息，请先绑定账号。")
            }
            return try await AcademicCurriculumImporter.fetchCourses(
                cookie: directCookie,
                year: String(target.year),
                term: String(target.term)
            )
        }
    }

    /// 汇总本次导入结果；单个学期沿用原有说明，多学期逐条列出。
    @MainActor
    private func importSummary(
        targets: [CurriculumSemester],
        source selectedSource: CurriculumImportSource,
        emptySemesters: [String],
        failures: [String]
    ) -> String
    {
        func importedCourses(in target: CurriculumSemester) -> [Course]
        {
            guard let timetable = curriculumStore.timetable(for: target),
                  let ids = importedCourseIDsBySemester[target]
            else { return [] }
            return timetable.courses.filter { ids.contains($0.id) }
        }

        func detailLine(for target: CurriculumSemester) -> String
        {
            let imported = importedCourses(in: target)
            let regularCount = imported.filter { $0.courseType == .regular }.count
            let others = imported.filter { $0.courseType == .other }
            let dateText = curriculumStore.timetable(for: target)?.startDate.map(formatDate) ?? "未获取到开学日期"
            var line = "\(target.title)：\(regularCount) 条普通排课、\(others.count) 门其他课程"
            if !others.isEmpty
            {
                line += "（\(others.map(\.name).joined(separator: "、"))）"
            }
            return line + "；\(dateText)"
        }

        if targets.count == 1,
           let target = importedSemesters.first,
           emptySemesters.isEmpty,
           failures.isEmpty
        {
            let imported = importedCourses(in: target)
            let regularCount = imported.filter { $0.courseType == .regular }.count
            let others = imported.filter { $0.courseType == .other }
            var message = "已通过\(selectedSource.title)导入到 \(target.title)：\(regularCount) 条普通排课、\(others.count) 门其他课程。手动课程已保留。"
            if !others.isEmpty
            {
                message += "\n\n其他课程：\(others.map(\.name).joined(separator: "、"))。\n实践课程及其他课程已放入“所有课程”，可查看、编辑周次；没有固定时段的课程不占用课表格子。"
            }
            if let startDate = curriculumStore.timetable(for: target)?.startDate
            {
                message += "\n\n开学日期为 \(formatDate(startDate))，可在课表设置中调整。"
            }
            else
            {
                message += "\n\n暂未获取到开学日期，请在该学期课表设置中补录；补录前仍可按周浏览。"
            }
            return message
        }

        var lines: [String] = []
        if !importedSemesters.isEmpty
        {
            lines.append("已通过\(selectedSource.title)完成 \(importedSemesters.count) 个学期的导入，手动课程已保留：")
            lines.append(contentsOf: importedSemesters.map(detailLine))
        }
        if !emptySemesters.isEmpty
        {
            lines.append("\n未查到课程，原课表未更改：\(emptySemesters.joined(separator: "、"))")
        }
        if !failures.isEmpty
        {
            lines.append("\n导入失败，原课表未更改：\n\(failures.joined(separator: "\n"))")
        }
        if importedSemesters.isEmpty, emptySemesters.isEmpty, failures.isEmpty
        {
            lines.append("没有可导入的学期。")
        }
        lines.append("\n开学日期可在对应学期的课表设置中调整；未设置时仍可按周浏览。")
        return lines.joined(separator: "\n")
    }

    @MainActor
    private func fetchFromShishanyouni(year: String, term: String) async throws -> (courses: [Course], startDate: Date?)
    {
        let username = userinfo.username
        let result = try await ShishanyouniCurriculumImporter.fetchCourses(
            username: username, encryptedPassword: userinfo.encryptedPasswordShishanyouni,
            year: year, term: term, mfa: backendMFA.provider
        )
        guard username == userinfo.username else { throw CancellationError() }
        return result
    }

    @MainActor
    private func academicCookie() async throws -> String
    {
        guard !userinfo.encryptedPasswordSchool.isEmpty else { throw CurriculumError.apiError("缺少\(SchoolServiceName.unifiedIdentity)登录信息，请先绑定账号。") }
        return try await SchoolAcademicAPI().loginAndGetCookie(
            username: userinfo.username, rsaPassword: userinfo.encryptedPasswordSchool,
            mfaCodeProvider: { phone in
                await requestCode(phone: phone ?? "", fromBackend: false, send: MFACodeContext.activeSendCodeAction)
            }
        )
    }

    @MainActor
    private func supplementAssessmentMethods() async
    {
        guard !importedSemesters.isEmpty else { return }
        isImporting = true
        defer
        {
            isImporting = false
            progressText = ""
        }
        let username = userinfo.username
        let targets = importedSemesters
        do
        {
            let cookie = try await academicCookie()
            var total = 0
            var failures: [String] = []

            for target in targets
            {
                try Task.checkCancellation()
                guard username == userinfo.username else { throw CurriculumError.apiError("账号已更换，未补充考核方式。") }
                progressText = "正在补充 \(target.title) 的考核方式"
                do
                {
                    let methods = try await CurriculumAssessmentService.fetchAssessmentMethods(
                        cookie: cookie,
                        year: String(target.year),
                        appTerm: String(target.term)
                    )
                    let importedIDs = importedCourseIDsBySemester[target] ?? []
                    total += curriculumStore.supplementAssessmentMethods(
                        methods,
                        for: target,
                        importedCourseIDs: importedIDs
                    )
                }
                catch is CancellationError
                {
                    throw CancellationError()
                }
                catch
                {
                    failures.append("\(target.title)：\(error.localizedDescription)")
                }
            }

            if failures.isEmpty
            {
                resultMessage += total > 0
                    ? "\n\n已从\(SchoolServiceName.academicPlatform)为 \(total) 条排课补充考核方式。"
                    : "\n\n\(SchoolServiceName.academicPlatform)没有返回可匹配的考试／考查信息，已导入的课表保留。"
            }
            else
            {
                if total > 0
                {
                    resultMessage += "\n\n已从\(SchoolServiceName.academicPlatform)为 \(total) 条排课补充考核方式。"
                }
                resultMessage += "\n\n部分学期未补充考核方式：\n\(failures.joined(separator: "\n"))\n已导入的课表保留。"
            }
        }
        catch is CancellationError {}
        catch { resultMessage += "\n\n未补充考核方式：\(error.localizedDescription)\n已导入的课表保留。" }
    }

    private func formatDate(_ date: Date) -> String
    {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy年M月d日"
        return formatter.string(from: date)
    }

    @MainActor
    private func requestCode(phone: String, fromBackend: Bool, send: (() async -> String?)?) async -> String?
    {
        guard !Task.isCancelled else { return nil }
        mfaPhone = phone
        mfaCode = ""
        mfaFromBackend = fromBackend
        sendCodeAction = send
        pendingMFACode = nil
        return await withCheckedContinuation
        { continuation in
            codeContinuation = continuation
            showMFASheet = true
        }
    }

    @MainActor
    private func dismissMFASheet(with code: String?)
    {
        pendingMFACode = code
        showMFASheet = false
    }

    /// 等验证 Sheet 的收起转场结束再继续请求，避免结果提示被尚未收起的 Sheet 挡住。
    @MainActor
    private func finishCodeRequest()
    {
        codeContinuation?.resume(returning: pendingMFACode)
        codeContinuation = nil
        pendingMFACode = nil
        sendCodeAction = nil
    }
}
