import SwiftUI

struct NanhuRunView: View
{
    @EnvironmentObject var user: User
    @State private var runScores: [RunScore] = []
    @State private var isLoading = false
    @State private var querySource: NanhuRunQuerySource = .cas
    @State private var hasLoadedScores = false
    @State private var fetchTask: Task<Void, Never>?
    @State private var loadedQueryKey: String?

    // 弹窗状态
    @State private var showAlert = false
    @State private var alertMessage = ""
    @State private var alertTitle = ""
    @State private var showMFASheet = false
    @State private var mfaMaskedPhone = ""
    @State private var mfaCode = ""
    @State private var mfaContinuation: CheckedContinuation<String?, Never>?
    @State private var mfaSendCodeAction: (() async -> String?)?
    @State private var errorRetryAction: (() -> Void)?

    @StateObject private var backendMFA = ShishanyouniMFAPresenter()
    private let runQuery = GymCloudAPI()

    private var currentQueryKey: String
    {
        "\(user.account.school_id)|\(querySource.rawValue)"
    }

    var body: some View
    {
        ZStack()
        {
            // 背景颜色
            Color(uiColor: .systemGroupedBackground)
                .ignoresSafeArea()

            if runScores.isEmpty && !isLoading
            {
                VStack(spacing: 12)
                {
                    Image(systemName: hasLoadedScores ? "figure.run.circle" : "arrow.clockwise.circle")
                        .font(.system(size: 60))
                        .foregroundColor(.secondary.opacity(0.6))
                    Text(hasLoadedScores ? "暂无环湖跑数据" : "点击下方按钮同步数据")
                        .font(.headline)
                        .foregroundColor(.secondary)
                }
            }
            else
            {
                ScrollView
                {
                    LazyVStack(spacing: 16)
                    {
                        ForEach(runScores)
                        { score in
                            RunScoreCard(score: score)
                        }
                    }
                    .padding(.bottom,120)
                }
            }

            // 加载指示器
            if isLoading
            {
                ZStack
                {
                    Color.black.opacity(0.2)
                        .ignoresSafeArea()

                    VStack(spacing: 15)
                    {
                        ProgressView()
                            .scaleEffect(1.5)
                            .tint(.white)
                        Text("正在通过\(querySource.title)同步南湖跑成绩...")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(.white)
                    }
                    .padding(25)
                    .background(
                        BlurView(style: .systemUltraThinMaterialDark)
                            .cornerRadius(20)
                    )
                }
            }

            VStack
            {
                Spacer()
                NanhuRunQueryButton(
                    querySource: $querySource,
                    fetchNanhuRunData: { fetchData() }
                )
                .disabled(isLoading)
            }
        }
        .navigationTitle("环湖跑成绩")
        .toolbar(.hidden, for: .tabBar)
        .navigationBarTitleDisplayMode(.automatic)
        .onAppear
        {
            fetchDataIfNeeded()
        }
        .alert(isPresented: $showAlert)
        {
            Alert(
                title: Text(alertTitle),
                message: Text(alertMessage),
                primaryButton: .default(Text("重试"), action: { errorRetryAction?() }),
                secondaryButton: .cancel(Text("确定"))
            )
        }
        .shishanyouniMFA(backendMFA)
        .onDisappear
        {
            resolveMFACode(nil)
            fetchTask?.cancel()
            fetchTask = nil
            isLoading = false
        }
        .sheet(isPresented: $showMFASheet) {
            MFACodeInputSheet(
                maskedPhone: mfaMaskedPhone,
                code: $mfaCode,
                onSendCode: $mfaSendCodeAction,
                onCancel: { resolveMFACode(nil) },
                onConfirm: { resolveMFACode(mfaCode.trimmingCharacters(in: .whitespacesAndNewlines)) }
            )
        }
    }

    /// 同一「账号 + 数据源」已加载过就不再因 onAppear 重复查询。
    private func fetchDataIfNeeded()
    {
        guard loadedQueryKey != currentQueryKey else { return }
        fetchData()
    }

    private func fetchData()
    {
        guard !isLoading else { return }
        guard !user.account.school_id.isEmpty else
        {
            alertTitle = "获取失败"
            alertMessage = "好像忘记了登录，请先去登录吧！"
            errorRetryAction = { self.fetchData() }
            showAlert = true
            return
        }

        let account = user.account.school_id
        let source = querySource
        let key = "\(account)|\(source.rawValue)"
        isLoading = true
        errorRetryAction = nil
        fetchTask?.cancel()
        fetchTask = Task
        {
            do
            {
                let scores: [RunScore]
                switch source
                {
                case .cas:
                    let cookie = try await runQuery.loginAndGetRunCookie(
                        username: account,
                        rsaPassword: user.account.encryptedPasswordSchool,
                        mfaCodeProvider: { phone in
                            await requestMFACode(maskedPhone: phone)
                        }
                    )

                    scores = try await runQuery.fetchRunScores(cookie: cookie)
                case .shishanyouni:
                    scores = try await runQuery.fetchRunScoresFromShishanyouni(
                        username: account, encryptedPassword: user.account.encryptedPasswordShishanyouni,
                        mfa: backendMFA.provider
                    )
                }

                try Task.checkCancellation()
                let cancelled = Task.isCancelled
                await MainActor.run
                {
                    guard !cancelled else { self.isLoading = false; return }
                    guard user.account.school_id == account, querySource == source else { self.isLoading = false; return }
                    self.runScores = scores
                    self.hasLoadedScores = true
                    self.loadedQueryKey = key
                    self.isLoading = false
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                }
            }
            catch
            {
                let cancelled = Task.isCancelled || error is CancellationError
                await MainActor.run
                {
                    self.isLoading = false
                    guard !cancelled, user.account.school_id == account, querySource == source else { return }
                    self.alertTitle = "获取失败"
                    if user.account.requiresPasswordReentry
                    {
                        self.alertMessage = Account.passwordReentryGuidance
                    }
                    else if user.account.school_id.isEmpty
                    {
                        self.alertMessage = "好像忘记了登录，请先去登录吧！"
                    }
                    else
                    {
                        self.alertMessage = error.localizedDescription
                    }
                    self.errorRetryAction = { [self] in fetchData() }
                    self.showAlert = true
                    UINotificationFeedbackGenerator().notificationOccurred(.error)
                }
            }
        }
    }
}

extension NanhuRunView {
    @MainActor
    private func requestMFACode(maskedPhone: String?) async -> String? {
        mfaMaskedPhone = maskedPhone ?? ""
        mfaCode = ""
        mfaSendCodeAction = MFACodeContext.activeSendCodeAction
        await Task.yield()
        showMFASheet = true
        return await withCheckedContinuation { continuation in
            mfaContinuation = continuation
        }
    }

    @MainActor
    private func resolveMFACode(_ code: String?) {
        showMFASheet = false
        mfaContinuation?.resume(returning: code)
        mfaContinuation = nil
        mfaSendCodeAction = nil
    }
}
