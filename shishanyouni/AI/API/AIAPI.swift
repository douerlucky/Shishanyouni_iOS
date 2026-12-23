import Foundation

// MARK: - 服务

enum AIAPI
{
    static let availableModels: [AIModelConfig] = [
        // 保留旧的本地选择 ID；请求统一使用 DeepSeek 现行模型，由 thinking 参数区分模式。
        AIModelConfig(
            id: "deepseek-chat", displayName: "DeepSeek 普通", apiEndpoint: ExternalURLs.deepSeekChat,
            description: "V4.1 Flash · 适合日常问答", requestModelID: "deepseek-flash", thinkingEnabled: false
        ),
        AIModelConfig(
            id: "deepseek-reasoner", displayName: "DeepSeek 深度思考", apiEndpoint: ExternalURLs.deepSeekChat,
            description: "V4.1 Flash · 适合复杂分析", requestModelID: "deepseek-flash", thinkingEnabled: true
        ),
        // 暂停其他厂商；保留配置，待需要时再重新接入。
        // AIModelConfig(id: "qwen-turbo", displayName: "通义千问 Qwen Turbo", apiEndpoint: "https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions", description: "阿里系 · 国内稳定"),
        // AIModelConfig(id: "glm-4-flash", displayName: "智谱 GLM-4-Flash", apiEndpoint: "https://open.bigmodel.cn/api/paas/v4/chat/completions", description: "免费额度 · 性价比高"),
        // AIModelConfig(id: "gpt-4o-mini", displayName: "GPT-4o mini", apiEndpoint: "https://api.openai.com/v1/chat/completions", description: "国际主流 · 轻量"),
        // AIModelConfig(id: "claude-3-5-sonnet-20241022", displayName: "Claude 3.5 Sonnet", apiEndpoint: "https://api.anthropic.com/v1/messages", description: "长上下文优势", isAnthropic: true),
    ]

    static func modelConfig(for id: String) -> AIModelConfig?
    {
        availableModels.first { $0.id == id }
    }

    enum StreamResult
    {
        case success(AsyncThrowingStream<String, Error>)
        case failure(Int, String)
    }

    static func sendMessageWithStatus(
        modelId: String,
        apiKey: String,
        messages: [ChatAPIMessage],
        systemPrompt: String? = nil
    ) async throws -> StreamResult
    {
        guard let config = modelConfig(for: modelId) else
        {
            throw AIError.invalidModel
        }
        guard !apiKey.isEmpty else { throw AIError.noAPIKey }

        var request = URLRequest(url: URL(string: config.apiEndpoint)!)
        request.httpMethod = "POST"
        request.timeoutInterval = 60

        if config.isAnthropic
        {
            let body = buildAnthropicBody(modelId: config.requestModelID, messages: messages, systemPrompt: systemPrompt, stream: true)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
            request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        else
        {
            let body = buildOpenAIBody(config: config, messages: messages, systemPrompt: systemPrompt, stream: true)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }

        let session = URLSession(configuration: .ephemeral)
        let (bytes, response) = try await session.bytes(for: request)
        guard let httpResponse = response as? HTTPURLResponse else
        {
            session.invalidateAndCancel()
            throw AIError.networkError("无效的服务器响应")
        }

        guard httpResponse.statusCode == 200 else
        {
            var detail = ""
            for try await line in bytes.lines.prefix(5) { detail += line }
            session.invalidateAndCancel()
            return .failure(httpResponse.statusCode, detail)
        }

        // 用 AsyncThrowingStream 把网络错误/取消交给调用方，而不是吞掉后正常结束。
        // onTermination 会在消费端 break、Task 取消或 stream 释放时取消内层读取并关掉 session。
        let stream = AsyncThrowingStream<String, Error>
        { continuation in
            let task = Task
            {
                do
                {
                    for try await line in bytes.lines
                    {
                        try Task.checkCancellation()
                        guard line.hasPrefix("data: ") else { continue }
                        let jsonStr = String(line.dropFirst(6))
                        if jsonStr == "[DONE]"
                        {
                            continuation.finish()
                            return
                        }
                        guard let data = jsonStr.data(using: .utf8) else { continue }
                        if config.isAnthropic
                        {
                            if let event = try? JSONDecoder().decode(AnthropicStreamEvent.self, from: data),
                               let text = event.delta?.text
                            {
                                continuation.yield(text)
                            }
                        }
                        else
                        {
                            guard let chunk = try? JSONDecoder().decode(StreamChunk.self, from: data),
                                  let delta = chunk.choices?.first?.delta else { continue }
                            if let reasoning = delta.reasoningContent
                            {
                                continuation.yield("[思考] \(reasoning)")
                            }
                            if let content = delta.content
                            {
                                continuation.yield(content)
                            }
                        }
                    }
                    continuation.finish()
                }
                catch
                {
                    if Task.isCancelled
                    {
                        continuation.finish(throwing: CancellationError())
                    }
                    else
                    {
                        continuation.finish(throwing: error)
                    }
                }
            }
            continuation.onTermination = { @Sendable _ in
                task.cancel()
                session.invalidateAndCancel()
            }
        }
        return .success(stream)
    }

    static func sendMessageSync(
        modelId: String,
        apiKey: String,
        messages: [ChatAPIMessage],
        systemPrompt: String? = nil
    ) async throws -> String
    {
        guard let config = modelConfig(for: modelId) else
        {
            throw AIError.invalidModel
        }
        guard !apiKey.isEmpty else { throw AIError.noAPIKey }

        var request = URLRequest(url: URL(string: config.apiEndpoint)!)
        request.httpMethod = "POST"
        request.timeoutInterval = 60

        if config.isAnthropic
        {
            let body = buildAnthropicBody(modelId: config.requestModelID, messages: messages, systemPrompt: systemPrompt, stream: false)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
            request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        else
        {
            let body = buildOpenAIBody(config: config, messages: messages, systemPrompt: systemPrompt, stream: false)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }

        let session = URLSession(configuration: .ephemeral)
        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else
        {
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            throw AIError.networkError("HTTP \(status)")
        }

        if config.isAnthropic
        {
            let decoded = try JSONDecoder().decode(AnthropicResponse.self, from: data)
            return decoded.content?.compactMap { $0.text }.joined() ?? ""
        }
        else
        {
            let decoded = try JSONDecoder().decode(ChatResponse.self, from: data)
            return decoded.choices?.first?.message?.content ?? ""
        }
    }

    // MARK: - 请求体构建

    static func buildOpenAIBody(config: AIModelConfig, messages: [ChatAPIMessage], systemPrompt: String?, stream: Bool) -> [String: Any]
    {
        var apiMessages: [[String: String]] = []
        if let system = systemPrompt, !system.isEmpty
        {
            apiMessages.append(["role": "system", "content": system])
        }
        for msg in messages
        {
            let role = msg.role == "agent" ? "assistant" : msg.role
            apiMessages.append(["role": role, "content": msg.content])
        }
        if apiMessages.isEmpty
        {
            apiMessages.append(["role": "user", "content": "你好"])
        }
        var body: [String: Any] = [
            "model": config.requestModelID,
            "messages": apiMessages,
            "stream": stream,
            "temperature": 0.7,
            "max_tokens": 4096
        ]
        if let thinkingEnabled = config.thinkingEnabled
        {
            body["thinking"] = ["type": thinkingEnabled ? "enabled" : "disabled"]
        }
        return body
    }

    private static func buildAnthropicBody(modelId: String, messages: [ChatAPIMessage], systemPrompt: String?, stream: Bool) -> [String: Any]
    {
        var apiMessages: [[String: Any]] = []
        for msg in messages
        {
            let role = msg.role == "agent" ? "assistant" : (msg.role == "system" ? "user" : msg.role)
            apiMessages.append(["role": role, "content": msg.content])
        }
        if apiMessages.isEmpty
        {
            apiMessages.append(["role": "user", "content": "你好"])
        }
        var body: [String: Any] = [
            "model": modelId,
            "max_tokens": 4096,
            "messages": apiMessages
        ]
        if let system = systemPrompt, !system.isEmpty
        {
            body["system"] = system
        }
        if stream
        {
            body["stream"] = true
        }
        return body
    }
}
