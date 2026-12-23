import SwiftUI

// MARK: - ViewModel

@MainActor
class AIAssistantViewModel: ObservableObject
{
    @Published var gpaResult = ""
    @Published var courseResult = ""
    @Published var isGPALoading = false
    @Published var isCourseLoading = false
    @Published var gpaError: String?
    @Published var courseError: String?

    @Published var chatMessages: [AIChatMessage] = []
    @Published var isChatLoading = false
    @Published var chatError: String?

    @Published private var semesters: [AISemesterGradeData] = []
    var gpaDataCount: Int { semesters.count }
    @Published var courseDataCount = 0

    /// 首次发送数据前展示同意 sheet；用户同意后才真正发起请求。
    @Published var isConsentSheetPresented = false

    enum ConsentAction: Equatable
    {
        case gpa
        case course
        case chat(String)
        case retryChat
    }

    private var pendingConsentAction: ConsentAction?
    private var gpaTask: Task<Void, Never>?
    private var courseTask: Task<Void, Never>?
    private var chatTask: Task<Void, Never>?
    private var gpaRunID = UUID()
    private var courseRunID = UUID()
    private var chatRunID = UUID()

    var hasAPIKey: Bool { AIKeyStore.hasAPIKey }

    func refreshData(grades: [Grade])
    {
        semesters = AIAnalysis.collectGradeData(grades)
        courseDataCount = AIAnalysis.collectCourseData().count
    }

    // MARK: - 数据发送同意

    private func ensureDataConsent(account: String, action: ConsentAction) -> Bool
    {
        guard !AIUsageConsent.hasConsented(account: account) else { return true }
        pendingConsentAction = action
        isConsentSheetPresented = true
        return false
    }

    func agreeToDataSharing(account: String)
    {
        AIUsageConsent.recordConsent(account: account)
        isConsentSheetPresented = false
        guard let action = pendingConsentAction else { return }
        pendingConsentAction = nil
        switch action
        {
        case .gpa: startGPAAnalysis(account: account)
        case .course: startCourseAnalysis(account: account)
        case .chat(let text): Task { await self.sendChat(text, account: account) }
        case .retryChat: Task { await self.performChat(account: account) }
        }
    }

    func declineDataSharing()
    {
        pendingConsentAction = nil
        isConsentSheetPresented = false
    }

    // MARK: - 绩点分析

    func startGPAAnalysis(account: String)
    {
        guard !isGPALoading else { return }
        guard !semesters.isEmpty else
        {
            gpaResult = ""
            return
        }
        guard ensureDataConsent(account: account, action: .gpa) else { return }

        gpaTask?.cancel()
        let runID = UUID()
        gpaRunID = runID
        gpaError = nil
        gpaResult = ""
        isGPALoading = true

        gpaTask = Task { [weak self] in
            await self?.runGPAAnalysis(runID: runID)
        }
    }

    private func runGPAAnalysis(runID: UUID) async
    {
        defer
        {
            if gpaRunID == runID { isGPALoading = false }
        }

        do
        {
            let stream = try await AIAPI.sendMessageWithStatus(
                modelId: AIKeyStore.selectedModelID,
                apiKey: AIKeyStore.apiKey,
                messages: [ChatAPIMessage(role: "user", content: AIAnalysis.buildGPAAnalysisPrompt(semesters: semesters))],
                systemPrompt: "你是一名专业的大学学业规划助手，回答用中文。"
            )

            switch stream
            {
            case .success(let stream):
                for try await chunk in stream
                {
                    guard gpaRunID == runID else { return }
                    gpaResult += chunk
                }
            case .failure(let code, let body):
                guard gpaRunID == runID else { return }
                gpaError = Self.requestFailureMessage(code: code, body: body)
            }
        }
        catch
        {
            guard gpaRunID == runID, !Task.isCancelled else { return }
            gpaError = Self.requestFailureMessage(error: error)
        }
    }

    // MARK: - 课程分析

    func startCourseAnalysis(account: String)
    {
        guard !isCourseLoading else { return }
        let courses = AIAnalysis.collectCourseData()
        courseDataCount = courses.count
        guard !courses.isEmpty || !semesters.isEmpty else
        {
            courseResult = ""
            return
        }
        guard ensureDataConsent(account: account, action: .course) else { return }

        courseTask?.cancel()
        let runID = UUID()
        courseRunID = runID
        courseError = nil
        courseResult = ""
        isCourseLoading = true

        courseTask = Task { [weak self] in
            await self?.runCourseAnalysis(courses: courses, runID: runID)
        }
    }

    private func runCourseAnalysis(courses: [Course], runID: UUID) async
    {
        defer
        {
            if courseRunID == runID { isCourseLoading = false }
        }

        do
        {
            let stream = try await AIAPI.sendMessageWithStatus(
                modelId: AIKeyStore.selectedModelID,
                apiKey: AIKeyStore.apiKey,
                messages: [ChatAPIMessage(role: "user", content: AIAnalysis.buildCourseAnalysisPrompt(courses: courses, semesters: semesters))],
                systemPrompt: "你是一名专业的大学课程学习规划助手，回答用中文。"
            )

            switch stream
            {
            case .success(let stream):
                for try await chunk in stream
                {
                    guard courseRunID == runID else { return }
                    courseResult += chunk
                }
            case .failure(let code, let body):
                guard courseRunID == runID else { return }
                courseError = Self.requestFailureMessage(code: code, body: body)
            }
        }
        catch
        {
            guard courseRunID == runID, !Task.isCancelled else { return }
            courseError = Self.requestFailureMessage(error: error)
        }
    }

    // MARK: - 自由对话

    func sendChat(_ text: String, account: String) async
    {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isChatLoading else { return }
        guard ensureDataConsent(account: account, action: .chat(trimmed)) else { return }

        chatMessages.append(AIChatMessage(role: "user", content: trimmed))
        await performChat(account: account)
    }

    /// 失败后重试最后一条用户消息：不重复追加用户气泡。
    func retryLastChat(account: String)
    {
        guard !isChatLoading, chatError != nil,
              let lastUser = chatMessages.last(where: { $0.role == "user" })
        else
        {
            return
        }
        if chatMessages.last?.role == "agent"
        {
            chatMessages.removeLast()
        }
        guard chatMessages.last?.id == lastUser.id else { return }
        guard ensureDataConsent(account: account, action: .retryChat) else { return }
        Task { await self.performChat(account: account) }
    }

    private func performChat(account: String) async
    {
        guard !isChatLoading else { return }

        chatError = nil
        isChatLoading = true

        let runID = UUID()
        chatRunID = runID

        var history = chatMessages.map {
            ChatAPIMessage(role: $0.role == "agent" ? "assistant" : "user", content: $0.content)
        }
        history = Array(history.suffix(20))
        let systemPrompt = AIAnalysis.buildChatSystemPrompt(semesters: semesters)

        let assistantID = UUID()
        chatTask = Task { [weak self] in
            await self?.consumeChatStream(
                runID: runID,
                assistantID: assistantID,
                history: history,
                systemPrompt: systemPrompt
            )
        }
    }

    private func consumeChatStream(
        runID: UUID,
        assistantID: UUID,
        history: [ChatAPIMessage],
        systemPrompt: String
    ) async
    {
        defer
        {
            if chatRunID == runID { isChatLoading = false }
        }

        do
        {
            let stream = try await AIAPI.sendMessageWithStatus(
                modelId: AIKeyStore.selectedModelID,
                apiKey: AIKeyStore.apiKey,
                messages: history,
                systemPrompt: systemPrompt
            )

            switch stream
            {
            case .success(let stream):
                var buffer = ""
                for try await chunk in stream
                {
                    guard chatRunID == runID else { return }
                    buffer += chunk
                    updateAgentMessage(id: assistantID, content: buffer)
                }
                guard chatRunID == runID else { return }
                if buffer.isEmpty
                {
                    chatError = "AI 未返回内容，请重试。"
                }
            case .failure(let code, let body):
                guard chatRunID == runID else { return }
                chatError = Self.requestFailureMessage(code: code, body: body)
            }
        }
        catch
        {
            guard chatRunID == runID, !Task.isCancelled else { return }
            chatError = Self.requestFailureMessage(error: error)
        }
    }

    /// 流式回答只更新同一条消息（id 在创建时固定），避免每个 chunk 都重建整行视图。
    private func updateAgentMessage(id: UUID, content: String)
    {
        if let index = chatMessages.firstIndex(where: { $0.id == id })
        {
            chatMessages[index].content = content
        }
        else
        {
            chatMessages.append(AIChatMessage(id: id, role: "agent", content: content))
        }
    }

    /// 用户主动停止：立即取消流并丢弃后续 chunk，保留已经生成的部分。
    func cancelChat()
    {
        guard isChatLoading else { return }
        chatRunID = UUID()
        chatTask?.cancel()
        chatTask = nil
        isChatLoading = false
    }

    /// 离开页面时取消所有在途请求，避免回来时串写旧结果。
    func cancelAll()
    {
        gpaRunID = UUID()
        courseRunID = UUID()
        chatRunID = UUID()
        gpaTask?.cancel()
        courseTask?.cancel()
        chatTask?.cancel()
        gpaTask = nil
        courseTask = nil
        chatTask = nil
        isGPALoading = false
        isCourseLoading = false
        isChatLoading = false
    }

    private static func requestFailureMessage(code: Int, body: String) -> String
    {
        "请求失败（HTTP \(code)）：\(String(body.prefix(300)))"
    }

    private static func requestFailureMessage(error: Error) -> String
    {
        error.localizedDescription
    }
}
