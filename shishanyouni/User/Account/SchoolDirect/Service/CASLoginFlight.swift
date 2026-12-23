import Foundation

/// 同一账号 + 同一服务的 CAS 登录单飞：并发调用共享同一个登录 Task，避免重复短信验证。
actor CASLoginFlight
{
    static let shared = CASLoginFlight()

    private var tasks: [String: Task<String, Error>] = [:]

    func value(forKey key: String, operation: @escaping () async throws -> String) async throws -> String
    {
        if let task = tasks[key]
        {
            return try await task.value
        }

        let task = Task { try await operation() }
        tasks[key] = task

        do
        {
            let result = try await task.value
            tasks[key] = nil
            return result
        }
        catch
        {
            tasks[key] = nil
            throw error
        }
    }
}
