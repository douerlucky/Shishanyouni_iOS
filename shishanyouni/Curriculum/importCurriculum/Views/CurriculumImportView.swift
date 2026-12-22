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
        case .academicYear: return "所选学年"
        case .enrollmentPlan: return "全部学期"
        }
    }
}

/// 两种来源各自完成认证和取数；只有选中的来源会写入本地课表。
struct CurriculumImportView: View
{
    @StateObject private var backendMFA = ShishanyouniMFAPresenter()
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var user: User
    @EnvironmentObject private var curriculumStore: CurriculumStore

    /// 管理页跟随最后成功导入的学期。
    let onImported: (CurriculumSemester) -> Void

    @AppStorage(PreferenceKey.curriculumImportSource) private var importSourceRawValue = CurriculumImportSource.shishanyouni.rawValue
    @State private var scope: CurriculumImportScope = .single
    @State private var selectedSemester: CurriculumSemester
    @State private var isImporting = false
    @State private var progressText = ""
    @State private var resultMessage = ""
    @State private var importedSemesters: [CurriculumSemester] = []
    @State private var importedCourseIDsBySemester: [CurriculumSemester: Set<String>] = [:]
    @State private var updatedStartDates: [String] = []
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

    init(initialSemester: CurriculumSemester, onImported: @escaping (CurriculumSemester) -> Void)
    {
        self.onImported = onImported
        _selectedSemester = State(initialValue: initialSemester)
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

    private var availableSemesters: [CurriculumSemester]
    {
        CurriculumSemester.candidates(in: user.account.studyPeriod)
    }

    /// 沿用导入与管理课表的选择。旧选项超出学制或尚未开放时，回到最近可选的学期。
    private var targetSemesters: [CurriculumSemester]
    {
        let available = availableSemesters
        guard let latest = available.last else { return [] }
        let selected = available.contains(selectedSemester) ? selectedSemester : latest
        switch scope
        {
        case .single:
            return [selected]
        case .academicYear:
            return available.filter { $0.year == selected.year }
        case .enrollmentPlan:
            return available
        }
    }

    /// 单个学期成功导入后可一键继续下一个学期；完成第二学期后接下一学年的第一学期。
    private var nextImportSemester: CurriculumSemester?
    {
        let available = availableSemesters
        guard scope == .single, !isImporting,
              importedSemesters.count == 1,
              let imported = importedSemesters.first,
              available.contains(imported)
        else { return nil }
        return available.first { $0 > imported }
    }

    private func continueImportingNextSemester()
    {
        guard let next = nextImportSemester else { return }
        selectedSemester = next
        beginImport()
    }

    private var scopeDescription: String
    {
        switch scope
        {
        case .single:
            return "只导入当前选中的学期。"
        case .academicYear:
            return "只导入所选学年中已开放的学期。"
        case .enrollmentPlan:
            return "按 \(user.account.studyPeriod.duration) 年学制，导入已开放的 \(targetSemesters.count) 个学期。"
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

                // 目标学期已在“导入与管理课表”页选好，这里只读展示，不再重复选择学年。
                Section("导入目标")
                {
                    if let first = targetSemesters.first, let last = targetSemesters.last
                    {
                        if first == last
                        {
                            LabeledContent("学期", value: first.title)
                        }
                        else
                        {
                            Text("\(first.title) 至 \(last.title)")
                        }
                    }
                    else
                    {
                        Text("暂无可导入的学期。")
                            .foregroundStyle(.secondary)
                    }
                }

                Section
                {
                    AcceptButton(isImporting ? "处理中…" : "导入课表")
                    {
                        beginImport()
                    }
                    .disabled(isImporting || targetSemesters.isEmpty)
                    .listRowBackground(Color.clear)
                }
                footer:
                {
                    Text("导入只替换所选学期的导入课程，不会叠加两种来源；手动课程和可匹配的简称、颜色、优先级会保留。手动指定的当前学期保持不变，自动模式会在新学期导入且有开学日期时切换。")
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
            { _, newValue in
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
        // 选择与实际请求共用同一范围，发起请求后固定导入目标。
        let targets = targetSemesters
        guard !isImporting, !targets.isEmpty else { return }
        let username = user.account.school_id
        let selectedSource = source
        isImporting = true
        progressText = "准备导入…"
        resultMessage = ""
        importedSemesters = []
        importedCourseIDsBySemester = [:]
        updatedStartDates = []

        importTask = Task
        {
            defer
            {
                isImporting = false
                progressText = ""
            }
            var emptySemesters: [String] = []
            var failures: [String] = []

            do
            {
                guard !username.isEmpty else { throw CurriculumError.apiError("请先登录账号。") }
                guard username == user.account.school_id else { throw CancellationError() }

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
                    guard username == user.account.school_id else
                    {
                        throw CurriculumError.apiError("账号已更换，已停止导入，请重新导入。")
                    }
                    guard availableSemesters.contains(target) else { throw CancellationError() }
                    progressText = "正在导入 \(target.title)（\(index + 1)/\(targets.count)）"

                    do
                    {
                        let result = try await fetchTimetable(
                            for: target,
                            source: selectedSource,
                            directCookie: directCookie
                        )
                        try Task.checkCancellation()
                        guard availableSemesters.contains(target) else { throw CancellationError() }
                        guard username == user.account.school_id else
                        {
                            throw CurriculumError.apiError("账号已更换，已停止导入，请重新导入。")
                        }
                        guard !result.courses.isEmpty else
                        {
                            emptySemesters.append(target.title)
                            continue
                        }
                        let previousStartDate = curriculumStore.timetable(for: target)?.startDate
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
                        if let latestStartDate = curriculumStore.timetable(for: target)?.startDate,
                           let previousStartDate,
                           latestStartDate != previousStartDate
                        {
                            updatedStartDates.append(
                                "\(target.title)：学校返回的开学日期已更新为 \(formatDate(latestStartDate))"
                            )
                        }
                        onImported(target)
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
                if let countdown = startCountdownText(to: startDate)
                {
                    message += "\n\(countdown)"
                }
            }
            else
            {
                message += "\n\n暂未获取到开学日期，请在该学期课表设置中补录；补录前仍可按周浏览。"
            }
            if !updatedStartDates.isEmpty
            {
                message += "\n\n\(updatedStartDates.joined(separator: "\n"))"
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
        if !updatedStartDates.isEmpty
        {
            lines.append("\n检测到学校更新了开学日期：\n\(updatedStartDates.joined(separator: "\n"))")
        }
        if importedSemesters.isEmpty, emptySemesters.isEmpty, failures.isEmpty
        {
            lines.append("没有可导入的学期。")
        }
        lines.append("\n开学日期可在对应学期的课表设置中调整；未设置时仍可按周浏览。")
        return lines.joined(separator: "\n")
    }

    private func startCountdownText(to startDate: Date) -> String?
    {
        let calendar = Calendar.school
        let today = calendar.startOfDay(for: Date())
        let start = calendar.startOfDay(for: startDate)
        let days = calendar.dateComponents([.day], from: today, to: start).day ?? 0
        guard days > 0 else { return nil }
        return "距离开学还有 \(days) 天"
    }

    @MainActor
    private func fetchFromShishanyouni(year: String, term: String) async throws -> (courses: [Course], startDate: Date?)
    {
        let username = user.account.school_id
        let result = try await ShishanyouniCurriculumImporter.fetchCourses(
            username: username, encryptedPassword: user.account.encryptedPasswordShishanyouni,
            year: year, term: term, mfa: backendMFA.provider
        )
        guard username == user.account.school_id else { throw CancellationError() }
        return result
    }

    @MainActor
    private func academicCookie() async throws -> String
    {
        guard !user.account.encryptedPasswordSchool.isEmpty else { throw CurriculumError.apiError("缺少\(SchoolServiceName.unifiedIdentity)登录信息，请先绑定账号。") }
        return try await SchoolAcademicAPI().loginAndGetCookie(
            username: user.account.school_id, rsaPassword: user.account.encryptedPasswordSchool,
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
        let username = user.account.school_id
        let targets = importedSemesters.filter { availableSemesters.contains($0) }
        guard !targets.isEmpty else { return }
        do
        {
            let cookie = try await academicCookie()
            var total = 0
            var failures: [String] = []

            for target in targets
            {
                try Task.checkCancellation()
                guard username == user.account.school_id else { throw CurriculumError.apiError("账号已更换，未补充考核方式。") }
                guard availableSemesters.contains(target) else { throw CancellationError() }
                progressText = "正在补充 \(target.title) 的考核方式"
                do
                {
                    let methods = try await CurriculumAssessmentService.fetchAssessmentMethods(
                        cookie: cookie,
                        year: String(target.year),
                        appTerm: String(target.term)
                    )
                    try Task.checkCancellation()
                    guard username == user.account.school_id, availableSemesters.contains(target) else { throw CancellationError() }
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
        formatter.timeZone = Calendar.school.timeZone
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
