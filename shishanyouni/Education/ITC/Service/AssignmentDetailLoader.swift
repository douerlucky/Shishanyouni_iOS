import Foundation

/// 作业列表的详情批量加载：限制并发数，并为每条作业保留独立失败信息。
///
/// 此前 `withTaskGroup` 直接把列表里所有作业一起 `addTask`（30–60 条同时发），
/// 弱网或限流时会大面积失败且没有提示。这里改成固定窗口的 worker，失败的回退给调用方展示重试。
enum AssignmentDetailLoader
{
    static let defaultMaxConcurrent = 4

    struct Outcome
    {
        var details: [String: ITC_Assignment] = [:]
        var errors: [String: String] = [:]
    }

    static func load(
        assignments: [ITC_Assignment],
        maxConcurrent: Int = defaultMaxConcurrent,
        fetch: @escaping (ITC_Assignment) async throws -> ITC_Assignment
    ) async -> Outcome
    {
        guard !assignments.isEmpty else { return Outcome() }
        let limit = max(1, maxConcurrent)

        return await withTaskGroup(of: (String, ITC_Assignment?, String?).self)
        { group in
            var nextIndex = 0
            var inFlight = 0
            var outcome = Outcome()

            while inFlight < limit, nextIndex < assignments.count
            {
                let assignment = assignments[nextIndex]
                group.addTask
                {
                    do
                    {
                        let detail = try await fetch(assignment)
                        return (assignment.assignID, detail, nil)
                    }
                    catch
                    {
                        return (assignment.assignID, nil, error.localizedDescription)
                    }
                }
                nextIndex += 1
                inFlight += 1
            }

            while let (assignID, detail, message) = await group.next()
            {
                inFlight -= 1
                if let detail
                {
                    outcome.details[assignID] = detail
                }
                else if let message
                {
                    outcome.errors[assignID] = message
                }

                if nextIndex < assignments.count
                {
                    let assignment = assignments[nextIndex]
                    group.addTask
                    {
                        do
                        {
                            let detail = try await fetch(assignment)
                            return (assignment.assignID, detail, nil)
                        }
                        catch
                        {
                            return (assignment.assignID, nil, error.localizedDescription)
                        }
                    }
                    nextIndex += 1
                    inFlight += 1
                }
            }

            return outcome
        }
    }
}
