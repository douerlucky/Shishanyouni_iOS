import SwiftUI

// MARK: - API Key 配置

struct AIAPIKeySheet: View
{
    @Environment(\.dismiss) private var dismiss
    @State private var key = ""
    @State private var selectedModelID = AIKeyStore.selectedModelID
    @State private var testResult: String?
    @State private var isTesting = false
    @State private var saveError: String?

    private var trimmedKey: String
    {
        key.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View
    {
        NavigationStack
        {
            Form
            {
                Section
                {
                    SecureField("API Key", text: $key)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)

                    Picker("模型", selection: $selectedModelID)
                    {
                        ForEach(AIAPI.availableModels, id: \.id)
                        { model in
                            Text(model.displayName).tag(model.id)
                        }
                    }

                    ForEach(AIAPI.availableModels.filter { $0.id == selectedModelID }, id: \.id)
                    { model in
                        Text(model.description)
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    }
                } header:
                {
                    Text("大模型 API")
                } footer:
                {
                    Text("请使用 DeepSeek 开放平台申请的 API Key。Key 只保存在本机钥匙串，调用时发送给 DeepSeek。使用智学助手时，你选择分析的成绩、课表及对话内容也会发送至 DeepSeek（api.deepseek.com）；首次发送前会再次确认，且不会发送学号。")
                }

                if let testResult
                {
                    Section
                    {
                        Text(testResult)
                            .font(.footnote)
                            .foregroundColor(testResult.hasPrefix("连接成功") ? .green : .red)
                    }
                }

                if let saveError
                {
                    Section
                    {
                        Text(saveError)
                            .font(.footnote)
                            .foregroundColor(.red)
                    }
                }

                Section("数据与隐私")
                {
                    Text("首次发送数据前会先展示数据范围并征求同意；可在智学助手右上角的「数据范围与隐私」中查看或撤回同意。")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            }
            .navigationTitle("智学助手设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar
            {
                ToolbarItem(placement: .cancellationAction)
                {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction)
                {
                    Button("保存") { save() }
                }
                ToolbarItem(placement: .bottomBar)
                {
                    Button
                    {
                        testConnection()
                    } label:
                    {
                        if isTesting
                        {
                            HStack(spacing: 6)
                            {
                                ProgressView()
                                Text("测试中...")
                            }
                        }
                        else
                        {
                            Text("测试连接")
                        }
                    }
                    .disabled(isTesting || trimmedKey.isEmpty)
                }
            }
            .onAppear
            {
                key = AIKeyStore.apiKey
            }
        }
    }

    private func save()
    {
        guard !trimmedKey.isEmpty else
        {
            saveError = "请先填写 API Key。"
            return
        }

        let status = AIKeyStore.saveAPIKey(trimmedKey)
        if let message = AIKeyStore.saveFailureMessage(for: status)
        {
            saveError = message
            return
        }
        AIKeyStore.selectedModelID = selectedModelID
        dismiss()
    }

    /// 只测试当前表单里的 key / 模型，不改动已保存的配置；点「保存」才落盘。
    private func testConnection()
    {
        guard !isTesting else { return }
        isTesting = true
        testResult = nil
        saveError = nil
        let keyToTest = trimmedKey
        let modelToTest = selectedModelID
        Task
        {
            let result = await AIKeyStore.testConnection(apiKey: keyToTest, modelId: modelToTest)
            testResult = result
            isTesting = false
        }
    }
}
