import Foundation
import SwiftUI
import UIKit

protocol ClassroomAPIServing: AnyObject
{
    func fetchEmptyRooms(dateStr: String, siteName: String) async throws -> [RoomStatus]
}

extension ClassroomAPI: ClassroomAPIServing {}

struct ClassroomSearchAlert: Identifiable
{
    let id = UUID()
    let title: String
    let message: String
    let retry: (() -> Void)?
}

/// 空教室查询状态机（LF-7）：日期 / 地点切换会取消旧 Task 并 +generation，
/// 旧响应返回时直接丢弃；查询开始时先清空 rooms，失败时不会保留上一天的数据冒充结果。
@MainActor
final class ClassroomViewModel: ObservableObject
{
    @Published var query: ClassroomQuery
    @Published private(set) var rooms: [RoomStatus] = []
    @Published private(set) var isLoading = false
    @Published var alert: ClassroomSearchAlert?

    private let service: ClassroomAPIServing
    private var searchGeneration = 0
    private var searchTask: Task<Void, Never>?

    init(query: ClassroomQuery = .withSavedLocation(), service: ClassroomAPIServing = ClassroomAPI())
    {
        self.query = query
        self.service = service
    }

    func search()
    {
        searchGeneration += 1
        let generation = searchGeneration
        let date = query.dateString
        let siteName = query.siteName
        searchTask?.cancel()
        isLoading = true
        alert = nil
        rooms = []
        searchTask = Task { [weak self] in
            await self?.performSearch(generation: generation, date: date, siteName: siteName)
        }
    }

    func searchAndWait() async
    {
        search()
        await searchTask?.value
    }

    private func performSearch(generation: Int, date: String, siteName: String) async
    {
        defer { if isCurrent(generation, date: date, siteName: siteName) { isLoading = false } }
        do
        {
            let result = try await service.fetchEmptyRooms(dateStr: date, siteName: siteName)
            guard isCurrent(generation, date: date, siteName: siteName) else { return }
            rooms = result
            if result.isEmpty
            {
                alert = ClassroomSearchAlert(title: "噫！", message: "没有找到数据，系统好像有问题！", retry: nil)
            }
            else
            {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            }
        }
        catch
        {
            guard isCurrent(generation, date: date, siteName: siteName) else { return }
            if error is CancellationError { return }
            rooms = []
            alert = ClassroomSearchAlert(
                title: "哎呀，出错了",
                message: error.localizedDescription,
                retry: { [weak self] in self?.search() }
            )
            UINotificationFeedbackGenerator().notificationOccurred(.error)
        }
    }

    private func isCurrent(_ generation: Int, date: String, siteName: String) -> Bool
    {
        !Task.isCancelled && searchGeneration == generation && query.dateString == date && query.siteName == siteName
    }

    func shiftDate(by days: Int)
    {
        guard let date = Calendar.school.date(byAdding: .day, value: days, to: query.selectedDate)
        else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        query.selectedDate = Calendar.school.startOfDay(for: date)
    }

    func saveLocation()
    {
        query.saveLocation()
    }
}
