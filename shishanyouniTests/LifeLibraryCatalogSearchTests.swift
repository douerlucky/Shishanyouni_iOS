import Foundation
import Testing
@testable import shishanyouni

@MainActor
@Suite("Life · 馆藏检索搜索 / 翻页竞态（LF-9）")
struct LifeLibraryCatalogSearchTests
{
    @Test("新搜索会取消旧搜索，旧搜索结果不会覆盖新结果")
    func newSearchWinsOverStaleSearch() async
    {
        let fake = DelayedCatalogSearch()
        let model = makeModel(fake)

        model.keyword = "旧词"
        model.search()
        await waitUntil { fake.requests.count == 1 }
        #expect(fake.requests[0].keyword == "旧词" && fake.requests[0].page == 1)

        model.keyword = "新词"
        model.search()
        await waitUntil { fake.requests.count == 2 }
        #expect(fake.requests[1].keyword == "新词")
        #expect(model.isLoading)

        fake.succeed(0, books: [book("旧书")], page: 1, total: 5)
        try? await Task.sleep(nanoseconds: 20_000_000)
        #expect(model.bookList.isEmpty, "旧搜索的响应不能覆盖新搜索")
        #expect(model.isLoading)

        fake.succeed(1, books: [book("新书")], page: 1, total: 1)
        await waitUntil { !model.isLoading }
        #expect(model.bookList.map(\.name) == ["新书"])
        #expect(model.currentPage == 1)
        #expect(model.totalCount == 1)
        #expect(model.hasSearched)
    }

    @Test("后发先至：旧搜索的响应回到时任务已取消，不能写 bookList")
    func lateStaleSearchResponseIsIgnored() async
    {
        let fake = DelayedCatalogSearch()
        let model = makeModel(fake)

        model.keyword = "a"
        model.search()
        await waitUntil { fake.requests.count == 1 }
        model.keyword = "b"
        model.search()
        await waitUntil { fake.requests.count == 2 }

        fake.succeed(1, books: [book("b1")], page: 1, total: 1)
        await waitUntil { !model.isLoading }
        #expect(model.bookList.map(\.name) == ["b1"])
        #expect(model.activeKeyword == "b")

        fake.succeed(0, books: [book("a1"), book("a2")], page: 1, total: 2)
        try? await Task.sleep(nanoseconds: 20_000_000)
        #expect(model.bookList.map(\.name) == ["b1"])
        #expect(model.errorMessage == nil)
    }

    @Test("旧搜索的翻页响应不会追加到新搜索里")
    func staleNextPageDoesNotAppendToNewSearch() async
    {
        let fake = DelayedCatalogSearch()
        let model = makeModel(fake)

        model.keyword = "a"
        model.search()
        await waitUntil { fake.requests.count == 1 }
        fake.succeed(0, books: [book("a1")], page: 1, total: 3)
        await waitUntil { !model.isLoading }

        model.loadNextPage()
        await waitUntil { fake.requests.count == 2 }
        #expect(fake.requests[1].page == 2 && fake.requests[1].keyword == "a")
        #expect(model.isLoadingNextPage)

        model.keyword = "b"
        model.search()
        await waitUntil { fake.requests.count == 3 }
        #expect(!model.isLoadingNextPage, "新搜索开始后旧翻页的 loading 要清掉")

        fake.succeed(2, books: [book("b1")], page: 1, total: 1)
        await waitUntil { !model.isLoading }

        fake.succeed(1, books: [book("a2"), book("a3")], page: 2, total: 3)
        try? await Task.sleep(nanoseconds: 20_000_000)
        #expect(model.bookList.map(\.name) == ["b1"])
        #expect(model.currentPage == 1)
        #expect(model.totalCount == 1)
        #expect(!model.isLoadingNextPage)
    }

    @Test("翻页成功会追加；空页会停止继续加载")
    func loadNextPageAppendsAndEmptyPageStops() async
    {
        let fake = DelayedCatalogSearch()
        let model = makeModel(fake)

        model.keyword = "a"
        model.search()
        await waitUntil { fake.requests.count == 1 }
        fake.succeed(0, books: [book("1"), book("2")], page: 1, total: 4)
        await waitUntil { !model.isLoading }
        #expect(model.canLoadNextPage)

        model.loadNextPage()
        await waitUntil { fake.requests.count == 2 }
        fake.succeed(1, books: [book("3"), book("4")], page: 2, total: 4)
        await waitUntil { !model.isLoadingNextPage }
        #expect(model.bookList.map(\.name) == ["1", "2", "3", "4"])
        #expect(model.currentPage == 2)
        #expect(!model.canLoadNextPage)

        model.loadNextPage()
        try? await Task.sleep(nanoseconds: 20_000_000)
        #expect(fake.requests.count == 2, "已无下一页时不应再发请求")

        model.keyword = "b"
        model.search()
        await waitUntil { fake.requests.count == 3 }
        fake.succeed(2, books: [book("b1")], page: 1, total: 10)
        await waitUntil { !model.isLoading }
        model.loadNextPage()
        await waitUntil { fake.requests.count == 4 }
        #expect(fake.requests[3].page == 2)
        fake.succeed(3, books: [], page: 2, total: 10)
        await waitUntil { !model.isLoadingNextPage }
        #expect(model.totalCount == 1)
        #expect(!model.canLoadNextPage)
    }

    @Test("旧翻页失败不会污染新搜索的 loadMoreError")
    func staleNextPageFailureDoesNotPollute() async
    {
        let fake = DelayedCatalogSearch()
        let model = makeModel(fake)

        model.keyword = "a"
        model.search()
        await waitUntil { fake.requests.count == 1 }
        fake.succeed(0, books: [book("a1")], page: 1, total: 5)
        await waitUntil { !model.isLoading }
        model.loadNextPage()
        await waitUntil { fake.requests.count == 2 }

        model.keyword = "b"
        model.search()
        await waitUntil { fake.requests.count == 3 }
        fake.succeed(2, books: [book("b1")], page: 1, total: 1)
        await waitUntil { !model.isLoading }

        fake.fail(1, with: URLError(.timedOut))
        try? await Task.sleep(nanoseconds: 20_000_000)
        #expect(model.loadMoreError == nil)
        #expect(model.bookList.map(\.name) == ["b1"])
    }

    @Test("空关键词直接提示，不发起请求")
    func emptyKeywordShowsMessage() async
    {
        let fake = DelayedCatalogSearch()
        let model = makeModel(fake)
        model.keyword = "   "
        model.search()
        try? await Task.sleep(nanoseconds: 20_000_000)
        #expect(model.errorMessage == "请输入检索关键词。")
        #expect(!model.isLoading)
        #expect(fake.requests.isEmpty)
    }

    // MARK: - Helpers

    private func makeModel(_ fake: DelayedCatalogSearch) -> LibraryCatalogSearchModel
    {
        LibraryCatalogSearchModel { keyword, searchType, page in
            try await fake.search(keyword, searchType, page)
        }
    }

    private func book(_ name: String) -> Book
    {
        Book(name: name, author: "作者", publish: "出版社", rd: "rd-\\(name)", no: "no-\\(name)")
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

@MainActor
private final class DelayedCatalogSearch
{
    struct Request
    {
        let keyword: String
        let searchType: SearchType
        let page: Int
        let continuation: CheckedContinuation<BookListResult, Error>
    }

    private(set) var requests: [Request] = []

    func search(_ keyword: String, _ searchType: SearchType, _ page: Int) async throws -> BookListResult
    {
        try await withCheckedThrowingContinuation
        { continuation in
            requests.append(Request(keyword: keyword, searchType: searchType, page: page, continuation: continuation))
        }
    }

    func succeed(_ index: Int, books: [Book], page: Int, total: Int)
    {
        requests[index].continuation.resume(returning: BookListResult(bookList: books, page: page, totalCnt: total))
    }

    func fail(_ index: Int, with error: Error)
    {
        requests[index].continuation.resume(throwing: error)
    }
}
