import ProviderDocsView
import CisumProviderStorage
import LumiUI
import KernelCore
import ProviderPlugin
import KitAppEvents
import ProviderSettingView
import SwiftUI
import MagicKit

@MainActor
public final class SystemPlugin: AsyncSuperPlugin, SuperLog {
    public let id = "com.coffic.cisum.plugin.system"

    nonisolated static let verbose = false

    public static let shared = SystemPlugin()
    public let order = ResetPluginInfo.order
    public let iconName = ResetPluginInfo.iconName
    public let metadata = PluginMetadata(
        id: "com.coffic.cisum.plugin.system",
        name: ResetPluginInfo.title,
        version: "1.0.0",
        category: .system,
        stage: .stable,
        policy: .disabled,
        permissions: []
    )

    nonisolated(unsafe) private weak var kernel: KernelCoreContainer?


    @MainActor
    public func onRegister(kernel: KernelCoreContainer) throws {
        self.kernel = kernel
        if let docs = kernel.resolveProvider((any DocsViewProviding).self) {
            docs.addAbout(DocsEntry(id: self.id, name: metadata.name) { SystemPluginAboutView() })
            docs.addManual(DocsEntry(id: self.id, name: metadata.name) { SystemPluginManualView() })
        }
    }

    @MainActor
    public func onShutdownAsync(kernel: KernelCoreContainer) async throws {
        kernel.resolveProvider((any PluginContributionProviding).self)?.remove(owner: id)
        kernel.resolveProvider((any SettingViewProviding).self)?.removeEntries(ids: ["system"])
    }

    @MainActor
    public func onBootAsync(kernel: KernelCoreContainer) async throws {
        if let contrib = kernel.resolveProvider((any PluginContributionProviding).self) {
            if let entry = makeSettingEntry() { kernel.resolveProvider((any SettingViewProviding).self)?.addEntries([entry]) }
        }
    }

    @MainActor
    public func makeSettingEntry() -> SettingEntryItem? {
        return SettingEntryItem(
            id: "system",
            title: ResetPluginInfo.title,
            systemImage: "gearshape.2",
            order: ResetPluginInfo.order,
            detail: {
                SystemPluginSettingView(
                    resetSettings: { [weak self] in
                        guard let self else { throw ResetError.storageUnavailable }
                        try await MainActor.run {
                            try self.performStorageReset(kernel: self.kernel)
                        }
                    }
                )
            }
        )
    }

    /// 清除存储位置配置。
    ///
    /// 配置没被真的删掉时必须抛出：否则确认页会带着「已重置」关闭，
    /// 而旧配置仍在磁盘上，重启后依旧指向旧仓库。
    @MainActor
    func performStorageReset(kernel: KernelCoreContainer?) throws {
        guard let provider = kernel?.resolveProvider((any StorageProviding).self) else {
            throw ResetError.storageUnavailable
        }
        try provider.persistStorageLocation(nil)
    }
}

private struct SystemPluginSettingView: View {
    let resetSettings: ResetSettingsAction

    var body: some View {
        SystemSetting(
            appVersion: MagicApp.getVersion(),
            resetSettings: resetSettings
        )
    }
}