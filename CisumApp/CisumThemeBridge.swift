import Foundation
import KernelCore
import LumiThemePack
import LumiUI
import MagicKit
import OSLog
import ProviderSettingView
import ProviderTheme
import SwiftUI

/// Cisum-only assembly bridge. Theme definitions, registration, and palette
/// conversion live in the remote Lumi packages; this type only connects them
/// to Cisum's legacy root-view registry and settings contribution protocol.
@MainActor
enum CisumThemeBridge {
    private static let logger = Logger(
        subsystem: "com.coffic.cisum",
        category: "theme-bridge"
    )

    private static var controllers: [ObjectIdentifier: Controller] = [:]

    /// Legacy 主题键。
    ///
    /// 旧版本把选中的主题 ID 直接写进 `UserDefaults.standard`。这里改为
    /// 可注入的偏好存储：生产仍用真实偏好，单元测试可以给它一份独立
    /// suite——既不污染开发者的真实配置，结论也不依赖那台机器上
    /// 之前选过什么主题。
    static let legacyThemeIDKey = "Cisum.SelectedThemeID"

    /// 把旧版保存的主题选择迁移到新的主题 Provider。
    ///
    /// 一次性迁移：每次启动都会调用，但无论成功与否都会清掉 legacy 键，
    /// 否则旧 ID 会在每次启动时重新覆盖用户之后选的新主题。
    /// 仅当 `selectTheme` 抛错时保留键，留给下次启动重试。
    ///
    /// - Parameters:
    ///   - provider: 主题 Provider。
    ///   - preferences: 偏好存储。生产传 ``PreferenceStore/shared``。
    static func migrateLegacySelection(
        in provider: DefaultThemeProviding,
        preferences: PreferenceStore = .shared
    ) {
        guard let legacyID = preferences.defaults.string(forKey: legacyThemeIDKey) else { return }

        guard provider.themes.contains(where: { $0.id == legacyID }) else {
            logger.error("Dropping legacy theme '\(legacyID, privacy: .public)': not in available themes")
            preferences.defaults.removeObject(forKey: legacyThemeIDKey)
            return
        }

        do {
            try provider.selectTheme(id: legacyID)
            preferences.defaults.removeObject(forKey: legacyThemeIDKey)
        } catch {
            logger.error(
                "Legacy theme migration failed for '\(legacyID, privacy: .public)': \(error.localizedDescription, privacy: .public)"
            )
        }
    }

    static func install(_ provider: DefaultThemeProviding, in kernel: KernelCoreContainer) {
        let controller = Controller(provider: provider, kernel: kernel)
        controllers[ObjectIdentifier(provider)] = controller
    }

    static func remove(_ provider: DefaultThemeProviding) {
        controllers.removeValue(forKey: ObjectIdentifier(provider))
        if controllers.isEmpty {
            LumiUIThemeRegistry.shared.onSystemAppearanceDidChange = nil
        }
    }

    @MainActor
    private final class Controller {
        private let provider: DefaultThemeProviding
        private weak var kernel: KernelCoreContainer?
        private var observer: (any ThemeProvidingObserverHandle)?
        /// 上一次烘焙进色板的系统明暗。
        private var bakedSystemColorScheme: ColorScheme?

        init(provider: DefaultThemeProviding, kernel: KernelCoreContainer) {
            self.provider = provider
            self.kernel = kernel
            sync()
            observer = provider.addObserver { [weak self] _ in
                self?.sync()
            }
            // 色板把系统明暗烘焙成快照（LumiPaletteChromeTheme 的 `let colorScheme`），
            // 注册中心在系统外观变化时只会用同一批贡献重新发布，
            // 不重建的话调色板永远停在启动时的明暗。
            LumiUIThemeRegistry.shared.onSystemAppearanceDidChange = { [weak self] in
                self?.syncIfSystemAppearanceChanged()
            }
            registerSettingsContribution()
        }

        private func syncIfSystemAppearanceChanged() {
            guard SystemAppearanceResolver.effectiveColorScheme != bakedSystemColorScheme else { return }
            sync()
        }

        private func sync() {
            let systemScheme = SystemAppearanceResolver.effectiveColorScheme
            bakedSystemColorScheme = systemScheme

            let contributions = provider.themes.map { theme in
                let chrome = LumiPaletteChromeTheme(
                    theme: theme,
                    colorScheme: resolvedColorScheme(for: theme, systemScheme: systemScheme)
                )
                return LumiUIThemeContribution(
                    sortKey: ThemeSortKey(pluginOrder: theme.sortOrder, themeId: theme.id),
                    chromeTheme: chrome,
                    editorThemeId: theme.id
                )
            }

            let registry = LumiUIThemeRegistry.shared
            try? registry.replaceAll(contributions)
            if let selectedID = provider.selectedThemeId {
                try? registry.select(themeId: selectedID)
            }
        }

        private func registerSettingsContribution() {
            guard let kernel else { return }

            kernel.resolveProvider((any SettingViewProviding).self)?.addEntries([
                SettingEntryItem(
                    id: "appearance",
                    title: String(localized: "Appearance"),
                    systemImage: "paintpalette",
                    order: 2
                ) {
                    ThemeSettingsDetailView(theme: self.provider)
                }
            ])
        }

        private func resolvedColorScheme(
            for theme: ProviderTheme.LumiTheme,
            systemScheme: ColorScheme
        ) -> ColorScheme {
            switch theme.appearanceKind {
            case .dark: .dark
            case .light: .light
            case .system: systemScheme
            }
        }
    }
}