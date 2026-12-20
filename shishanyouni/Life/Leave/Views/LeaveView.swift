import SwiftUI

struct LeaveView: View
{
    @EnvironmentObject private var user: User
    @State private var account = ""
    @State private var requestID = UUID()
    @State private var api: LeaveAPI?
    @State private var schema: LeaveFormSchema?
    @State private var isLoading = false
    @State private var isSubmitting = false
    @State private var errorMessage: String?
    @State private var hasUnclosedLeave: Bool?
    @State private var type = ""
    @State private var startDate = Date()
    @State private var endDate = Date().addingTimeInterval(86400)
    @State private var destinationCode = ""
    @State private var destinationName = ""
    @State private var address = ""
    @State private var reason = ""
    @State private var showRegionPicker = false
    @State private var pendingDraft: LeaveDraft?
    @State private var showConfirmation = false
    @State private var resultMessage: String?
    @State private var showResult = false
    @State private var submissionState: LeaveSubmissionState?

    @State private var showMFASheet = false
    @State private var mfaMaskedPhone = ""
    @State private var mfaCode = ""
    @State private var mfaContinuation: CheckedContinuation<String?, Never>?
    @State private var mfaSendCodeAction: (() async -> String?)?

    var body: some View
    {
        Group
        {
            if account != user.account.school_id || (schema == nil && isLoading)
            {
                ProgressView("正在加载请假信息…")
            }
            else if let schema
            {
                leaveForm(schema)
            }
            else if let errorMessage
            {
                ContentUnavailableView
                {
                    Label("无法加载请假表单", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(errorMessage)
                } actions: {
                    Button("重试") { Task { await load() } }
                    schoolWebsiteLink
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("请假申请")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar
        {
            ToolbarItem(placement: .topBarTrailing)
            {
                if let api
                {
                    NavigationLink("我的请假")
                    {
                        LeaveRecordsView(api: api, account: account)
                        {
                            self.api = nil
                            errorMessage = "学工会话已失效，请下拉刷新重新连接。"
                        }
                    }
                        .disabled(isLoading || isSubmitting)
                }
            }
        }
        .task(id: user.account.school_id)
        {
            if account != user.account.school_id { reset(for: user.account.school_id) }
            if schema == nil { await load() }
        }
        .onChange(of: user.account.encryptedPasswordSchool)
        {
            reset(for: user.account.school_id)
            Task { await load() }
        }
        .onDisappear
        {
            requestID = UUID()
            isLoading = false
            isSubmitting = false
            resolveMFACode(nil)
        }
        .onAppear
        {
            if account == user.account.school_id { submissionState = LeaveSubmissionStore.state(for: account) }
        }
        .sheet(isPresented: $showMFASheet)
        {
            MFACodeInputSheet(
                maskedPhone: mfaMaskedPhone,
                code: $mfaCode,
                onSendCode: $mfaSendCodeAction,
                onCancel: { resolveMFACode(nil) },
                onConfirm: { resolveMFACode(mfaCode.trimmingCharacters(in: .whitespacesAndNewlines)) }
            )
        }
        .sheet(isPresented: $showRegionPicker)
        {
            if let schema
            {
                LeaveRegionPicker(regions: schema.regions)
                { code, name in
                    destinationCode = code
                    destinationName = name
                }
            }
        }
        .alert("确认提交请假申请", isPresented: $showConfirmation, presenting: pendingDraft)
        { draft in
            Button("取消", role: .cancel) {}
            Button("确认提交") { Task { await submit(draft) } }
        } message: { draft in
            Text(confirmationText(for: draft))
        }
        .alert("请假申请", isPresented: $showResult)
        {
            Button("好的", role: .cancel) {}
        } message: {
            Text(resultMessage ?? "")
        }
    }

    private func leaveForm(_ schema: LeaveFormSchema) -> some View
    {
        Form
        {
            if let submissionState
            {
                Section
                {
                    if submissionState == .awaitingResult
                    {
                        Text("上次提交结果尚未确认，请先查看“我的请假”或学工系统网页。")
                        Button("已核对，重新填写") { clearSubmissionState() }
                    }
                    else
                    {
                        Text("请假申请已提交，可在“我的请假”查看审批状态。")
                        Button("填写新的请假申请") { clearSubmissionState() }
                    }
                }
            }
            if let hasUnclosedLeave
            {
                if hasUnclosedLeave
                {
                    Section
                    {
                        Label("存在未完结的请假记录，请先在“我的请假”中查看。", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                    }
                }
            }
            else
            {
                Section
                {
                    Label("暂未确认是否有未完结的请假记录。", systemImage: "exclamationmark.circle")
                        .foregroundStyle(.secondary)
                }
            }

            Section("申请人")
            {
                LabeledContent("姓名", value: schema.defaults["xm"] ?? "—")
                LabeledContent("学号", value: schema.defaults["xh"] ?? account)
            }

            Section
            {
                Picker("请假类型", selection: $type)
                {
                    Text("请选择").tag("")
                    ForEach(schema.leaveTypes) { option in Text(option.label).tag(option.value) }
                }
                DatePicker("开始时间", selection: $startDate, displayedComponents: [.date, .hourAndMinute])
                    .environment(\.timeZone, LeaveDateFormat.schoolTimeZone)
                DatePicker("结束时间", selection: $endDate, displayedComponents: [.date, .hourAndMinute])
                    .environment(\.timeZone, LeaveDateFormat.schoolTimeZone)
                LabeledContent("请假天数", value: "\(LeaveDateFormat.days(from: startDate, to: endDate)) 天")
                Button { showRegionPicker = true } label: {
                    HStack
                    {
                        Text("前往地址")
                        Spacer()
                        Text(destinationName.isEmpty ? "请选择" : destinationName)
                            .foregroundStyle(.secondary)
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                }
                .foregroundStyle(.primary)
                TextField("详细地址", text: $address, axis: .vertical)
                TextField("请假事由", text: $reason, axis: .vertical)
                    .lineLimit(3 ... 6)
            } header: {
                Text("请假信息")
            } footer: {
                Text("时间按北京时间填写。附件或涉及课程可在学工系统网页办理。")
            }

            if let errorMessage
            {
                Section { Text(errorMessage).foregroundStyle(.orange) }
            }

            Section
            {
                Button
                {
                    prepareSubmission(schema)
                } label: {
                    HStack
                    {
                        Spacer()
                        if isSubmitting { ProgressView().padding(.trailing, 4) }
                        Text(isSubmitting ? "正在提交…" : "提交请假申请")
                        Spacer()
                    }
                }
                .disabled(isLoading || isSubmitting || api == nil || submissionState != nil)
                .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
                if api == nil
                {
                    Button { Task { await load() } } label: {
                        Text("重新连接学工系统")
                            .frame(maxWidth: .infinity, alignment: .center)
                            .contentShape(Rectangle())
                    }
                    .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
                }
                schoolWebsiteLink
            }
        }
        .disabled(isSubmitting)
        .refreshable { await load() }
    }

    private var schoolWebsiteLink: some View
    {
        Link(destination: URL(string: SchoolDirectAPI.studentAffairsOrigin)!)
        {
            Text("打开学工系统网页")
                .frame(maxWidth: .infinity, alignment: .center)
                .contentShape(Rectangle())
        }
    }

    private func confirmationText(for draft: LeaveDraft) -> String
    {
        let typeName = schema?.leaveTypes.first(where: { $0.value == draft.type })?.label ?? draft.type
        return "类型：\(typeName)\n时间：\(LeaveDateFormat.string(from: draft.start)) 至 \(LeaveDateFormat.string(from: draft.end))\n" +
            "请假天数：\(LeaveDateFormat.days(from: draft.start, to: draft.end)) 天\n" +
            "前往：\(destinationName) \(draft.address)\n事由：\(draft.reason)"
    }

    @MainActor
    private func prepareSubmission(_ schema: LeaveFormSchema)
    {
        let draft = LeaveDraft(
            type: type,
            start: Date(timeIntervalSince1970: floor(startDate.timeIntervalSince1970 / 60) * 60),
            end: Date(timeIntervalSince1970: floor(endDate.timeIntervalSince1970 / 60) * 60),
            destination: destinationCode,
            address: address,
            reason: reason
        )
        do
        {
            _ = try LeaveAPI.submissionFields(schema: schema, draft: draft, validDays: "0")
            pendingDraft = draft
            showConfirmation = true
            errorMessage = nil
        }
        catch { errorMessage = error.localizedDescription }
    }

    @MainActor
    private func submit(_ draft: LeaveDraft) async
    {
        guard !isSubmitting, let api, let schema, account == user.account.school_id,
              LeaveSubmissionStore.state(for: account) == nil else { return }
        let currentRequest = requestID
        let currentAccount = account
        let password = user.account.encryptedPasswordSchool
        isSubmitting = true
        errorMessage = nil
        var requestSent = false
        defer { if requestID == currentRequest { isSubmitting = false } }
        do
        {
            let validDays = try await api.validDays(schema: schema, draft: draft)
            guard isCurrent(currentRequest, account: currentAccount, password: password) else { return }
            LeaveSubmissionStore.set(.awaitingResult, for: currentAccount)
            submissionState = .awaitingResult
            requestSent = true
            try await api.submit(schema: schema, draft: draft, validDays: validDays)
            LeaveSubmissionStore.set(.submitted, for: currentAccount)
            guard isCurrent(currentRequest, account: currentAccount, password: password) else { return }
            submissionState = .submitted
            resultMessage = "申请已提交，可在“我的请假”查看学校审批状态。"
            showResult = true
        }
        catch
        {
            if requestSent, case LeaveAPIError.schoolMessage = error
            {
                LeaveSubmissionStore.set(nil, for: currentAccount)
            }
            guard isCurrent(currentRequest, account: currentAccount, password: password) else { return }
            if case LeaveAPIError.sessionUnavailable = error { self.api = nil }
            if requestSent
            {
                if case LeaveAPIError.schoolMessage = error
                {
                    submissionState = nil
                    errorMessage = error.localizedDescription
                }
                else
                {
                    errorMessage = "提交结果暂未确认，请先到“我的请假”或学工系统网页核对，再决定是否重试。"
                }
            }
            else
            {
                errorMessage = error.localizedDescription
            }
        }
    }

    @MainActor
    private func load() async
    {
        if account != user.account.school_id { reset(for: user.account.school_id) }
        guard !isLoading, !isSubmitting else { return }
        let currentAccount = user.account.school_id
        let password = user.account.encryptedPasswordSchool
        let currentRequest = UUID()
        requestID = currentRequest
        isLoading = true
        errorMessage = nil
        defer { if requestID == currentRequest { isLoading = false } }
        do
        {
            guard !currentAccount.isEmpty, !password.isEmpty else { throw LeaveViewError.schoolAccountRequired }
            let currentAPI: LeaveAPI
            if let api
            {
                currentAPI = api
            }
            else
            {
                let login = SchoolAcademicAPI(serviceURL: SchoolDirectAPI.studentAffairsCASLoginURL, followServiceRedirects: true)
                let cookie = try await login.loginAndGetCookie(
                    username: currentAccount,
                    rsaPassword: password,
                    mfaCodeProvider: { phone in await requestMFACode(maskedPhone: phone, request: currentRequest) }
                )
                guard isCurrent(currentRequest, account: currentAccount, password: password) else { return }
                currentAPI = try LeaveAPI(cookieHeader: cookie)
                try await currentAPI.verifyAccount(currentAccount)
                guard isCurrent(currentRequest, account: currentAccount, password: password) else { return }
                api = currentAPI
            }

            let form = try await currentAPI.fetchForm()
            guard isCurrent(currentRequest, account: currentAccount, password: password) else { return }
            schema = form
            do
            {
                let open = try await currentAPI.hasUnclosedLeave()
                guard isCurrent(currentRequest, account: currentAccount, password: password) else { return }
                hasUnclosedLeave = open
            }
            catch
            {
                guard isCurrent(currentRequest, account: currentAccount, password: password) else { return }
                if case LeaveAPIError.sessionUnavailable = error { self.api = nil }
                hasUnclosedLeave = nil
            }
        }
        catch
        {
            guard isCurrent(currentRequest, account: currentAccount, password: password) else { return }
            if case LeaveAPIError.sessionUnavailable = error { api = nil }
            errorMessage = error.localizedDescription
        }
    }

    @MainActor
    private func reset(for newAccount: String)
    {
        requestID = UUID()
        resolveMFACode(nil)
        account = newAccount
        submissionState = LeaveSubmissionStore.state(for: newAccount)
        api = nil
        schema = nil
        isLoading = false
        isSubmitting = false
        errorMessage = nil
        hasUnclosedLeave = nil
        type = ""
        startDate = Date()
        endDate = Date().addingTimeInterval(86400)
        destinationCode = ""
        destinationName = ""
        address = ""
        reason = ""
        showRegionPicker = false
        pendingDraft = nil
        showConfirmation = false
        showResult = false
    }

    @MainActor
    private func clearSubmissionState()
    {
        LeaveSubmissionStore.set(nil, for: account)
        submissionState = nil
        type = ""
        destinationCode = ""
        destinationName = ""
        address = ""
        reason = ""
        errorMessage = nil
        Task { await load() }
    }

    private func isCurrent(_ request: UUID, account: String, password: String) -> Bool
    {
        !Task.isCancelled && requestID == request && self.account == account && user.account.school_id == account
            && user.account.encryptedPasswordSchool == password
    }

    @MainActor
    private func requestMFACode(maskedPhone: String?, request: UUID) async -> String?
    {
        guard requestID == request, account == user.account.school_id else { return nil }
        mfaMaskedPhone = maskedPhone ?? ""
        mfaCode = ""
        mfaSendCodeAction = MFACodeContext.activeSendCodeAction
        return await withCheckedContinuation
        { continuation in
            mfaContinuation = continuation
            showMFASheet = true
        }
    }

    @MainActor
    private func resolveMFACode(_ code: String?)
    {
        showMFASheet = false
        mfaContinuation?.resume(returning: code)
        mfaContinuation = nil
        mfaSendCodeAction = nil
    }
}

private enum LeaveViewError: LocalizedError
{
    case schoolAccountRequired
    var errorDescription: String? { "请先在账号页面绑定统一身份认证账号，再使用请假功能。" }
}
