import SwiftUI

struct PhysicalTestView: View
{
    @EnvironmentObject var user: User
    @Environment(\.colorStyle) private var colorStyle
    @State private var physicalScore: PhysicalScore? = nil
    @State private var isLoading = false
    @State private var fetchTask: Task<Void, Never>?
    @State private var loadedQueryKey: String?

    @AppStorage(PhysicalTestYear.selectedYearDefaultsKey) private var selectedYear = PhysicalTestYear.recent()[0]
    @State private var pendingYear = ""
    @State private var showPicker = false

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

    private let gymQuery = GymCloudAPI()

    private var currentQueryKey: String
    {
        "\(user.account.school_id)|\(selectedYear)"
    }

    private func normalizedMetricText(_ raw: String, fallbackUnit: String) -> String
    {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "--\(fallbackUnit)" }
        return trimmed
    }

    private func parsedBMI(from score: PhysicalScore) -> String?
    {
        let heightText = score.height.replacingOccurrences(of: "米", with: "")
        let weightText = score.weight.replacingOccurrences(of: "千克", with: "")

        guard let height = Double(heightText), let weight = Double(weightText), height > 0 else
        {
            return nil
        }

        let bmi = weight / (height * height)
        return String(format: "%.1f", bmi)
    }

    var body: some View
    {
        NavigationStack
        {
            ZStack(alignment: .bottom)
            {
                Color(uiColor: .systemGroupedBackground)
                    .ignoresSafeArea()

                VStack(spacing: 0)
                {
                    if let score = physicalScore
                    {
                        ScrollView
                        {
                            VStack(alignment: .leading, spacing: PhysicalTestLayout.sectionSpacing)
                            {
                                NavigationLink(destination: PhysicalTestCalculatorView())
                                {
                                    HStack(spacing: 16)
                                    {
                                        // 左侧计算器图标（带背景圆环）
                                        ZStack
                                        {
                                            Circle()
                                                .fill(colorStyle.resolve(.blue).opacity(0.1))
                                                .frame(width: 48, height: 48)

                                            Image(systemName: "plus.forwardslash.minus")
                                                .font(.system(size: 20, weight: .bold))
                                                .foregroundColor(colorStyle.resolve(.blue))
                                        }

                                        // 中间文字说明
                                        VStack(alignment: .leading, spacing: 4)
                                        {
                                            Text("体测计算器")
                                                .font(.system(size: 18, weight: .bold))
                                                .foregroundColor(.primary)

                                            Text("在体测结果出来之前，先自己预估一下吧！")
                                                .font(.system(size: 12))
                                                .foregroundColor(.secondary.opacity(0.8))
                                        }

                                        Spacer()

                                        // 右侧箭头
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 14, weight: .semibold))
                                            .foregroundColor(.secondary.opacity(0.5))
                                    }
                                    .padding(PhysicalTestLayout.cardInnerPadding)
                                    .background(
                                        RoundedRectangle(cornerRadius: 20)
                                            .fill(Color(uiColor: .secondarySystemGroupedBackground))
                                            .shadow(color: Color.black.opacity(0.05), radius: 10, x: 0, y: 5)
                                    )
                                }
                                .padding(.horizontal, PhysicalTestLayout.cardHorizontalPadding)
                                .padding(.top, 10) // 距离顶部的间距

                                // 顶部总分大圆环
                                HStack(spacing: 30)
                                {
                                    MainScoreRing(score: Double(score.totalScore) ?? 0, totalGrade: score.totalGrade)
                                        .frame(width: 128, height: 128)

                                    VStack(alignment: .leading, spacing: 8)
                                    {
                                        Text("测试年度: \(score.testYear)")
                                            .font(.system(size: 20, weight: .bold))
                                            .foregroundColor(.secondary)

                                        Text("结果更新时间:\n\(score.updateTime)")
                                            .font(.system(size: 16))
                                            .foregroundColor(.secondary.opacity(0.8))

                                        HStack
                                        {
                                            Text(score.gradeLevel)

                                            Text(score.className)
                                        }
                                    }
                                }
                                .padding(PhysicalTestLayout.cardInnerPadding)
                                .frame(maxWidth: .infinity)
                                .background(
                                    RoundedRectangle(cornerRadius: 20)
                                        .fill(Color(uiColor: .secondarySystemGroupedBackground))
                                        .shadow(color: Color.black.opacity(0.05), radius: 10, x: 0, y: 5)
                                )
                                .padding(.horizontal, PhysicalTestLayout.cardHorizontalPadding)

                                VStack(alignment: .leading, spacing: 6)
                                {
                                    Text("本功能仅用于参考，不构成任何医疗或健康建议")
                                        .font(.system(size: 14))
                                    Text("数据来源：\(PhysicalTestLayout.referenceTitle)")
                                        .font(.system(size: 12))
                                        .foregroundColor(.secondary.opacity(0.8))
                                    Text("体测成绩展示及其中涉及的 BMI 相关信息均以该标准为依据。")
                                        .font(.system(size: 12))
                                        .foregroundColor(.secondary.opacity(0.8))
                                    Link("查看官方标准说明", destination: SchoolDirectAPI.physicalTestStandard)
                                        .font(.system(size: 12))
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(PhysicalTestLayout.cardInnerPadding)
                                .frame(maxWidth: .infinity)
                                .background(
                                    RoundedRectangle(cornerRadius: 20)
                                        .fill(Color(uiColor: .secondarySystemGroupedBackground))
                                        .shadow(color: Color.black.opacity(0.05), radius: 10, x: 0, y: 5)
                                )
                                .padding(.horizontal, PhysicalTestLayout.cardHorizontalPadding)

                                // 单项数据网格两列布局
                                VStack(alignment: .leading, spacing: 16)
                                {
                                    let bmiDetail = score.details.first { $0.project.localizedCaseInsensitiveContains("BMI") }
                                    let regularDetails = score.details.filter { !$0.project.localizedCaseInsensitiveContains("BMI") }

                                    HStack(spacing: 12)
                                    {
                                        Text("身高")
                                            .font(.system(size: 16, weight: .semibold))
                                            .foregroundColor(.secondary)

                                        Text(normalizedMetricText(score.height, fallbackUnit: "米"))
                                            .font(.system(size: 20, weight: .bold, design: .rounded))
                                            .foregroundColor(.primary)

                                        Spacer(minLength: 12)

                                        Text("体重")
                                            .font(.system(size: 16, weight: .semibold))
                                            .foregroundColor(.secondary)

                                        Text(normalizedMetricText(score.weight, fallbackUnit: "千克"))
                                            .font(.system(size: 20, weight: .bold, design: .rounded))
                                            .foregroundColor(.primary)
                                    }
                                    .padding(PhysicalTestLayout.cardInnerPadding)
                                    .frame(maxWidth: .infinity)
                                    .background(
                                        RoundedRectangle(cornerRadius: 20)
                                            .fill(Color(uiColor: .secondarySystemGroupedBackground))
                                            .shadow(color: Color.black.opacity(0.05), radius: 10, x: 0, y: 5)
                                    )
                                    .padding(.horizontal, PhysicalTestLayout.cardHorizontalPadding)

                                    Text("单项成绩")
                                        .font(.title2.bold())
                                        .foregroundColor(.primary)
                                        .padding(.horizontal, PhysicalTestLayout.cardHorizontalPadding)

                                    if let bmiDetail
                                    {
                                        BMIDetailRow(detail: bmiDetail)
                                            .padding(.horizontal, PhysicalTestLayout.cardHorizontalPadding)
                                    }

                                    let columns = [
                                        GridItem(.flexible(), spacing: 16),
                                        GridItem(.flexible()),
                                    ]
                                    LazyVGrid(columns: columns, spacing: 16)
                                    {
                                        ForEach(regularDetails, id: \.project)
                                        { detail in
                                            DetailCard(detail: detail)
                                        }
                                    }
                                    .padding(.horizontal, PhysicalTestLayout.cardHorizontalPadding)
                                }
                            }
                            .padding(.bottom, 100)
                        }
                    }
                    else if !isLoading
                    {
                        emptyStateView
                    }
                }

                // 底部悬浮筛选按钮
                PhysicalTestQueryButton(
                    selectedYear: $selectedYear,
                    showPicker: $showPicker,
                    fetchPhysicalData: {
                        fetchPhysicalData()
                    }
                )

                if isLoading
                {
                    loadingOverlay
                }
            }
            .navigationTitle("体测成绩")
            .toolbar(.hidden, for: .tabBar)
            .navigationBarTitleDisplayMode(.automatic)
            .onAppear
            {
                fetchPhysicalDataIfNeeded()
            }
            .onDisappear
            {
                resolveMFACode(nil)
                fetchTask?.cancel()
                fetchTask = nil
                isLoading = false
            }
            .sheet(isPresented: $showPicker)
            {
                termPickerView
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
    }

    private var emptyStateView: some View
    {
        VStack(spacing: 20)
        {
            Spacer()
            Image(systemName: "medal.fill")
                .font(.system(size: 80))
                .foregroundColor(.gray.opacity(0.3))
            Text("未查询到成绩")
                .font(.title3)
                .foregroundColor(.gray)
            Text("请尝试切换学年或重新登录")
                .font(.caption)
                .foregroundColor(.gray.opacity(0.8))
            Spacer()
        }
    }

    private var termPickerView: some View
    {
        VStack
        {
            Text("选择查询学年").font(.headline).padding()
            HStack
            {
                Picker("学年", selection: $pendingYear)
                {
                    ForEach(PhysicalTestYear.recent(including: pendingYear), id: \.self) { Text($0).tag($0) }
                }.pickerStyle(.wheel)
            }
            AcceptButton("确定")
            {
                showPicker = false
                if pendingYear != selectedYear, !pendingYear.isEmpty
                {
                    selectedYear = pendingYear
                }
                fetchPhysicalData()
            }
            .padding()
        }
        .presentationDetents([.height(300)])
        .onAppear { pendingYear = selectedYear }
    }

    private var loadingOverlay: some View
    {
        ZStack
        {
            // 使用材质效果替代纯色背景，这样更有高级感
            Rectangle()
                .fill(.ultraThinMaterial)
                .ignoresSafeArea()

            VStack(spacing: 15)
            {
                ProgressView()
                    .scaleEffect(1.5)
                Text("正在查询健康云...")
                    .font(.headline)
                    .foregroundColor(.secondary) // 👈 使用次级文字色
            }
        }
    }

    /// 只在当前「账号 + 学年」还没有加载过时查询；从计算器返回等 onAppear 不再重复触发。
    private func fetchPhysicalDataIfNeeded()
    {
        guard loadedQueryKey != currentQueryKey else { return }
        fetchPhysicalData()
    }

    private func fetchPhysicalData()
    {
        guard !isLoading else { return }

        let account = user.account.school_id
        let year = selectedYear
        let key = "\(account)|\(year)"

        if key != loadedQueryKey
        {
            // 切换学年/账号后先清掉旧数据，避免「新学年选择器 + 旧学年成绩」同屏。
            physicalScore = nil
        }

        isLoading = true
        errorRetryAction = nil
        fetchTask?.cancel()

        fetchTask = Task
        {
            do
            {
                let cookie = try await gymQuery.loginAndGetRunCookie(
                    username: account,
                    rsaPassword: user.account.encryptedPasswordSchool,
                    mfaCodeProvider: { phone in
                        await requestMFACode(maskedPhone: phone)
                    }
                )
                try Task.checkCancellation()

                let result = try await gymQuery.fetchPhysicalScores(cookie: cookie, semesterKey: "\(year)_1")
                try Task.checkCancellation()

                let cancelled = Task.isCancelled
                await MainActor.run
                {
                    guard !cancelled else { return }
                    guard user.account.school_id == account, selectedYear == year else
                    {
                        self.isLoading = false
                        return
                    }
                    self.physicalScore = result
                    self.loadedQueryKey = key
                    self.isLoading = false
                    if result == nil
                    {
                        self.alertTitle = "提示"
                        self.alertMessage = "该时段暂无体测数据"
                        self.showAlert = true
                        UINotificationFeedbackGenerator().notificationOccurred(.warning)
                    }
                    else
                    {
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                    }
                }
            }
            catch
            {
                let cancelled = Task.isCancelled || error is CancellationError
                await MainActor.run
                {
                    guard !cancelled else { return }
                    self.isLoading = false
                    self.alertTitle = "查询失败"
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
                    self.errorRetryAction = { [self] in fetchPhysicalData() }
                    self.showAlert = true
                    UINotificationFeedbackGenerator().notificationOccurred(.error)
                }
            }
        }
    }

    private func gradeColor(_ grade: String) -> Color
    {
        switch grade
        {
        case "优秀": return .green
        case "良好": return .blue
        case "及格": return .orange
        default: return .red
        }
    }

}

extension PhysicalTestView {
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
