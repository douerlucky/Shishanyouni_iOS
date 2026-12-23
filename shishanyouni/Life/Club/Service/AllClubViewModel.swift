import SwiftUI

// MARK: - ViewModel

@MainActor
class AllClubViewModel: ObservableObject
{
    @Published var groupedClubs: [(letter: String, clubs: [Club])] = []
    @Published var isLoading = true
    @Published var errorMessage: String?

    private let letters: [String] = (65 ... 90).map { String(UnicodeScalar($0)!) }
    private let fetchOperation: () async throws -> [[Club]]

    init(fetchOperation: @escaping () async throws -> [[Club]] = ClubAPI.fetchClubs)
    {
        self.fetchOperation = fetchOperation
    }

    func fetchClubs() async
    {
        // 重试前清掉旧错误并把 loading 置回 true；否则重试成功后仍会停在错误分支（LF-10）。
        errorMessage = nil
        isLoading = true
        defer { isLoading = false }
        do
        {
            let clubs = try await fetchOperation()
            groupedClubs = zip(letters, clubs).compactMap
            { letter, clubs in
                clubs.isEmpty ? nil : (letter: letter, clubs: clubs)
            }
        }
        catch
        {
            errorMessage = "加载失败：\(error.localizedDescription)"
        }
    }

    func filtered(by query: String) -> [(letter: String, clubs: [Club])]
    {
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty else { return groupedClubs }
        return groupedClubs.compactMap
        { item in
            let matched = item.clubs.filter { $0.name.localizedCaseInsensitiveContains(query) }
            return matched.isEmpty ? nil : (letter: item.letter, clubs: matched)
        }
    }
}
