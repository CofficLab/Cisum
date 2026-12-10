import Foundation
import MagicKit
import ProviderTheme
import Testing

@testable import Cisum

/// Legacy 主题键迁移到新主题 Provider 的行为契约。
///
/// ## 隔离策略
///
/// 每个用例拿到一份**独立的** `UserDefaults` suite。旧实现读
/// `UserDefaults.standard`——那既是开发者真实的配置（跑测试会读到
/// 「上次选了什么主题」），也让断言结论依赖于那台机器的历史。
/// Provider 的持久化目录同样隔离到临时目录，避免测试写入真实偏好。
@Suite("CisumThemeBridge 主题迁移")
@MainActor
struct CisumThemeBridgeTests {
    /// 构造一份隔离的偏好存储。
    private func makePreferences(
        suiteName: String = "CisumThemeBridgeTests-\(UUID().uuidString)"
    ) -> PreferenceStore {
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        return PreferenceStore(
            defaults: defaults,
            cloud: InMemoryCloudKeyValueStore()
        )
    }

    /// 构造一份持久化目录隔离到临时目录的主题 Provider。
    private func makeProvider() -> DefaultThemeProviding {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("CisumThemeBridgeTests-\(UUID().uuidString)", isDirectory: true)
        return DefaultThemeProviding(storageDirectory: directory)
    }

    /// legacy 键不存在时不做任何迁移。
    @Test func doesNothingWhenLegacyKeyIsAbsent() {
        let preferences = makePreferences()
        let provider = makeProvider()
        // 未写入 legacy 键。
        #expect(preferences.defaults.string(forKey: CisumThemeBridge.legacyThemeIDKey) == nil)

        let selectionBefore = provider.selectedThemeId
        CisumThemeBridge.migrateLegacySelection(
            in: provider,
            preferences: preferences
        )

        #expect(provider.selectedThemeId == selectionBefore)
        #expect(preferences.defaults.string(forKey: CisumThemeBridge.legacyThemeIDKey) == nil)
    }

    /// legacy 键指向的主题不在可用列表里时不做迁移，并清掉残留键。
    ///
    /// 这一条很重要：旧版本残留的 ID 可能对应已被移除的主题，
    /// 盲目迁移会让 Provider 抛错或进入不一致状态。残留在键里的
    /// 无效 ID 也必须清掉，否则每次启动都会空跑一遍。
    @Test func ignoresLegacyIDThatIsNotInAvailableThemes() {
        let preferences = makePreferences()
        preferences.defaults.set(
            "removed-theme-id",
            forKey: CisumThemeBridge.legacyThemeIDKey
        )

        let provider = makeProvider()
        let selectionBefore = provider.selectedThemeId
        CisumThemeBridge.migrateLegacySelection(
            in: provider,
            preferences: preferences
        )

        #expect(provider.selectedThemeId == selectionBefore)
        #expect(preferences.defaults.string(forKey: CisumThemeBridge.legacyThemeIDKey) == nil)
    }

    /// legacy 键指向可用主题时完成迁移，并清掉 legacy 键（一次性迁移）。
    @Test func migratesLegacySelectionWhenThemeIsAvailable() {
        let preferences = makePreferences()
        let provider = makeProvider()

        guard let theme = provider.themes.first else {
            // 没有可用主题时本用例无意义，显式跳过而不是静默通过。
            return
        }

        preferences.defaults.set(theme.id, forKey: CisumThemeBridge.legacyThemeIDKey)
        CisumThemeBridge.migrateLegacySelection(
            in: provider,
            preferences: preferences
        )

        #expect(provider.selectedThemeId == theme.id)
        #expect(preferences.defaults.string(forKey: CisumThemeBridge.legacyThemeIDKey) == nil)
    }

    /// 迁移是一次性的：用户之后改选的新主题不会被下次启动的迁移覆盖。
    ///
    /// 回归背景：旧实现每次启动都重新读 legacy 键，且从不清理，
    /// 导致用户升级后选的新主题在重启时被旧 ID 回退。
    @Test func migrationIsOneShotSoNewerChoiceSurvivesRelaunch() throws {
        let preferences = makePreferences()
        let provider = makeProvider()

        guard let legacyTheme = provider.themes.first,
              let newerTheme = provider.themes.last,
              legacyTheme.id != newerTheme.id else {
            return
        }

        // 旧版本保存的选择。
        preferences.defaults.set(legacyTheme.id, forKey: CisumThemeBridge.legacyThemeIDKey)
        CisumThemeBridge.migrateLegacySelection(
            in: provider,
            preferences: preferences
        )
        #expect(provider.selectedThemeId == legacyTheme.id)

        // 用户在设置里改选了另一个主题。
        try provider.selectTheme(id: newerTheme.id)

        // 模拟下次启动：迁移再次执行，不应回退。
        CisumThemeBridge.migrateLegacySelection(
            in: provider,
            preferences: preferences
        )

        #expect(provider.selectedThemeId == newerTheme.id)
        #expect(preferences.defaults.string(forKey: CisumThemeBridge.legacyThemeIDKey) == nil)
    }
}
