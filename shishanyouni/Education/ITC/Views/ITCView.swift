import SwiftUI

struct ITCView: View
{
    @EnvironmentObject var user: User
    @Environment(\.colorStyle) private var colorStyle
    @State private var courses: [ITC_Course] = []
    @State private var isLoading = false
    @State private var isRefreshing = false
    @State private var errorMessage: String?
    @State private var searchText = ""
    /// 当前课程列表属于哪个账号；账号切换时用来丢弃旧账号的列表与 Cookie。
    @State private var account = ""
    @State private var loadRequestID = UUID()

    @State private var showMFASheet = false
    @State private var mfaMaskedPhone = ""
    @State private var mfaCode = ""
    @State private var mfaContinuation: CheckedContinuation<String?, Never>?
    @State private var mfaSendCodeAction: (() async -> String?)?

    private var filteredCourses: [ITC_Course]
    {
        if searchText.trimmingCharacters(in: .whitespaces).isEmpty { return courses }
        return courses.filter { $0.name.localizedCaseInsensitiveContains(searchText) }
    }

    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    var body: some View
    {
        NavigationStack
        {
            Group
            {
                if account != user.account.school_id
                {
                    ProgressView("正在切换账号…")
                        .padding()
                }
                else if isLoading && courses.isEmpty
                {
                    ProgressView("正在登录并获取课程列表...")
                        .padding()
                }
                else if let error = errorMessage, courses.isEmpty
                {
                    VStack(spacing: 16)
                    {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 50))
                            .foregroundColor(.orange)
                        Text(error)
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal)
                        Button("重试")
                        {
                            Task { await loadCourses() }
                        }
                        .nativeGlassButtonStyle(prominent: true)
                    }
                }
                else if courses.isEmpty
                {
                    VStack(spacing: 16)
                    {
                        Image(systemName: "book.closed.fill")
                            .font(.system(size: 50))
                            .foregroundColor(colorStyle.resolve(.blue))
                        Text("ITC 课程列表")
                            .font(.title3)
                            .fontWeight(.bold)
                        Button("获取课程列表")
                        {
                            Task { await loadCourses() }
                        }
                        .nativeGlassButtonStyle(prominent: true)
                    }
                }
                else
                {
                    ScrollView
                    {
                        if let error = errorMessage
                        {
                            refreshErrorBanner(error)
                        }
                        LazyVGrid(columns: columns, spacing: 12)
                        {
                            ForEach(filteredCourses)
                            { course in
                                NavigationLink(destination: AssignmentsView(courseID: course.courseID, courseName: course.name))
                                {
                                    CourseCard(course: course)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                    }
                    .refreshable { await loadCourses() }
                    .overlay(alignment: .top)
                    {
                        if isRefreshing
                        {
                            ProgressView()
                                .padding(8)
                                .background(.regularMaterial, in: Capsule())
                                .padding(.top, 4)
                        }
                    }
                }
            }
            .navigationTitle("ITC 课程")
            .searchable(
                text: $searchText,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: "搜索课程"
            )
            .toolbar
            {
                if !courses.isEmpty
                {
                    ToolbarItem(placement: .primaryAction)
                    {
                        Button(action: { Task { await loadCourses() } })
                        {
                            Image(systemName: "arrow.clockwise")
                        }
                        .disabled(isLoading || isRefreshing)
                        .accessibilityLabel("刷新 ITC 课程")
                    }
                }
            }
            .toolbar(.hidden, for: .tabBar)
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
        }
        .task(id: user.account.school_id)
        {
            if account != user.account.school_id
            {
                reset(for: user.account.school_id)
            }
            if courses.isEmpty && !isLoading { await loadCourses() }
        }
        .onChange(of: user.account.encryptedPasswordSchool)
        {
            // 账号切换本身由上面的 task(id:) 处理，避免同一轮切换重复 reset + 登录。
            guard account == user.account.school_id else { return }
            reset(for: user.account.school_id)
            Task { await loadCourses() }
        }
    }

    @ViewBuilder
    private func refreshErrorBanner(_ message: String) -> some View
    {
        HStack(alignment: .top, spacing: 8)
        {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundColor(.orange)
            VStack(alignment: .leading, spacing: 2)
            {
                Text("刷新失败，显示的是上次加载的课程。")
                    .font(.footnote.weight(.medium))
                Text(message)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(3)
            }
            Spacer()
            Button("重试") { Task { await loadCourses() } }
                .font(.footnote.weight(.semibold))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    @MainActor
    private func reset(for newAccount: String)
    {
        loadRequestID = UUID()
        resolveMFACode(nil)
        ITCAPI.shared.resetSession()
        account = newAccount
        courses = []
        errorMessage = nil
        isLoading = false
        isRefreshing = false
        searchText = ""
    }

    @MainActor
    private func loadCourses() async
    {
        guard !isLoading, !isRefreshing else { return }
        let currentAccount = user.account.school_id
        let password = user.account.encryptedPasswordSchool
        let requestID = UUID()
        loadRequestID = requestID
        let hasContent = !courses.isEmpty
        if hasContent { isRefreshing = true } else { isLoading = true }
        errorMessage = nil

        guard !currentAccount.isEmpty else
        {
            errorMessage = "请先在账号页面绑定\(SchoolServiceName.unifiedIdentity)账号。"
            isLoading = false
            isRefreshing = false
            return
        }
        if user.account.requiresPasswordReentry
        {
            errorMessage = Account.passwordReentryGuidance
            isLoading = false
            isRefreshing = false
            return
        }

        do
        {
            let result = try await ITCAPI.shared.loginAndFetchCourses(
                username: currentAccount,
                rsaPassword: password,
                mfaCodeProvider: { phone in
                    await requestMFACode(maskedPhone: phone, request: requestID)
                }
            )
            guard loadRequestID == requestID, account == currentAccount,
                  user.account.school_id == currentAccount
            else { return }
            courses = result
            isLoading = false
            isRefreshing = false
        }
        catch
        {
            guard loadRequestID == requestID, account == currentAccount,
                  user.account.school_id == currentAccount
            else { return }
            errorMessage = error.localizedDescription
            isLoading = false
            isRefreshing = false
        }
    }

    @MainActor
    private func requestMFACode(maskedPhone: String?, request: UUID) async -> String?
    {
        guard loadRequestID == request, account == user.account.school_id else { return nil }
        mfaMaskedPhone = maskedPhone ?? ""
        mfaCode = ""
        mfaSendCodeAction = MFACodeContext.activeSendCodeAction
        await Task.yield()
        showMFASheet = true
        return await withCheckedContinuation
        { continuation in
            mfaContinuation = continuation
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
