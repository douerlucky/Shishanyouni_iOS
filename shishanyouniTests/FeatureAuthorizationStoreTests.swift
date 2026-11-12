import Foundation

#if !AUTHORIZATION_STORE_OFFLINE_TESTS
import Testing
@testable import shishanyouni

struct FeatureAuthorizationStoreTests
{
    @Test(arguments: AuthorizationStoreScenario.allCases)
    func rememberedAuthorization(scenario: AuthorizationStoreScenario) throws
    {
        try scenario.verify()
    }
}
#endif

enum AuthorizationStoreScenario: String, CaseIterable
{
    case separatesAccountsAndFeatures
    case revokesOnlySelectedFeature
    case revokesAllAccountsWithoutAffectingOtherPreferences
    case preservesExistingAccountNormalization

    func verify() throws
    {
        let suite = "FeatureAuthorizationStoreTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        FeatureAuthorizationStore.rememberAuthorization(.grades, account: "alice", defaults: defaults)

        switch self
        {
        case .separatesAccountsAndFeatures:
            try require(FeatureAuthorizationStore.isAuthorized(.grades, account: "alice", defaults: defaults))
            try require(!FeatureAuthorizationStore.isAuthorized(.exams, account: "alice", defaults: defaults))
            try require(!FeatureAuthorizationStore.isAuthorized(.grades, account: "bob", defaults: defaults))

        case .revokesOnlySelectedFeature:
            FeatureAuthorizationStore.rememberAuthorization(.exams, account: "alice", defaults: defaults)
            FeatureAuthorizationStore.rememberAuthorization(.grades, account: "bob", defaults: defaults)
            FeatureAuthorizationStore.revoke(.grades, account: "alice", defaults: defaults)
            try require(!FeatureAuthorizationStore.isAuthorized(.grades, account: "alice", defaults: defaults))
            try require(FeatureAuthorizationStore.isAuthorized(.exams, account: "alice", defaults: defaults))
            try require(FeatureAuthorizationStore.isAuthorized(.grades, account: "bob", defaults: defaults))

        case .revokesAllAccountsWithoutAffectingOtherPreferences:
            FeatureAuthorizationStore.rememberAuthorization(.exams, account: "bob", defaults: defaults)
            defaults.set(true, forKey: "another_preference")
            FeatureAuthorizationStore.revokeAll(defaults: defaults)
            try require(!FeatureAuthorizationStore.isAuthorized(.grades, account: "alice", defaults: defaults))
            try require(!FeatureAuthorizationStore.isAuthorized(.exams, account: "bob", defaults: defaults))
            try require(defaults.bool(forKey: "another_preference"))

        case .preservesExistingAccountNormalization:
            try require(FeatureAuthorizationStore.isAuthorized(.grades, account: "  alice\n", defaults: defaults))
            FeatureAuthorizationStore.rememberAuthorization(.exams, account: " ", defaults: defaults)
            try require(FeatureAuthorizationStore.isAuthorized(.exams, account: "", defaults: defaults))
        }
    }

    private func require(_ condition: Bool) throws
    {
        if !condition { throw AuthorizationStoreFailure(scenario: rawValue) }
    }
}

private struct AuthorizationStoreFailure: Error
{
    let scenario: String
}

#if AUTHORIZATION_STORE_OFFLINE_TESTS
@main
struct AuthorizationStoreOfflineRunner
{
    static func main() throws
    {
        for scenario in AuthorizationStoreScenario.allCases
        {
            try scenario.verify()
            print("PASS \(scenario.rawValue)")
        }
        print("Feature authorization store: \(AuthorizationStoreScenario.allCases.count) passed")
    }
}
#endif
