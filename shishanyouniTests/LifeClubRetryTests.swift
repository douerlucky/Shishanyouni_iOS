import Foundation
import Testing
@testable import shishanyouni

@MainActor
@Suite("Life · 社团重试状态（LF-10）")
struct LifeClubRetryTests
{
    @Test("AllClubViewModel 失败 → 重试成功：errorMessage 清空，isLoading 复位")
    func allClubRetrySuccessClearsError() async
    {
        var attempts = 0
        let viewModel = AllClubViewModel
        {
            attempts += 1
            if attempts == 1 { throw URLError(.timedOut) }
            return [[Club(id: 1, name: "墨辰文学社", avatar: "", introduction: nil, contact: nil, nameIndex: "M")]]
        }

        await viewModel.fetchClubs()
        #expect(viewModel.errorMessage != nil)
        #expect(!viewModel.isLoading)
        #expect(viewModel.groupedClubs.isEmpty)

        await viewModel.fetchClubs()
        #expect(viewModel.errorMessage == nil)
        #expect(!viewModel.isLoading)
        #expect(viewModel.groupedClubs.count == 1)
        #expect(viewModel.groupedClubs.first?.letter == "A")
        #expect(viewModel.groupedClubs.first?.clubs.first?.name == "墨辰文学社")
    }

    @Test("ClubDetailViewModel 失败 → 重试成功会清空错误并显示详情")
    func clubDetailRetrySuccessClearsError() async
    {
        var attempts = 0
        let detail = ClubDetail(id: 7, name: "轮滑社", avatar: "", introduction: nil, contact: nil, nameIndex: "L")
        let viewModel = ClubDetailViewModel { _ in
            attempts += 1
            if attempts == 1 { throw URLError(.timedOut) }
            return detail
        }

        await viewModel.fetch(id: 7)
        #expect(viewModel.errorMessage != nil)
        #expect(viewModel.detail == nil)
        #expect(!viewModel.isLoading)

        await viewModel.fetch(id: 7)
        #expect(viewModel.errorMessage == nil)
        #expect(viewModel.detail?.name == "轮滑社")
        #expect(!viewModel.isLoading)
    }

    @Test("重试期间 isLoading 为 true，完成后复位")
    func retryShowsLoading() async
    {
        var continuation: CheckedContinuation<[[Club]], Error>?
        let viewModel = AllClubViewModel
        {
            try await withCheckedThrowingContinuation { continuation = $0 }
        }

        let task = Task { await viewModel.fetchClubs() }
        await waitUntil { continuation != nil }
        #expect(viewModel.isLoading)
        continuation?.resume(returning: [])
        await task.value
        #expect(!viewModel.isLoading)
        #expect(viewModel.errorMessage == nil)
    }

    private func waitUntil(_ condition: @MainActor () -> Bool) async
    {
        for _ in 0 ..< 400
        {
            if condition() { return }
            try? await Task.sleep(nanoseconds: 1_000_000)
        }
    }
}
