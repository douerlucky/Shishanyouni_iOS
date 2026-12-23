import SwiftUI

struct TeachingEvaluationView: View
{
    @EnvironmentObject private var user: User
    @State private var account = ""
    @State private var requestID = UUID()
    @State private var api: TeachingEvaluationAPI?
    @State private var snapshot: TeachingEvaluationSnapshot?
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var browser: EvaluationBrowserContext?
    @State private var refreshAfterBrowser = false

    @State private var showMFASheet = false
    @State private var mfaMaskedPhone = ""
    @State private var mfaCode = ""
    @State private var mfaContinuation: CheckedContinuation<String?, Never>?
    @State private var mfaSendCodeAction: (() async -> String?)?

    var body: some View
    {
        Group
        {
            if account != user.account.school_id
            {
                ProgressView("正在切换账号…")
            }
            else if let snapshot
            {
                evaluationList(snapshot)
            }
            else if isLoading
            {
                ProgressView("正在加载评教信息…")
            }
            else if let errorMessage
            {
                ContentUnavailableView
                {
                    Label("无法加载评教信息", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(errorMessage)
                } actions: {
                    Button("重试") { Task { await reload() } }
                    if api != nil
                    {
                        Button("进入教务评教页面") { openBrowser() }
                    }
                    if !user.account.school_id.isEmpty
                    {
                        Button("在教务网页登录") { openManualLogin() }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("学生评教")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar
        {
            ToolbarItem(placement: .topBarTrailing)
            {
                Button { Task { await reload() } } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .disabled(isLoading)
                .accessibilityLabel("刷新评教信息")
            }
        }
        .task(id: user.account.school_id)
        {
            if account != user.account.school_id
            {
                reset(for: user.account.school_id)
            }
            if snapshot == nil { await reload() }
        }
        .onChange(of: user.account.encryptedPasswordSchool)
        {
            reset(for: user.account.school_id)
            Task { await reload() }
        }
        .onDisappear
        {
            requestID = UUID()
            isLoading = false
            resolveMFACode(nil)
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
        .sheet(item: $browser, onDismiss: browserDidDismiss)
        { context in
            TeachingEvaluationBrowser(
                cookies: context.api?.cookiesForWeb() ?? [],
                initialURL: context.initialURL,
                manualLogin: context.api == nil
            )
            { cookies in
                if let browserAPI = context.api, account == context.account,
                   user.account.school_id == context.account, api === browserAPI
                {
                    browserAPI.replaceCookiesFromWeb(cookies)
                }
                browser = nil
            }
            .interactiveDismissDisabled()
        }
    }

    private func evaluationList(_ snapshot: TeachingEvaluationSnapshot) -> some View
    {
        let notice = snapshot.summary.notice
            .replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        return List
        {
            Section
            {
                HStack(spacing: 8)
                {
                    summaryItem("未评", count: snapshot.summary.pendingCount, color: .orange)
                    summaryItem("已保存", count: snapshot.summary.savedCount, color: .blue)
                    summaryItem("已提交", count: snapshot.summary.submittedCount, color: .green)
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
            }

            if !notice.isEmpty || errorMessage != nil
            {
                Section
                {
                    if !notice.isEmpty
                    {
                        Text(notice)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    if let errorMessage
                    {
                        Label(errorMessage, systemImage: "exclamationmark.triangle")
                            .font(.footnote)
                            .foregroundStyle(.orange)
                    }
                }
            }

            Section
            {
                Button("进入教务评教页面", systemImage: "arrow.up.forward.app") { openBrowser() }
                    .disabled(isLoading || api == nil)
            }

            Section("评教任务")
            {
                if snapshot.evaluations.isEmpty
                {
                    Text("当前没有评教任务")
                        .foregroundStyle(.secondary)
                }
                else
                {
                    ForEach(Array(snapshot.evaluations.enumerated()), id: \.offset)
                    { _, evaluation in
                        if evaluation.isSubmitted
                        {
                            evaluationRow(evaluation)
                        }
                        else
                        {
                            Button { openBrowser() } label: { evaluationRow(evaluation) }
                                .buttonStyle(.plain)
                                .disabled(isLoading || api == nil)
                                .accessibilityHint("打开教务评教列表后选择对应课程")
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .refreshable { await reload() }
        .overlay(alignment: .top)
        {
            if isLoading { ProgressView().padding(8).background(.regularMaterial, in: Capsule()) }
        }
    }

    private func summaryItem(_ title: String, count: Int?, color: Color) -> some View
    {
        VStack(spacing: 5)
        {
            Text(count.map(String.init) ?? "—")
                .font(.title2.bold())
                .monospacedDigit()
            Text(title)
                .font(.caption)
        }
        .foregroundStyle(color)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(color.opacity(0.10), in: RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .combine)
    }

    private func evaluationRow(_ evaluation: TeachingEvaluation) -> some View
    {
        HStack(alignment: .top, spacing: 12)
        {
            VStack(alignment: .leading, spacing: 5)
            {
                Text(evaluation.courseName.isEmpty ? "未知课程" : evaluation.courseName)
                    .font(.headline)
                if !evaluation.teacherName.isEmpty
                {
                    Text("教师 \(evaluation.teacherName)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                if !evaluation.className.isEmpty
                {
                    Text("教学班 \(evaluation.className)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            Text(evaluation.displayStatus)
                .font(.caption.weight(.medium))
                .foregroundStyle(evaluation.isSubmitted ? .green : evaluation.isSaved ? .blue : .orange)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }

    @MainActor
    private func reset(for newAccount: String)
    {
        requestID = UUID()
        resolveMFACode(nil)
        account = newAccount
        api = nil
        snapshot = nil
        errorMessage = nil
        isLoading = false
        refreshAfterBrowser = false
        browser = nil
    }

    @MainActor
    private func reload() async
    {
        if account != user.account.school_id { reset(for: user.account.school_id) }
        guard !isLoading else { return }
        let currentAccount = user.account.school_id
        let password = user.account.encryptedPasswordSchool
        let currentRequest = UUID()
        requestID = currentRequest
        isLoading = true
        errorMessage = nil
        defer { if requestID == currentRequest { isLoading = false } }

        do
        {
            guard !currentAccount.isEmpty else
            {
                throw TeachingEvaluationViewError.schoolAccountRequired
            }
            guard !password.isEmpty else
            {
                throw user.account.requiresPasswordReentry
                    ? TeachingEvaluationViewError.passwordReentryRequired
                    : TeachingEvaluationViewError.schoolAccountRequired
            }
            let currentAPI: TeachingEvaluationAPI
            if let api
            {
                currentAPI = api
            }
            else
            {
                let login = SchoolAcademicAPI(
                    serviceURL: SchoolDirectAPI.jwglLoginServiceURL,
                    followServiceRedirects: true
                )
                let cookie = try await login.loginAndGetCookie(
                    username: currentAccount,
                    rsaPassword: password,
                    mfaCodeProvider: { phone in
                        await requestMFACode(maskedPhone: phone, request: currentRequest)
                    }
                )
                guard isCurrent(currentRequest, account: currentAccount, password: password) else { return }
                currentAPI = try TeachingEvaluationAPI(cookieHeader: cookie)
                api = currentAPI
            }

            let result = try await currentAPI.load()
            guard isCurrent(currentRequest, account: currentAccount, password: password) else { return }
            api = currentAPI
            snapshot = result
        }
        catch
        {
            guard isCurrent(currentRequest, account: currentAccount, password: password) else { return }
            if case TeachingEvaluationError.sessionUnavailable = error
            {
                api = nil
                // 教务返回登录页说明缓存会话已失效：清掉 30 分钟 Cookie 缓存，重试时才会真正重登。
                SchoolAcademicAPI.clearCachedCookie(
                    username: currentAccount,
                    serviceURL: SchoolDirectAPI.jwglLoginServiceURL
                )
            }
            errorMessage = error.localizedDescription
        }
    }

    private func isCurrent(_ request: UUID, account: String, password: String) -> Bool
    {
        !Task.isCancelled && requestID == request && user.account.school_id == account && self.account == account
            && user.account.encryptedPasswordSchool == password
    }

    @MainActor
    private func openBrowser()
    {
        guard let api, account == user.account.school_id else { return }
        refreshAfterBrowser = true
        browser = EvaluationBrowserContext(account: account, api: api, initialURL: SchoolDirectAPI.teachingEvaluationPageURL)
    }

    @MainActor
    private func openManualLogin()
    {
        guard account == user.account.school_id, !account.isEmpty else { return }
        refreshAfterBrowser = false
        browser = EvaluationBrowserContext(account: account, api: nil, initialURL: SchoolDirectAPI.teachingSystemLoginURL)
    }

    @MainActor
    private func browserDidDismiss()
    {
        guard refreshAfterBrowser, account == user.account.school_id, api != nil else { return }
        refreshAfterBrowser = false
        Task { await reload() }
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

private struct EvaluationBrowserContext: Identifiable
{
    let id = UUID()
    let account: String
    let api: TeachingEvaluationAPI?
    let initialURL: String
}

private enum TeachingEvaluationViewError: LocalizedError
{
    case schoolAccountRequired
    case passwordReentryRequired

    var errorDescription: String?
    {
        switch self
        {
        case .schoolAccountRequired:
            return "请先在账号页面绑定统一身份认证账号，再查询学生评教。"
        case .passwordReentryRequired:
            return Account.passwordReentryGuidance
        }
    }
}
