import Foundation
import Security
import Testing
@testable import shishanyouni

struct AIAuditFixTests
{
    private func sampleSemesters() throws -> [AISemesterGradeData]
    {
        let json = """
        [{"kcmc":"高等数学","kcxzmc":"必修","xf":"4","cj":"92","jd":"4.2","xnm":"2025","xqm":"1"}]
        """
        let grades = try JSONDecoder().decode([Grade].self, from: Data(json.utf8))
        return [AISemesterGradeData(semesterLabel: "25-26 第一学期", gpa: 3.8, totalCredits: 24, grades: grades)]
    }

    // MARK: - AC-8 数据范围告知与同意

    @Test("AC-8 分析 prompt 不再包含学号，成绩/课表仍作为分析内容")
    func promptsDoNotCarryStudentID() throws
    {
        let semesters = try sampleSemesters()
        let gpaPrompt = AIAnalysis.buildGPAAnalysisPrompt(semesters: semesters)
        #expect(!gpaPrompt.contains("学号"))
        #expect(gpaPrompt.contains("高等数学"))
        #expect(gpaPrompt.contains("92"))

        let courses = [Course.createManualCourse(name: "编译原理", weekday: 1, startPeriod: 1, endPeriod: 2, weeks: [1, 2])]
        let coursePrompt = AIAnalysis.buildCourseAnalysisPrompt(courses: courses, semesters: semesters)
        #expect(!coursePrompt.contains("学号"))
        #expect(coursePrompt.contains("编译原理"))

        let chatPrompt = AIAnalysis.buildChatSystemPrompt(semesters: semesters)
        #expect(!chatPrompt.contains("学号"))
    }

    @Test("AC-8 数据范围文案列出 DeepSeek / 成绩 / 课表，并声明不发送学号")
    func consentTextCoversDataScope()
    {
        #expect(AIDataConsentText.recipient.contains("DeepSeek"))
        let joined = AIDataConsentText.items.map { $0.id + $0.detail }.joined()
        #expect(joined.contains("成绩"))
        #expect(joined.contains("课表"))
        #expect(AIDataConsentText.notSent.contains("学号"))
        #expect(AIDataConsentText.notSent.contains("钥匙串"))
    }

    @Test("AC-8 首次发送前必须同意：未同意时 sendChat 不产生消息、不发起请求")
    @MainActor
    func firstSendRequiresConsent() async
    {
        let account = "ai-audit-consent-\(UUID().uuidString)"
        defer { AIUsageConsent.revoke(account: account) }
        #expect(!AIUsageConsent.hasConsented(account: account))

        let vm = AIAssistantViewModel()
        await vm.sendChat("你好", account: account)

        #expect(vm.isConsentSheetPresented)
        #expect(vm.chatMessages.isEmpty)
        #expect(!vm.isChatLoading)

        vm.declineDataSharing()
        #expect(!vm.isConsentSheetPresented)
        #expect(vm.chatMessages.isEmpty)
    }

    @Test("AC-8 数据发送同意按账号隔离、可撤回，key 带版本号")
    func consentStoreIsPerAccountAndRevocable() throws
    {
        let suite = "AIAuditFixTests.consent.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        #expect(!AIUsageConsent.hasConsented(account: "20230001", defaults: defaults))
        AIUsageConsent.recordConsent(account: "20230001", defaults: defaults)
        #expect(AIUsageConsent.hasConsented(account: "20230001", defaults: defaults))
        #expect(!AIUsageConsent.hasConsented(account: "20230002", defaults: defaults))
        #expect(AIUsageConsent.key(account: "20230001").hasPrefix("ai_usage_consent.v\(AIUsageConsent.version)."))
        #expect(AIUsageConsent.key(account: "").hasSuffix("anonymous"))

        AIUsageConsent.revoke(account: "20230001", defaults: defaults)
        #expect(!AIUsageConsent.hasConsented(account: "20230001", defaults: defaults))

        AIUsageConsent.recordConsent(account: "20230001", defaults: defaults)
        AIUsageConsent.recordConsent(account: "20230002", defaults: defaults)
        AIUsageConsent.revokeAll(defaults: defaults)
        #expect(!AIUsageConsent.hasConsented(account: "20230001", defaults: defaults))
        #expect(!AIUsageConsent.hasConsented(account: "20230002", defaults: defaults))
    }

    // MARK: - AC-9 / AC-10 流式状态与消息身份

    @Test("AC-9 cancelChat / cancelAll 立即结束 loading 态")
    @MainActor
    func cancelResetsLoadingState()
    {
        let vm = AIAssistantViewModel()
        #expect(!vm.isChatLoading)
        vm.cancelChat()
        #expect(!vm.isChatLoading)
        vm.cancelAll()
        #expect(!vm.isGPALoading)
        #expect(!vm.isCourseLoading)
        #expect(!vm.isChatLoading)
    }

    @Test("AC-10 流式更新只改 content，消息 id 创建后保持不变")
    func chatMessageIdentityIsStable()
    {
        var message = AIChatMessage(role: "agent", content: "")
        let id = message.id
        message.content = "第一段"
        message.content += "第二段"
        #expect(message.id == id)
        #expect(message.content == "第一段第二段")
        #expect(AIChatMessage(role: "user", content: "你好").id != id)
    }

    // MARK: - AC-11 测试连接不落盘 + Keychain 失败提示

    @Test("AC-11 测试连接使用传入 key/模型，不修改已保存的模型选择")
    @MainActor
    func testConnectionDoesNotPersistSelection() async
    {
        let originalModel = AIKeyStore.selectedModelID
        defer { AIKeyStore.selectedModelID = originalModel }

        AIKeyStore.selectedModelID = "deepseek-reasoner"

        let emptyKey = await AIKeyStore.testConnection(apiKey: "  ", modelId: "deepseek-chat")
        #expect(emptyKey == "请先填写 API Key")
        #expect(AIKeyStore.selectedModelID == "deepseek-reasoner")

        let invalidModel = await AIKeyStore.testConnection(apiKey: "sk-test", modelId: "not-a-model")
        #expect(invalidModel == "无效的模型配置")
        #expect(AIKeyStore.selectedModelID == "deepseek-reasoner")
    }

    @Test("AC-11 Keychain 保存返回 OSStatus：失败有可读提示，成功无提示")
    func keychainSaveFailureMessage()
    {
        #expect(AIKeyStore.saveFailureMessage(for: errSecSuccess) == nil)
        let message = AIKeyStore.saveFailureMessage(for: errSecAuthFailed)
        #expect(message != nil)
        #expect(message?.contains("保存失败") == true)
        #expect(message?.contains("钥匙串") == true)
    }
}
