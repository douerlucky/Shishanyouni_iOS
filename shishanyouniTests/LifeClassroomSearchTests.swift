import Foundation
import Testing
@testable import shishanyouni

@MainActor
@Suite("Life · 空教室日期切换竞态（LF-7）")
struct LifeClassroomSearchTests
{
    @Test("旧日期响应后到不会覆盖新日期的结果")
    func staleDateResponseDoesNotOverwrite() async throws
    {
        let service = DelayedClassroomService()
        let model = ClassroomViewModel(query: ClassroomQuery(selectedDate: day(21)), service: service)

        model.search()
        await waitUntil { service.requests.count == 1 }
        #expect(service.requests[0].date == "2026-12-21")

        model.query.selectedDate = day(22)
        model.search()
        await waitUntil { service.requests.count == 2 }
        #expect(service.requests[1].date == "2026-12-22")
        #expect(model.rooms.isEmpty)
        #expect(model.isLoading)

        // 旧日期（21 日）的响应后到：必须被丢弃，不能覆盖 22 日的请求状态。
        service.succeed(0, [room(slots: [1, 1, 1, 1, 1])])
        try? await Task.sleep(nanoseconds: 20_000_000)
        #expect(model.rooms.isEmpty)
        #expect(model.isLoading)

        service.succeed(1, [room(slots: [0, 0, 0, 0, 0])])
        await waitUntil { !model.isLoading }
        #expect(model.rooms.count == 1)
        #expect(model.rooms[0].slots == [0, 0, 0, 0, 0])
    }

    @Test("先发后到的旧请求不会提前结束新请求的 loading")
    func staleCompletionDoesNotClearLoading() async throws
    {
        let service = DelayedClassroomService()
        let model = ClassroomViewModel(query: ClassroomQuery(selectedDate: day(21)), service: service)

        model.search()
        await waitUntil { service.requests.count == 1 }
        model.query.selectedDate = day(22)
        model.search()
        await waitUntil { service.requests.count == 2 }

        service.succeed(0, [room(slots: [1, 1, 1, 1, 1])])
        try? await Task.sleep(nanoseconds: 20_000_000)
        #expect(model.isLoading, "旧请求完成不能把 isLoading 置 false")

        service.succeed(1, [room(slots: [0, 0, 0, 0, 0])])
        await waitUntil { !model.isLoading }
        #expect(model.rooms.count == 1)
    }

    @Test("切日期先清空旧房间；失败后不保留上一天数据，并给出可重试的错误")
    func failureClearsOldRoomsAndCanRetry() async throws
    {
        let service = DelayedClassroomService()
        let model = ClassroomViewModel(query: ClassroomQuery(selectedDate: day(21)), service: service)

        model.search()
        await waitUntil { service.requests.count == 1 }
        service.succeed(0, [room(slots: [1, 0, 1, 0, 1])])
        await waitUntil { !model.isLoading }
        #expect(model.rooms.count == 1)

        model.query.selectedDate = day(22)
        model.search()
        #expect(model.rooms.isEmpty, "切换日期后立刻清空，不能继续展示上一天")
        await waitUntil { service.requests.count == 2 }

        service.fail(1, with: NSError(domain: "test", code: 7, userInfo: [NSLocalizedDescriptionKey: "网络错误"]))
        await waitUntil { model.alert != nil }
        #expect(model.rooms.isEmpty)
        #expect(!model.isLoading)
        #expect(model.alert?.retry != nil)

        model.alert?.retry?()
        await waitUntil { service.requests.count == 3 }
        #expect(service.requests[2].date == "2026-12-22")

        service.succeed(2, [room(slots: [0, 0, 0, 0, 0]), room(slots: [0, 0, 0, 0, 0])])
        await waitUntil { !model.isLoading }
        #expect(model.rooms.count == 2)
    }

    @Test("空结果弹出说明且没有可误导的重试按钮")
    func emptyResultHasNoRetry() async throws
    {
        let service = DelayedClassroomService()
        let model = ClassroomViewModel(query: ClassroomQuery(selectedDate: day(21)), service: service)
        model.search()
        await waitUntil { service.requests.count == 1 }
        service.succeed(0, [])
        await waitUntil { model.alert != nil }
        #expect(model.rooms.isEmpty)
        #expect(!model.isLoading)
        #expect(model.alert?.title == "噫！")
        #expect(model.alert?.retry == nil)
    }

    @Test("查询参数变化后旧响应因日期 / 地点不匹配被丢弃")
    func mismatchedQueryIsDiscarded() async throws
    {
        let service = DelayedClassroomService()
        let model = ClassroomViewModel(query: ClassroomQuery(selectedDate: day(21)), service: service)
        model.search()
        await waitUntil { service.requests.count == 1 }

        // 不经 search() 直接改查询条件（模拟 UI 状态先变、请求尚未重发）
        model.query.selectedDate = day(23)
        service.succeed(0, [room(slots: [1, 1, 1, 1, 1])])
        try? await Task.sleep(nanoseconds: 20_000_000)
        #expect(model.rooms.isEmpty)
    }

    // MARK: - Helpers

    private func day(_ day: Int) -> Date
    {
        Calendar.school.date(from: DateComponents(year: 2026, month: 12, day: day))!
    }

    private func room(slots: [Int]) -> RoomStatus
    {
        RoomStatus(arrayIndex: 0, slots: slots)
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
private final class DelayedClassroomService: ClassroomAPIServing
{
    struct Request
    {
        let date: String
        let siteName: String
        let continuation: CheckedContinuation<[RoomStatus], Error>
    }

    private(set) var requests: [Request] = []

    func fetchEmptyRooms(dateStr: String, siteName: String) async throws -> [RoomStatus]
    {
        try await withCheckedThrowingContinuation
        { continuation in
            requests.append(Request(date: dateStr, siteName: siteName, continuation: continuation))
        }
    }

    func succeed(_ index: Int, _ rooms: [RoomStatus])
    {
        requests[index].continuation.resume(returning: rooms)
    }

    func fail(_ index: Int, with error: Error)
    {
        requests[index].continuation.resume(throwing: error)
    }
}
