import Foundation
import KernelCore
import Testing

@testable import Cisum

/// 插件管理器插件在 Cisum 中的启用状态守卫。
///
/// Cisum 的内置插件全部是 `alwaysOn` / `required`：书库、音频、欢迎页、
/// 仓库引导等模块都必须加载使用，不做用户可配置的启停。
/// 因此「插件管理」入口不会出现在设置侧边栏。
///
/// 这个守卫固化该决策：插件目录里不允许出现用户可配置插件，
/// 插件管理器自身则保持启用（为将来的可选插件保留入口能力）。
@MainActor
@Suite("插件管理器启用状态")
struct PluginManagerEnablementTests {
    /// 插件管理器插件的唯一标识。
    private static let pluginManagerID = "com.coffic.cisum.plugin.plugin-manager"

    /// 插件管理器在 Cisum 的插件目录里必须是 `.required` 策略。
    @Test("插件管理器在 Cisum 是 required 策略")
    func pluginManagerIsRequired() {
        let plugin = CisumPluginFactory.makePlugins()
            .first { $0.id == Self.pluginManagerID }

        #expect(
            plugin != nil,
            "插件目录里应包含插件管理器（id：\(Self.pluginManagerID)）"
        )
        #expect(
            plugin?.metadata.policy == .required,
            "插件管理器必须保持启用，为将来的可选插件保留管理入口"
        )
    }

    /// 插件目录里不允许有用户可配置插件，否则「插件管理」入口会重新出现。
    @Test("插件目录不含用户可配置插件")
    func pluginCatalogHasNoConfigurablePlugins() {
        let configurablePlugins = CisumPluginFactory.makePlugins()
            .filter { $0.metadata.policy.isConfigurable }

        #expect(
            configurablePlugins.isEmpty,
            "内置插件必须全部加载使用，不应出现在「插件管理」里：\(configurablePlugins.map(\.id))"
        )
    }

    /// `.required` 的插件管理器会被内核注册并启动。
    @Test("required 策略的插件管理器会被内核启动")
    func requiredPluginIsStarted() async throws {
        let kernel = KernelCoreContainer()

        // 内核在启动前按策略过滤：`.disabled` 的插件不注册、不启动。
        let activePlugins = CisumPluginFactory.makePlugins()
            .filter { $0.metadata.policy != .disabled }

        try await kernel.startAsync(plugins: activePlugins)

        #expect(
            kernel.isPluginRegistered(id: Self.pluginManagerID),
            "启用策略的插件管理器应被内核注册"
        )
    }
}
