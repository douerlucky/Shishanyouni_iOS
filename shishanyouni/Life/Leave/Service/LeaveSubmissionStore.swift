import Foundation

/// 只记录提交结果，便于重新进入后避免重复提交。
enum LeaveSubmissionState: String
{
    case awaitingResult
    case submitted
}

enum LeaveSubmissionStore
{
    private static let keyPrefix = "leave_submission_state."

    static func state(for account: String, defaults: UserDefaults = .standard) -> LeaveSubmissionState?
    {
        guard !account.isEmpty, let value = defaults.string(forKey: keyPrefix + account) else { return nil }
        return LeaveSubmissionState(rawValue: value)
    }

    static func set(_ state: LeaveSubmissionState?, for account: String, defaults: UserDefaults = .standard)
    {
        guard !account.isEmpty else { return }
        let key = keyPrefix + account
        if let state { defaults.set(state.rawValue, forKey: key) }
        else { defaults.removeObject(forKey: key) }
    }
}
