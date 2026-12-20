import SwiftUI

struct LeaveRecordsView: View
{
    let api: LeaveAPI
    let account: String
    let onSessionExpired: () -> Void

    @EnvironmentObject private var user: User
    @State private var records: [LeaveRecord] = []
    @State private var errorMessage: String?
    @State private var isLoading = false
    @State private var requestID = UUID()

    var body: some View
    {
        Group
        {
            if user.account.school_id != account
            {
                ContentUnavailableView("账号已切换", systemImage: "person.crop.circle.badge.exclamationmark")
            }
            else if isLoading && records.isEmpty
            {
                ProgressView("正在加载请假记录…")
            }
            else if let errorMessage, records.isEmpty
            {
                ContentUnavailableView
                {
                    Label("无法加载请假记录", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(errorMessage)
                } actions: {
                    Button("重试") { Task { await load() } }
                }
            }
            else
            {
                List
                {
                    if let errorMessage
                    {
                        Text(errorMessage).font(.footnote).foregroundStyle(.orange)
                    }
                    if records.isEmpty
                    {
                        Text("暂无请假记录").foregroundStyle(.secondary)
                    }
                    ForEach(records)
                    { record in
                        VStack(alignment: .leading, spacing: 6)
                        {
                            HStack
                            {
                                Text(record.name).font(.headline)
                                Spacer()
                                Text(record.statusText.isEmpty ? "状态待确认" : record.statusText)
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(statusColor(record.statusText))
                            }
                            if !record.createdAt.isEmpty
                            {
                                Text("申请时间  \(record.createdAt)").font(.subheadline).foregroundStyle(.secondary)
                            }
                            if !record.endedAt.isEmpty
                            {
                                Text("流程结束  \(record.endedAt)").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
                .refreshable { await load() }
            }
        }
        .navigationTitle("我的请假")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .task(id: user.account.school_id)
        {
            guard user.account.school_id == account else
            {
                records = []
                return
            }
            await load()
        }
        .onDisappear { requestID = UUID(); isLoading = false }
    }

    private func statusColor(_ status: String) -> Color
    {
        if status.contains("不通过") || status.contains("驳回") || status.contains("拒绝") { return .red }
        if status.contains("通过") { return .green }
        if status.contains("撤回") || status.contains("终止") { return .secondary }
        return .blue
    }

    @MainActor
    private func load() async
    {
        guard !isLoading, user.account.school_id == account else { return }
        let request = UUID()
        requestID = request
        isLoading = true
        errorMessage = nil
        defer { if requestID == request { isLoading = false } }
        do
        {
            let result = try await api.fetchRecords()
            guard requestID == request, user.account.school_id == account, !Task.isCancelled else { return }
            records = result
        }
        catch
        {
            guard requestID == request, user.account.school_id == account, !Task.isCancelled else { return }
            if case LeaveAPIError.sessionUnavailable = error { onSessionExpired() }
            errorMessage = error.localizedDescription
        }
    }
}
