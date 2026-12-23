import SwiftUI

// MARK: - ViewModel

@MainActor
class ClubDetailViewModel: ObservableObject
{
    @Published var detail: ClubDetail?
    @Published var isLoading = true
    @Published var errorMessage: String?

    private let fetchOperation: (Int) async throws -> ClubDetail

    init(fetchOperation: @escaping (Int) async throws -> ClubDetail = ClubAPI.fetchDetail)
    {
        self.fetchOperation = fetchOperation
    }

    func fetch(id: Int) async
    {
        errorMessage = nil
        isLoading = true
        defer { isLoading = false }
        do
        {
            detail = try await fetchOperation(id)
        }
        catch
        {
            errorMessage = "加载失败：\(error.localizedDescription)"
        }
    }
}
