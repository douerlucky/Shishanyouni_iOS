import SwiftUI

struct AssignmentsView: View
{
    let courseID: String
    let courseName: String

    @EnvironmentObject private var user: User
    @Environment(\.dismiss) private var dismiss

    @State private var currentAssignments: [ITC_Assignment] = []
    @State private var historyAssignments: [ITC_Assignment] = []
    @State private var isLoading = true
    @State private var isRefreshing = false
    @State private var isLoadingDetails = false
    @State private var errorMessage: String?
    @State private var detailErrors: [String: String] = [:]
    @State private var detailCache: [String: ITC_Assignment] = [:]
    /// 同一时刻只允许一轮列表刷新（包括详情加载）在跑。
    @State private var activeLoadID: UUID?

    var body: some View
    {
        Group
        {
            if isLoading && currentAssignments.isEmpty && historyAssignments.isEmpty
            {
                ProgressView("正在加载作业列表...")
                    .padding()
            }
            else if let error = errorMessage, currentAssignments.isEmpty && historyAssignments.isEmpty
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
                    Button("重试") { Task { await load() } }
                        .nativeGlassButtonStyle(prominent: true)
                }
            }
            else if currentAssignments.isEmpty && historyAssignments.isEmpty
            {
                VStack(spacing: 16)
                {
                    Image(systemName: "tray.fill")
                        .font(.system(size: 50))
                        .foregroundColor(.gray)
                    Text("暂无作业")
                        .font(.title3)
                        .foregroundColor(.secondary)
                }
            }
            else
            {
                ScrollView
                {
                    LazyVStack(spacing: 0)
                    {
                        if let error = errorMessage
                        {
                            refreshErrorBanner(error)
                        }

                        if !currentAssignments.isEmpty
                        {
                            sectionHeader("当前作业", systemImage: "clock.fill", color: .blue)
                            ForEach(currentAssignments)
                            { assignment in
                                assignmentRow(assignment)
                            }
                        }

                        if !historyAssignments.isEmpty
                        {
                            sectionHeader("历史作业", systemImage: "clock.arrow.circlepath", color: .secondary)
                            ForEach(historyAssignments)
                            { assignment in
                                assignmentRow(assignment)
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                }
                .refreshable { await load() }
                .overlay
                {
                    if isLoadingDetails
                    {
                        VStack
                        {
                            Spacer()
                            HStack(spacing: 8)
                            {
                                ProgressView()
                                Text("正在加载详情...")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .background(.ultraThinMaterial)
                            .cornerRadius(20)
                            .padding(.bottom, 24)
                        }
                    }
                }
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
        .navigationTitle(courseName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar
        {
            ToolbarItem(placement: .primaryAction)
            {
                Button(action: { Task { await load() } })
                {
                    Image(systemName: "arrow.clockwise")
                }
                .accessibilityLabel("刷新作业列表")
            }
        }
        .task { await load() }
        .onChange(of: user.account.school_id)
        { _, _ in
            // 账号已切换：旧账号课程的作业不再展示，返回课程列表会按新账号重载。
            dismiss()
        }
    }

    @ViewBuilder
    private func assignmentRow(_ assignment: ITC_Assignment) -> some View
    {
        VStack(alignment: .leading, spacing: 4)
        {
            NavigationLink(destination: AssignmentDetailView(assignment: assignment))
            {
                AssignmentCard(assignment: assignment)
            }
            .buttonStyle(.plain)

            if detailErrors[assignment.assignID] != nil
            {
                HStack(spacing: 6)
                {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundColor(.orange)
                    Text("详情加载失败")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Spacer()
                    Button("重试")
                    {
                        Task { await retryDetail(assignment) }
                    }
                    .font(.caption.weight(.semibold))
                    .accessibilityLabel("重新加载\(assignment.assignName)的详情")
                }
                .padding(.horizontal, 4)
                .padding(.bottom, 8)
            }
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
                Text("刷新失败，显示的是上次加载的作业。")
                    .font(.footnote.weight(.medium))
                Text(message)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(3)
            }
            Spacer()
            Button("重试") { Task { await load() } }
                .font(.footnote.weight(.semibold))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
        .padding(.bottom, 8)
    }

    @ViewBuilder
    private func sectionHeader(_ title: String, systemImage: String, color: Color) -> some View
    {
        HStack(spacing: 6)
        {
            Image(systemName: systemImage)
                .font(.title2)
                .foregroundColor(color)
            Text(title)
                .font(.title2)
                .fontWeight(.semibold)
                .foregroundColor(color)
            Spacer()
        }
        .padding(.horizontal, 4)
        .padding(.top, 16)
        .padding(.bottom, 6)
    }

    // MARK: - Data loading

    @MainActor
    private func load() async
    {
        guard activeLoadID == nil, !isLoadingDetails else { return }
        let requestID = UUID()
        activeLoadID = requestID
        defer { if activeLoadID == requestID { activeLoadID = nil } }

        let hasContent = !currentAssignments.isEmpty || !historyAssignments.isEmpty
        if hasContent { isRefreshing = true } else { isLoading = true }
        errorMessage = nil

        do
        {
            let result = try await ITCAPI.shared.fetchAssignments(courseID: courseID)
            guard activeLoadID == requestID, !Task.isCancelled else { return }
            currentAssignments = result.current
            historyAssignments = result.history
            detailErrors = [:]
            applyCachedDetails()
            isLoading = false
            isRefreshing = false
            await loadDetailsIfNeeded()
        }
        catch
        {
            guard activeLoadID == requestID, !Task.isCancelled else { return }
            errorMessage = error.localizedDescription
            isLoading = false
            isRefreshing = false
        }
    }

    /// 只补没有缓存、也没有失败记录的详情；成功过的详情在刷新列表后不再重复请求。
    @MainActor
    private func loadDetailsIfNeeded() async
    {
        let all = currentAssignments + historyAssignments
        let missing = all.filter { detailCache[$0.assignID] == nil && detailErrors[$0.assignID] == nil }
        await fetchDetails(missing)
    }

    @MainActor
    private func retryDetail(_ assignment: ITC_Assignment) async
    {
        guard !isLoadingDetails else { return }
        detailErrors.removeValue(forKey: assignment.assignID)
        await fetchDetails([assignment])
    }

    @MainActor
    private func fetchDetails(_ targets: [ITC_Assignment]) async
    {
        guard !targets.isEmpty, !isLoadingDetails else { return }
        isLoadingDetails = true
        let outcome = await AssignmentDetailLoader.load(assignments: targets)
        { assignment in
            try await ITCAPI.shared.fetchAssignmentDetailForList(
                courseID: assignment.courseID,
                assignID: assignment.assignID
            )
        }
        isLoadingDetails = false
        guard !Task.isCancelled else { return }

        for (id, detail) in outcome.details { detailCache[id] = detail }
        for (id, message) in outcome.errors where !message.isEmpty { detailErrors[id] = message }
        applyCachedDetails()
    }

    @MainActor
    private func applyCachedDetails()
    {
        currentAssignments = currentAssignments.map
        { assignment in
            guard let detail = detailCache[assignment.assignID] else { return assignment }
            return merge(assignment, with: detail)
        }
        historyAssignments = historyAssignments.map
        { assignment in
            guard let detail = detailCache[assignment.assignID] else { return assignment }
            return merge(assignment, with: detail)
        }
    }

    private func merge(_ base: ITC_Assignment, with detail: ITC_Assignment) -> ITC_Assignment
    {
        var result = base
        result.ddlTime = detail.ddlTime
        result.fullGrade = detail.fullGrade
        result.allQuestionsCount = detail.allQuestionsCount
        result.questionList = detail.questionList
        return result
    }
}
