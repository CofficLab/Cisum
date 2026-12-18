#if os(macOS)
import Foundation
import MagicKit
import LumiUI
import OSLog
import ProviderAudioLibrary
import ProviderToast
import SwiftData
import SwiftUI
import CisumProviderStorage

@MainActor
public enum AudioCopyService {
    static var worker: CopyWorker?
    static var db: CopyDB?
    static var container: ModelContainer?
    /// 能力由入口经 `configure` 注入并由静态属性长期持有（视同组装层所有权）；
    /// 能力内部对 Provider 为惰性解析或 `weak`，静态持有不会延长 Provider 生命周期。
    static var library: (any AudioCopyLibraryCapability)?
    static var toast: (any AudioCopyToastCapability)?
    static var capacity: (any AudioCopyCapacityCapability)?
    static var purchase: (any AudioCopyPurchaseCapability)?
    static var storage: (any AudioCopyStorageCapability)?
    static var copyViewModel: CopyViewModel?
    static var copyObserver: CopyTaskObserver?

    /// 由插件入口注入能力（能力协议为插件内部类型，故本方法不对外）。
    static func configure(
        library: any AudioCopyLibraryCapability,
        toast: (any AudioCopyToastCapability)?,
        capacity: any AudioCopyCapacityCapability,
        purchase: any AudioCopyPurchaseCapability,
        storage: any AudioCopyStorageCapability
    ) {
        Self.library = library
        Self.toast = toast
        Self.capacity = capacity
        Self.purchase = purchase
        Self.storage = storage
        installCopyState()
    }

    static func installCopyState() {
        guard copyViewModel == nil else { return }
        let viewModel = CopyViewModel(toast: toast)
        let observer = CopyTaskObserver(viewModel: viewModel)
        copyViewModel = viewModel
        copyObserver = observer
    }

    public static func getStateView() -> AnyView {
        installCopyState()
        guard let viewModel = copyViewModel else {
            return AnyView(CopyStateView(viewModel: CopyViewModel()))
        }
        return AnyView(CopyStateView(viewModel: viewModel))
    }

    public static func getRootView<Content>(@ViewBuilder content: () -> Content) -> AnyView where Content: View {
        AnyView(CopyRootView { content() })
    }

    private enum ContainerOpenOutcome: Sendable {
        case opened(ModelContainer)
        case failed(String)
    }

    private static var containerOpenTask: (id: UUID, task: Task<ContainerOpenOutcome, Never>)?

    static func getWorker() async -> CopyWorker? {
        if let worker {
            return worker
        }

        guard let db = await getDB() else {
            return nil
        }

        if let worker {
            return worker
        }
        let created = CopyWorker(db: db, reason: "AudioCopyService")
        worker = created
        return created
    }

    static func getDB() async -> CopyDB? {
        if let db {
            return db
        }

        guard let container = await getContainer() else {
            return nil
        }

        if let db {
            return db
        }
        let created = CopyDB(container, reason: "AudioCopyService", verbose: false)
        Self.db = created
        return created
    }

    /// 打开复制任务数据库容器。
    ///
    /// 目录迁移与 SwiftData 容器构造是同步文件 I/O 与解码，留在主线程会在
    /// 首次打开复制场景或拖放时卡住 UI；因此放到后台执行，并发调用共享
    /// 同一个在途任务，失败不缓存以便下次重试。
    static func getContainer() async -> ModelContainer? {
        if let container {
            return container
        }

        let taskID: UUID
        let task: Task<ContainerOpenOutcome, Never>
        if let pending = containerOpenTask {
            taskID = pending.id
            task = pending.task
        } else {
            let pluginDirectory = storage?.pluginDataDirectoryPath()
            let dataRoot = MagicApp.getAppSpecificSupportDirectory()
                .appendingPathComponent(DataRootDirectoryNaming.directoryName(), isDirectory: true)
            taskID = UUID()
            task = Task.detached(priority: .userInitiated) {
                Self.openContainer(pluginDirectory: pluginDirectory, dataRoot: dataRoot)
            }
            containerOpenTask = (id: taskID, task: task)
        }

        let outcome = await task.value
        if containerOpenTask?.id == taskID {
            containerOpenTask = nil
        }

        switch outcome {
        case let .opened(openedContainer):
            if let container {
                return container
            }
            Self.container = openedContainer
            return openedContainer
        case let .failed(description):
            os_log(.error, "🍁 AudioCopyService: 复制数据库打开失败: \(description)")
            return nil
        }
    }

    private nonisolated static func openContainer(
        pluginDirectory: URL?,
        dataRoot: URL
    ) -> ContainerOpenOutcome {
        do {
            let url = try createDatabaseFile(
                name: "copy_db",
                pluginDirectory: pluginDirectory,
                dataRoot: dataRoot
            )
            let schema = Schema(versionedSchema: CopyTaskSchemaV1.self)
            let modelConfiguration = ModelConfiguration(
                schema: schema,
                url: url,
                allowsSave: true,
                cloudKitDatabase: .none
            )
            let container = try ModelContainer(
                for: schema,
                migrationPlan: CopyTaskMigrationPlan.self,
                configurations: [modelConfiguration]
            )
            return .opened(container)
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    /// 仓库是否已被当前用户的容量上限挡住。
    ///
    /// 判定经**容量闸门**（`AudioCapacityProviding`）完成：额度规则只在
    /// 数据层存在一处，各写入入口不再各自重算——否则漏掉一个入口就成了
    /// 绕过路径。
    static func isOutOfLimit() async -> Bool {
        let admission = await admission(requestedCount: 1)
        return admission.didReject
    }

    /// 本次请求实际能放行几个文件。
    static func allowedTaskCount(requestedTaskCount: Int) async -> Int {
        let admission = await admission(requestedCount: requestedTaskCount)
        return admission.allowedCount(requestedCount: requestedTaskCount)
    }

    /// 向闸门请求准入判定。
    ///
    /// `reservedCount` 传入**进行中的复制任务数**：复制是异步的，未落盘的
    /// 任务已经占了位。不计入它们，连续两次拖放都会读到同一个仓库计数，
    /// 从而双双放行、最终超限。
    static func admission(requestedCount: Int) async -> AudioCapacityAdmission {
        guard let capacity else {
            return .admitted
        }
        let pendingCount = await pendingCopyTaskCount()
        return await capacity.admit(requestedCount: requestedCount, reservedCount: pendingCount)
    }

    /// 撞限后呈现购买面板（可点击的付费入口）。
    static func presentPurchase() {
        purchase?.presentPurchase()
    }

    /// 当前订阅档位的显示名（经容量能力读取，不直接依赖商店服务）。
    static var tierDisplayName: String {
        capacity?.tierDisplayName ?? String(localized: "Free version", bundle: .module)
    }

    static func getAudioDisk() -> URL? {
        library?.audioDisk
    }

    private static func pendingCopyTaskCount() async -> Int {
        guard let db = await getDB() else {
            return 0
        }

        let tasks = await db.allCopyTaskDTOs()
        return tasks.filter(\.error.isEmpty).count
    }

    private nonisolated static func createDatabaseFile(
        name: String,
        pluginDirectory: URL?,
        dataRoot: URL
    ) throws -> URL {
        // 优先使用插件专属数据目录（对齐 Lumi 规范）
        if let pluginDirectory {
            // 迁移旧目录（copy_db → CopyPlugin → 当前 id）。
            // 必须在目录被创建之前迁移，否则迁移目标已经存在、永远不执行。
            migrateLegacyDirectoryIfNeeded(pluginDirectory: pluginDirectory, dataRoot: dataRoot)
            let url = pluginDirectory.appendingPathComponent("\(name).db", isDirectory: false)
            try FileManager.default.createDirectory(
                at: pluginDirectory,
                withIntermediateDirectories: true
            )
            return url
        }

        // 回退：使用旧版路径（如果 storage 能力未注入）
        //
        // 数据根目录名复用共享命名规则 `DataRootDirectoryNaming`，
        // 不在本插件内另抄一份 `db_debug_v<N>`——改版本号策略时必然漏改，
        // 漏改的后果是复制任务数据被写进另一个目录，用户看不到历史任务。
        let url = dataRoot
            .appendingPathComponent(name, isDirectory: true)
            .appendingPathComponent("\(name).db")

        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )

        return url
    }

    /// 迁移旧目录到新目录（如果需要）。
    ///
    /// 旧版本使用 `<databaseRoot>/copy_db/` 目录，
    /// 新版本改用 `pluginDataDirectory(for: "CopyPlugin")` 目录。
    /// 此方法在首次启动时迁移旧数据，确保用户的复制任务数据不丢失。
    private nonisolated static func migrateLegacyDirectoryIfNeeded(
        pluginDirectory: URL,
        dataRoot: URL
    ) {
        for legacyName in PluginDataDirectoryHistory.legacyDirectoryNames(for: AudioCopyStorageCapabilityAdapter.pluginID) {
            let legacyDirectory = dataRoot.appendingPathComponent(legacyName, isDirectory: true)
            if PluginDataDirectoryMigration.migrate(from: legacyDirectory, to: pluginDirectory) {
                return
            }
        }
    }
}
#endif
