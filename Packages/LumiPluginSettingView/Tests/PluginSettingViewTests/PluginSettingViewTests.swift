import KernelCore
import ProviderSettingView
import SwiftUI
import Testing
@testable import PluginSettingView

@MainActor
private final class SettingViewEventRecorder {
    private(set) var entriesChangedCount = 0
    private(set) var projectDetailSectionsChangedCount = 0
    private(set) var selectedEntryIDs: [String?] = []

    func record(_ event: SettingViewEvent) {
        switch event {
        case .entriesChanged:
            entriesChangedCount += 1
        case .projectDetailSectionsChanged:
            projectDetailSectionsChangedCount += 1
        case .selectedEntryChanged(let id):
            selectedEntryIDs.append(id)
        }
    }
}

@MainActor
private func makeEntry(id: String, order: Int = 200) -> SettingEntryItem {
    SettingEntryItem(id: id, title: id, systemImage: "gearshape", order: order) {
        Text(id)
    }
}

@MainActor
private func makeSection(id: String, order: Int = 200) -> ProjectDetailSectionItem {
    ProjectDetailSectionItem(id: id, order: order) { _ in
        Text(id)
    }
}

@Suite("PluginSettingView")
@MainActor
struct PluginSettingViewTests {

    @Test("插件替换默认设置 Provider 并保留已有入口")
    func replacesProviderAndPreservesEntries() throws {
        let kernel = KernelCoreContainer()
        let settings = DefaultSettingViewProviding()
        settings.registerEntries([
            SettingEntryItem(id: "appearance", title: "外观", systemImage: "paintpalette") {
                Text("appearance")
            },
        ])
        try kernel.registerProvider((any SettingViewProviding).self, settings)

        try PluginSettingView().onBoot(kernel: kernel)

        let replacement = try #require(kernel.resolveProvider((any SettingViewProviding).self))
        #expect(replacement.entries.map(\.id) == ["appearance"])
        #expect(replacement.selectedEntryID == "appearance")
        #expect(type(of: replacement.makeSettingView()) == AnyView.self)
    }

    @Test("没有旧 Provider 时正常启动")
    func bootsWithoutExistingProvider() throws {
        let kernel = KernelCoreContainer()
        try PluginSettingView().onBoot(kernel: kernel)

        let replacement = try #require(kernel.resolveProvider((any SettingViewProviding).self))
        #expect(replacement.entries.isEmpty)
        #expect(replacement.selectedEntryID == nil)
    }

    @Test("插件替换默认设置 Provider 时保留项目详情分区并可继续追加")
    func preservesAndAcceptsProjectDetailSections() throws {
        let kernel = KernelCoreContainer()
        let settings = DefaultSettingViewProviding()
        settings.registerEntries([makeEntry(id: "appearance")])
        settings.addProjectDetailSections([makeSection(id: "legacy", order: 100)])
        try kernel.registerProvider((any SettingViewProviding).self, settings)

        try PluginSettingView().onBoot(kernel: kernel)

        let replacement = try #require(kernel.resolveProvider((any SettingViewProviding).self))
        #expect(replacement.projectDetailSections.map(\.id) == ["legacy"])

        replacement.addProjectDetailSections([makeSection(id: "added", order: 300)])
        #expect(replacement.projectDetailSections.map(\.id) == ["legacy", "added"])
    }

    @Test("onShutdown 清理 manager")
    func shutdownClearsManager() throws {
        let kernel = KernelCoreContainer()
        let plugin = PluginSettingView()
        try plugin.onBoot(kernel: kernel)
        try plugin.onShutdown(kernel: kernel)
        // shutdown 后 manager 置 nil，不抛错即可
    }

    @Test("插件元数据符合约定")
    func pluginMetadata() {
        let plugin = PluginSettingView()
        #expect(plugin.id == "com.coffic.kuzee.plugin.setting-view")
        #expect(plugin.order == 3)
        #expect(plugin.metadata.policy == .required)
        #expect(plugin.metadata.category == .core)
        #expect(!plugin.metadata.policy.isConfigurable)
    }

    @Test("宿主可注入自定义插件 id")
    func customIDIsApplied() {
        let plugin = PluginSettingView(id: "com.example.custom.plugin.setting-view")

        #expect(plugin.id == "com.example.custom.plugin.setting-view")
        #expect(plugin.metadata.id == plugin.id)
        #expect(PluginSettingView.defaultPluginID == "com.coffic.kuzee.plugin.setting-view")
    }
}

@Suite("SettingViewManager 观察者")
@MainActor
struct SettingViewManagerObserverTests {

    @Test("注册入口与切换选中项都会派发事件")
    func notifiesRegisteredObservers() throws {
        let manager = SettingViewManager()
        let recorder = SettingViewEventRecorder()
        let handle = manager.addSettingViewObserver { recorder.record($0) }
        defer { handle.cancel() }

        manager.registerEntries([makeEntry(id: "first"), makeEntry(id: "second")])
        manager.selectEntry(id: "second")

        #expect(recorder.entriesChangedCount == 1)
        #expect(recorder.selectedEntryIDs == ["first", "second"])
    }

    @Test("取消注册后不再派发事件")
    func cancelledObserverStopsReceivingEvents() {
        let manager = SettingViewManager()
        let recorder = SettingViewEventRecorder()
        let handle = manager.addSettingViewObserver { recorder.record($0) }

        handle.cancel()
        manager.registerEntries([makeEntry(id: "first")])

        #expect(recorder.entriesChangedCount == 0)
        #expect(recorder.selectedEntryIDs.isEmpty)
    }
}

@Suite("SettingViewManager 项目详情分区")
@MainActor
struct SettingViewManagerProjectSectionTests {

    @Test("分区按 order 排序并去重，移除后不再返回")
    func storesSortsAndRemovesProjectDetailSections() {
        let manager = SettingViewManager()
        let recorder = SettingViewEventRecorder()
        let handle = manager.addSettingViewObserver { recorder.record($0) }
        defer { handle.cancel() }

        manager.addProjectDetailSections([makeSection(id: "late", order: 300)])
        manager.addProjectDetailSections([makeSection(id: "early", order: 100), makeSection(id: "late", order: 300)])

        #expect(manager.projectDetailSections.map(\.id) == ["early", "late"])
        #expect(recorder.projectDetailSectionsChangedCount == 2)

        manager.removeProjectDetailSections(ids: ["late"])
        #expect(manager.projectDetailSections.map(\.id) == ["early"])
    }
}

@Suite("设置入口路由映射")
@MainActor
struct SettingEntryRouteMappingTests {

    @Test("常规宽度列表的选择绑定与行值同为 SettingEntryRoute")
    func regularSelectionBindingUsesEntryRoute() {
        let manager = SettingViewManager()
        manager.registerEntries([makeEntry(id: "first"), makeEntry(id: "second")])

        let binding = SettingEntryRouteMapping.selectionBinding(for: manager)
        #expect(binding.wrappedValue == SettingEntryRoute(entryID: "first"))

        binding.wrappedValue = SettingEntryRoute(entryID: "second")
        #expect(manager.selectedEntryID == "second")

        manager.selectEntry(id: "first")
        #expect(binding.wrappedValue == SettingEntryRoute(entryID: "first"))

        binding.wrappedValue = nil
        #expect(manager.selectedEntryID == nil)
    }

    @Test("紧凑导航栈跟随 Provider 选中项")
    func compactStackFollowsProviderSelection() {
        #expect(SettingEntryRouteMapping.stack(for: nil).isEmpty)
        #expect(SettingEntryRouteMapping.stack(for: "second") == [SettingEntryRoute(entryID: "second")])
    }
}

@Suite("设置文案本地化")
struct SettingsLocalizationTests {

    /// 三种繁体语言都必须能从资源包里取到「搜尋」。
    ///
    /// 断言的是 bundle 能否就某个语言给出译文，而不是译文被编译成了哪种文件形态
    /// ——`swift test` 的产物形态随构建后端变化，见 `BundleLocalizationProbe`。
    ///
    /// 这里不断言 `LumiPluginLocalization.string`：它按系统语言偏好解析，结果取决
    /// 于跑测试的机器，断言具体语言会变成「本机能过、CI 不能」。
    @Test("搜索提示在繁体中文下已本地化")
    func searchPromptIsLocalizedForTraditionalChinese() throws {
        for language in ["zh-Hant", "zh-HK", "zh-TW"] {
            let translated = try #require(
                BundleLocalizationProbe.string("Search", in: .module, locale: language),
                "\(language) 缺少「Search」的译文：资源包里既没有 \(language).lproj，也没有 Localizable.xcstrings"
            )
            #expect(translated == "搜尋", "\(language) 的搜索提示应译作「搜尋」，实际是「\(translated)」")
        }
    }
}
