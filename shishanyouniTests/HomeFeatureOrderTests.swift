import Foundation

#if !HOME_ORDER_OFFLINE_TESTS
import Testing
@testable import shishanyouni

struct HomeFeatureOrderTests
{
    @Test(arguments: HomeOrderScenario.allCases)
    func savedOrder(scenario: HomeOrderScenario) throws
    {
        try scenario.verify()
    }

    @Test("学业总览只读本地记录，打开总览无需查询授权")
    func academicOverviewIsLocal()
    {
        #expect(HomeFeatureDestination.academic.authorizationScope == nil)
    }

    @Test("充电桩查询不需要账号授权或校园通行证")
    func chargingStationIsFree()
    {
        #expect(HomeFeatureDestination.chargingStation.authorizationScope == nil)
    }
}
#endif

enum HomeOrderScenario: String, CaseIterable
{
    case favoritesPersist
    case favoritesStayEmpty
    case loginKeepsCustomOrder
    case catalogPersists
    case categoriesStayIndependent
    case catalogAndFavoritesStayIndependent
    case newFeaturesRemainVisible
    case hiddenFeaturesArePreserved
    case chargingStationDefault
    case chargingStationMigration
    case chargingStationPreservesEmptyFavorites
    case academicMigration
    case academicSingleAndRemoved

    func verify() throws
    {
        let suite = "HomeFeatureOrderTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        // 模拟旧版本已经保存的常用功能；旧版本没有新增功能的迁移标记。
        switch self
        {
        case .academicMigration:
            defaults.set(true, forKey: "home_added_charging_station")
            defaults.set(try JSONEncoder().encode(["club", "exams", "bus", "grades"]), forKey: "home_preferred_feature_keys")
            defaults.set(try JSONEncoder().encode(["itc", "grades", "teachingEvaluation", "exams"]), forKey: "home_catalog_feature_keys")
        case .academicSingleAndRemoved:
            defaults.set(true, forKey: "home_added_charging_station")
            defaults.set(try JSONEncoder().encode(["bus", "grades"]), forKey: "home_preferred_feature_keys")
        case .chargingStationMigration:
            defaults.set(try JSONEncoder().encode([HomeFeatureKey.club, .bus]), forKey: "home_preferred_feature_keys")
        case .chargingStationPreservesEmptyFavorites:
            defaults.set(try JSONEncoder().encode([HomeFeatureKey]()), forKey: "home_preferred_feature_keys")
        default:
            break
        }
        let layer = HomeLayer(defaults: defaults)

        switch self
        {
        case .academicMigration:
            try require(layer.preferredKeys == [.club, .academic, .bus])
            try require(layer.catalogKeys == [.itc, .academic, .teachingEvaluation])
            let restored = HomeLayer(defaults: defaults)
            try require(restored.preferredKeys == layer.preferredKeys && restored.catalogKeys == layer.catalogKeys)
            try require(layer.visiblePreferredKeys(from: [.club, .bus]) == [.club, .bus])

        case .academicSingleAndRemoved:
            try require(layer.preferredKeys == [.bus, .academic])
            layer.remove(.academic)
            let restored = HomeLayer(defaults: defaults)
            restored.applyFirstLoginDefaultsIfNeeded(for: "test-user")
            try require(restored.preferredKeys == [.bus])

        case .favoritesPersist:
            layer.updateVisibleOrder([.club, .bus, .classroom, .physicalCalculator, .strategy, .chargingStation])
            try require(HomeLayer(defaults: defaults).preferredKeys == [.club, .bus, .classroom, .physicalCalculator, .strategy, .chargingStation])

        case .favoritesStayEmpty:
            for key in layer.preferredKeys { layer.remove(key) }
            let restored = HomeLayer(defaults: defaults)
            restored.applyFirstLoginDefaultsIfNeeded(for: "test-user")
            try require(restored.preferredKeys.isEmpty)

        case .loginKeepsCustomOrder:
            layer.updateVisibleOrder([.club, .bus])
            let restored = HomeLayer(defaults: defaults)
            restored.applyFirstLoginDefaultsIfNeeded(for: "test-user")
            try require(restored.preferredKeys == layer.preferredKeys)

        case .catalogPersists:
            layer.updateCatalogOrder([.itc, .teachingEvaluation, .academic])
            let restored = HomeLayer(defaults: defaults)
            try require(restored.visibleCatalogKeys(from: [.academic, .teachingEvaluation, .itc]) == [.itc, .teachingEvaluation, .academic])

        case .categoriesStayIndependent:
            layer.updateCatalogOrder([.itc, .teachingEvaluation, .academic])
            layer.updateCatalogOrder([.physicalCalculator, .nanhuRun, .physicalTest])
            try require(layer.visibleCatalogKeys(from: [.academic, .teachingEvaluation, .itc]) == [.itc, .teachingEvaluation, .academic])
            try require(layer.visibleCatalogKeys(from: [.physicalTest, .nanhuRun, .physicalCalculator]) == [.physicalCalculator, .nanhuRun, .physicalTest])

        case .catalogAndFavoritesStayIndependent:
            let initialFavorites = layer.preferredKeys
            layer.updateCatalogOrder([.teachingEvaluation, .academic])
            try require(layer.preferredKeys == initialFavorites)
            let catalog = layer.catalogKeys
            layer.updateVisibleOrder(Array(initialFavorites.reversed()))
            try require(layer.catalogKeys == catalog)

        case .newFeaturesRemainVisible:
            layer.updateCatalogOrder([.teachingEvaluation, .academic])
            try require(layer.visibleCatalogKeys(from: [.academic, .teachingEvaluation, .allCourses, .chooseCourse]) == [.teachingEvaluation, .academic, .allCourses, .chooseCourse])

        case .hiddenFeaturesArePreserved:
            layer.updateCatalogOrder([.academic, .teachingEvaluation, .allCourses])
            layer.updateCatalogOrder([.allCourses, .teachingEvaluation])
            try require(layer.catalogKeys.contains(.academic))
            layer.updateVisibleOrder([.club, .bus])
            try require(layer.preferredKeys.contains(.classroom))

        case .chargingStationDefault:
            try require(layer.preferredKeys.contains(.chargingStation))
            layer.applyFirstLoginDefaultsIfNeeded(for: "test-user")
            try require(layer.preferredKeys.contains(.chargingStation))

        case .chargingStationMigration:
            try require(layer.preferredKeys == [.club, .bus, .chargingStation])
            layer.remove(.chargingStation)
            try require(HomeLayer(defaults: defaults).preferredKeys == [.club, .bus])

        case .chargingStationPreservesEmptyFavorites:
            try require(layer.preferredKeys.isEmpty)
            layer.applyFirstLoginDefaultsIfNeeded(for: "test-user")
            try require(HomeLayer(defaults: defaults).preferredKeys.isEmpty)
        }
    }

    private func require(_ condition: Bool) throws
    {
        if !condition { throw HomeOrderFailure(scenario: rawValue) }
    }
}

private struct HomeOrderFailure: Error
{
    let scenario: String
}

#if HOME_ORDER_OFFLINE_TESTS
@main
struct HomeOrderOfflineRunner
{
    static func main() throws
    {
        for scenario in HomeOrderScenario.allCases
        {
            try scenario.verify()
            print("PASS \(scenario.rawValue)")
        }
        print("Home feature order: \(HomeOrderScenario.allCases.count) passed")
    }
}
#endif
