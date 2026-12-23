import Foundation
import SwiftUI

/// 馆藏检索的状态机（LF-9）：搜索与翻页各有 generation，旧响应返回时直接丢弃；
/// 新搜索会 cancel 旧 Task，`isLoading` / `isLoadingNextPage` 只在当前 generation 才被复位。
@MainActor
final class LibraryCatalogSearchModel: ObservableObject
{
    typealias SearchOperation = @MainActor (_ keyword: String, _ searchType: SearchType, _ page: Int) async throws -> BookListResult

    @Published var keyword = ""
    @Published var searchType: SearchType = .anyWord
    @Published private(set) var isLoading = false
    @Published private(set) var bookList: [Book] = []
    @Published private(set) var hasSearched = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var currentPage = 0
    @Published private(set) var totalCount = 0
    @Published private(set) var isLoadingNextPage = false
    @Published private(set) var loadMoreError: String?
    private(set) var activeKeyword = ""
    private(set) var activeSearchType: SearchType = .anyWord

    private let searchOperation: SearchOperation
    private var searchGeneration = 0
    private var searchTask: Task<Void, Never>?
    private var nextPageTask: Task<Void, Never>?

    init(searchOperation: @escaping SearchOperation = LibraryCatalogSearchModel.defaultSearch)
    {
        self.searchOperation = searchOperation
    }

    private static func defaultSearch(keyword: String, searchType: SearchType, page: Int) async throws -> BookListResult
    {
        try await LibraryCatalogAPI().search(keyword: keyword, searchType: searchType, page: page)
    }

    var canLoadNextPage: Bool
    {
        hasSearched && !isLoading && !isLoadingNextPage && currentPage > 0 && bookList.count < totalCount
    }

    // MARK: - 搜索

    func search()
    {
        searchGeneration += 1
        let generation = searchGeneration
        searchTask?.cancel()
        nextPageTask?.cancel()
        isLoadingNextPage = false
        loadMoreError = nil

        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else
        {
            bookList = []
            hasSearched = false
            currentPage = 0
            totalCount = 0
            isLoading = false
            errorMessage = "请输入检索关键词。"
            return
        }

        let type = searchType
        activeKeyword = trimmed
        activeSearchType = type
        isLoading = true
        errorMessage = nil
        hasSearched = false
        bookList = []
        currentPage = 0
        totalCount = 0

        searchTask = Task { [weak self] in
            await self?.performSearch(generation: generation, keyword: trimmed, type: type)
        }
    }

    func searchAndWait() async
    {
        search()
        await searchTask?.value
    }

    private func performSearch(generation: Int, keyword: String, type: SearchType) async
    {
        defer { if searchGeneration == generation { isLoading = false } }
        do
        {
            let result = try await searchOperation(keyword, type, 1)
            guard generation == searchGeneration else { return }
            bookList = result.bookList
            currentPage = result.page
            totalCount = result.totalCnt
            hasSearched = true
        }
        catch
        {
            guard generation == searchGeneration else { return }
            if error is CancellationError { return }
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - 翻页

    func loadNextPage()
    {
        guard canLoadNextPage else { return }
        let generation = searchGeneration
        let page = currentPage + 1
        let keyword = activeKeyword
        let type = activeSearchType
        isLoadingNextPage = true
        loadMoreError = nil
        nextPageTask?.cancel()
        nextPageTask = Task { [weak self] in
            await self?.performLoadNextPage(generation: generation, keyword: keyword, type: type, page: page)
        }
    }

    func loadNextPageAndWait() async
    {
        loadNextPage()
        await nextPageTask?.value
    }

    private func performLoadNextPage(generation: Int, keyword: String, type: SearchType, page: Int) async
    {
        defer { if searchGeneration == generation { isLoadingNextPage = false } }
        do
        {
            let result = try await searchOperation(keyword, type, page)
            guard generation == searchGeneration else { return }
            // 后端若意外返回空页，停止继续请求，避免无限触发加载。
            guard !result.bookList.isEmpty else
            {
                totalCount = bookList.count
                return
            }
            bookList.append(contentsOf: result.bookList)
            currentPage = result.page
            totalCount = result.totalCnt
        }
        catch
        {
            guard generation == searchGeneration else { return }
            if error is CancellationError { return }
            // 不使用 errorMessage，否则会把已显示的第一页列表整个替换掉。
            loadMoreError = error.localizedDescription
        }
    }
}
