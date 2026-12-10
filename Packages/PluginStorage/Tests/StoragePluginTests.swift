import CisumProviderStorage
import CloudKit
import Testing
@testable import PluginStorage
import Foundation
import Combine
import KernelCore
import MagicKit
import ProviderPlugin
import ProviderStorage

@Test func storagePluginInfoIsExposed() {
    #expect(StoragePluginInfo.titleKey == "Storage Settings")
    #expect(StorageLocation.local.rawValue == "local")
}

@MainActor
@Test func storageProviderPersistsLocationToItsOwnDataDirectory() {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let provider = StorageProvider(databaseRoot: root)
    #expect(provider.currentStorageLocation == nil)

    provider.setStorageLocation(.local)

    #expect(provider.currentStorageLocation == .local)

    // 配置必须落盘在插件自己的数据目录里，而不是偏好域。
    let file = root
        .appendingPathComponent(StoragePlugin.pluginID, isDirectory: true)
        .appendingPathComponent("storage-location.json", isDirectory: false)
    #expect(FileManager.default.fileExists(atPath: file.path))

    let text = try? String(contentsOf: file, encoding: .utf8)
    #expect(text?.contains("local") == true, "配置文件必须是可读的 JSON，实际 \(text ?? "nil")")

    // 偏好域里不得留下任何痕迹。
    #expect(UserDefaults.standard.string(forKey: "StorageLocation") == nil)
}

@MainActor
@Test func legacyUserDefaultsLocationSeedsConfigurationOnce() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    let suiteName = "cisum.legacy.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer {
        defaults.removePersistentDomain(forName: suiteName)
        try? FileManager.default.removeItem(at: root)
    }

    defaults.set(StorageLocation.icloud.rawValue, forKey: StorageLocationStore.legacyUserDefaultsKey)
    let store = StorageLocationStore(
        databaseRoot: root,
        pluginID: StoragePlugin.pluginID,
        userDefaults: defaults
    )

    // 3.x 选过的位置必须被接住并落盘，否则升级后引导重来、首页是空库。
    #expect(store.load() == .icloud)
    #expect(FileManager.default.fileExists(atPath: store.fileURL.path))
    #expect(defaults.string(forKey: StorageLocationStore.legacyUserDefaultsKey) == nil)
    #expect(store.load() == .icloud)
}

@MainActor
@Test func persistedConfigurationWinsOverLegacyUserDefaultsKey() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    let suiteName = "cisum.legacy.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer {
        defaults.removePersistentDomain(forName: suiteName)
        try? FileManager.default.removeItem(at: root)
    }

    let store = StorageLocationStore(
        databaseRoot: root,
        pluginID: StoragePlugin.pluginID,
        userDefaults: defaults
    )
    try store.save(.local)
    defaults.set(StorageLocation.icloud.rawValue, forKey: StorageLocationStore.legacyUserDefaultsKey)

    #expect(store.load() == .local)
}

@MainActor
@Test func invalidLegacyLocationIsDiscardedInsteadOfSeeded() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    let suiteName = "cisum.legacy.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer {
        defaults.removePersistentDomain(forName: suiteName)
        try? FileManager.default.removeItem(at: root)
    }

    defaults.set("somewhere-else", forKey: StorageLocationStore.legacyUserDefaultsKey)
    let store = StorageLocationStore(
        databaseRoot: root,
        pluginID: StoragePlugin.pluginID,
        userDefaults: defaults
    )

    #expect(store.load() == nil)
    #expect(!FileManager.default.fileExists(atPath: store.fileURL.path))
    #expect(defaults.string(forKey: StorageLocationStore.legacyUserDefaultsKey) == nil)
}

@MainActor
@Test func storageLocationSurvivesProviderRecreation() {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let first = StorageProvider(databaseRoot: root)
    first.setStorageLocation(.local)

    // 新实例必须从磁盘读到同一个位置。
    let second = StorageProvider(databaseRoot: root)
    #expect(second.currentStorageLocation == .local)
}

@MainActor
@Test func storageProviderExposesLumiContractOverTheSameRoot() {
    let provider = StorageProvider(migratesLegacyRoots: false)
    let shared = provider as any ProviderStorage.StorageProviding

    #expect(shared.dataRootDirectory == provider.databaseRoot)

    let pluginID = "SharedContractPlugin"
    #expect(shared.pluginDataDirectory(for: pluginID) == provider.pluginDataDirectory(for: pluginID))

    let core = shared.coreDataDirectory()
    #expect(core == provider.databaseRoot.appendingPathComponent("Core", isDirectory: true))

    var isDirectory: ObjCBool = false
    #expect(FileManager.default.fileExists(atPath: core.path, isDirectory: &isDirectory))
    #expect(isDirectory.boolValue)
}

@MainActor
@Test func storagePluginRegistersOneInstanceUnderBothContracts() async throws {
    let plugin = StoragePlugin()
    let kernel = KernelCoreContainer()

    try await plugin.onBootAsync(kernel: kernel)

    let cisum = kernel.resolveProvider((any CisumProviderStorage.StorageProviding).self)
    let lumi = kernel.resolveProvider((any ProviderStorage.StorageProviding).self)

    #expect(cisum != nil)
    #expect(lumi != nil)
    #expect((cisum as AnyObject?) === (lumi as AnyObject?))

    try await plugin.onShutdownAsync(kernel: kernel)
}

@Test func fileItemReportsDirectoryReadFailures() {
    let missingDirectory = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    let item = FileItem(url: missingDirectory, level: 0, isExpanded: true)

    #expect(throws: Error.self) {
        _ = try item.children()
    }
}

@Test func fileListOnlyAppliesLatestVisibleItemsUpdate() {
    #expect(FileListUpdatePolicy.shouldApplyResult(
        currentGeneration: 2,
        resultGeneration: 2
    ))
    #expect(!FileListUpdatePolicy.shouldApplyResult(
        currentGeneration: 2,
        resultGeneration: 1
    ))
}

@Test func fileListRefreshesDirectoryCacheWhenExpandedAgain() {
    let folder = URL(fileURLWithPath: "/tmp/cisum-storage-file-list", isDirectory: true)
    let child = folder.appendingPathComponent("old.mp3")
    let cachedItems = [
        folder: [
            FileItem(url: child, level: 1, isExpanded: false)
        ]
    ]

    #expect(FileListView.cacheAfterExpansionChange(
        isExpanded: true,
        itemURL: folder,
        currentCache: cachedItems
    )[folder] == nil)

    #expect(FileListView.cacheAfterExpansionChange(
        isExpanded: false,
        itemURL: folder,
        currentCache: cachedItems
    )[folder] == cachedItems[folder])
}

@Test func fileListRootStateTracksChangedRepositoryURL() {
    let firstRoot = URL(fileURLWithPath: "/tmp/cisum-storage-file-list/first", isDirectory: true)
    let secondRoot = URL(fileURLWithPath: "/tmp/cisum-storage-file-list/second", isDirectory: true)

    let collapsed = FileListView.initialState(rootURL: firstRoot, expandByDefault: false)
    let expanded = FileListView.initialState(rootURL: secondRoot, expandByDefault: true)

    #expect(collapsed.visibleItems.map(\.url) == [firstRoot])
    #expect(collapsed.expandedItems.isEmpty)
    #expect(expanded.visibleItems.map(\.url) == [secondRoot])
    #expect(expanded.expandedItems.contains(FileItem(url: secondRoot, level: 0, isExpanded: true)))
    #expect(!expanded.expandedItems.contains(FileItem(url: firstRoot, level: 0, isExpanded: true)))
}

@Test func fileExpandButtonAccessibilityLabelMatchesState() {
    #expect(FileExpandButtonAccessibilityPolicy.label(isExpanded: false) == "Expand folder")
    #expect(FileExpandButtonAccessibilityPolicy.label(isExpanded: true) == "Collapse folder")
}

@Test func fileInfoCellsOnlyApplyCurrentURLResults() {
    let first = URL(fileURLWithPath: "/tmp/cisum-storage-file-info/first")
    let second = URL(fileURLWithPath: "/tmp/cisum-storage-file-info/second")

    #expect(FileInfoCellLoadPolicy.shouldApplyResult(currentURL: first, requestedURL: first))
    #expect(!FileInfoCellLoadPolicy.shouldApplyResult(currentURL: second, requestedURL: first))
}

@Test func fileInfoCellsApplySymlinkedCurrentURLResults() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    let realFile = root.appendingPathComponent("real.mp3")
    let linkedFile = root.appendingPathComponent("linked.mp3")
    defer {
        try? FileManager.default.removeItem(at: root)
    }

    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    try Data("audio".utf8).write(to: realFile)
    try FileManager.default.createSymbolicLink(at: linkedFile, withDestinationURL: realFile)

    #expect(FileInfoCellLoadPolicy.shouldApplyResult(
        currentURL: realFile,
        requestedURL: linkedFile
    ))
}

@Test func fileInfoCellsDoNotApplyResultsAcrossDistinctDanglingSymlinks() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    let missingFile = root.appendingPathComponent("missing.mp3")
    let firstLink = root.appendingPathComponent("first.mp3")
    let secondLink = root.appendingPathComponent("second.mp3")
    defer {
        try? FileManager.default.removeItem(at: root)
    }

    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(at: firstLink, withDestinationURL: missingFile)
    try FileManager.default.createSymbolicLink(at: secondLink, withDestinationURL: missingFile)

    #expect(!FileInfoCellLoadPolicy.shouldApplyResult(
        currentURL: secondLink,
        requestedURL: firstLink
    ))
}

@Test func fileSizeReadPolicyReadsFoundationNumberAttributes() {
    #expect(FileSizeReadPolicy.fileSize(from: [.size: NSNumber(value: 1234)]) == 1234)
    #expect(FileSizeReadPolicy.fileSize(from: [.size: Int64(5678)]) == 5678)
    #expect(FileSizeReadPolicy.fileSize(from: [:]) == 0)
}

@Test func fileSizeReadPolicyNormalizesNegativeAttributes() {
    #expect(FileSizeReadPolicy.fileSize(from: [.size: NSNumber(value: -1234)]) == 0)
    #expect(FileSizeReadPolicy.fileSize(from: [.size: Int64(-5678)]) == 0)
    #expect(FileSizeReadPolicy.normalizedFileSize(-1) == 0)
}

@Test func fileSizeCalculationStreamsDirectoryFiles() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    let nested = root.appendingPathComponent("nested", isDirectory: true)
    defer {
        try? FileManager.default.removeItem(at: root)
    }

    try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
    try Data(repeating: 1, count: 10).write(to: root.appendingPathComponent("first.bin"))
    try Data(repeating: 2, count: 15).write(to: nested.appendingPathComponent("second.bin"))
    try Data(repeating: 3, count: 50).write(to: root.appendingPathComponent(".hidden"))

    #expect(FileSizeCalculationPolicy.size(for: root) == 25)
}

@Test func fileSizeCalculationReadsSingleFileSize() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    let file = root.appendingPathComponent("track.mp3")
    defer {
        try? FileManager.default.removeItem(at: root)
    }

    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    try Data(repeating: 1, count: 12).write(to: file)

    #expect(FileSizeCalculationPolicy.size(for: file) == 12)
}

@Test func fileStatusReportsMissingLocalFiles() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    let existingFile = root.appendingPathComponent("track.mp3")
    let missingFile = root.appendingPathComponent("missing.mp3")
    let danglingLink = root.appendingPathComponent("dangling.mp3")
    defer {
        try? FileManager.default.removeItem(at: root)
    }

    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    try Data("audio".utf8).write(to: existingFile)
    try FileManager.default.createSymbolicLink(
        at: danglingLink,
        withDestinationURL: root.appendingPathComponent("deleted-target.mp3")
    )

    #expect(FileStatusColumnView.resolveStatus(for: existingFile, verbose: false).status == "Local File")
    #expect(FileStatusColumnView.resolveStatus(for: missingFile, verbose: false).status == "Missing")
    #expect(FileStatusColumnView.resolveStatus(for: danglingLink, verbose: false).status == "Local File")
}

@Test func fileStatusDownloadPercentTextIsClamped() {
    #expect(FileStatus.DownloadStatus.percentText(for: .nan) == "0%")
    #expect(FileStatus.DownloadStatus.percentText(for: -.infinity) == "0%")
    #expect(FileStatus.DownloadStatus.percentText(for: -0.3) == "0%")
    #expect(FileStatus.DownloadStatus.percentText(for: 0.42) == "42%")
    #expect(FileStatus.DownloadStatus.percentText(for: 1.4) == "100%")
    #expect(FileStatus.DownloadStatus.downloading(progress: 1.4).description == "Downloading 100%")
}

@Test func fileStatusDirectoryScanIgnoresLocalDirectoriesAndHiddenFiles() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    let nested = root.appendingPathComponent("nested", isDirectory: true)
    defer {
        try? FileManager.default.removeItem(at: root)
    }

    try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
    try Data("audio".utf8).write(to: root.appendingPathComponent("track.mp3"))
    try Data("hidden".utf8).write(to: root.appendingPathComponent(".hidden"))
    try Data("audio".utf8).write(to: nested.appendingPathComponent("nested.mp3"))

    #expect(FileStatusDirectoryScanPolicy.cloudDownloadStats(in: root).downloaded == 0)
    #expect(FileStatusDirectoryScanPolicy.cloudDownloadStats(in: root).notDownloaded == 0)
    #expect(FileStatusColumnView.resolveStatus(for: root, verbose: false).status == "Local Folder")
}

@Test func repositoryInfoOnlyOpensExistingLocalPaths() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    let missingRoot = root.appendingPathComponent("missing", isDirectory: true)
    defer {
        try? FileManager.default.removeItem(at: root)
    }

    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)

    #expect(RepositoryInfoActionPolicy.canOpenInFinder(root))
    #expect(!RepositoryInfoActionPolicy.canOpenInFinder(missingRoot))
    #expect(!RepositoryInfoActionPolicy.canOpenInFinder(nil))
    #expect(!RepositoryInfoActionPolicy.canOpenInFinder(URL(string: "https://example.com")!))
}

/// 「在文件管理器中打开」入口必须随平台能力收敛。
///
/// iOS 上打开应用沙盒目录**必然失败**（容器目录没有暴露给「文件」App），
/// 因此入口必须整条隐藏——留着按钮点了没反应，比没有按钮更糟。
///
/// 这里用注入的 `supportsFileManager` 参数覆盖两种平台，
/// 使同一条断言在 macOS 与 iOS 上都能跑到（测试进程的平台由 CI 决定，
/// 断言本身必须与平台无关）。
@Test func repositoryInfoOpenEntryFollowsPlatformCapability() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer {
        try? FileManager.default.removeItem(at: root)
    }
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)

    // 平台支持时，存在的本地目录提供入口。
    #expect(RepositoryInfoActionPolicy.shouldOfferOpenEntry(root, supportsFileManager: true))
    // 平台不支持时，一律不提供——即使目录确实存在。
    #expect(!RepositoryInfoActionPolicy.shouldOfferOpenEntry(root, supportsFileManager: false))
    // 平台支持但目录不存在 / 不是本地路径 / 为 nil 时，同样不提供。
    #expect(!RepositoryInfoActionPolicy.shouldOfferOpenEntry(nil, supportsFileManager: true))
    #expect(!RepositoryInfoActionPolicy.shouldOfferOpenEntry(
        URL(string: "https://example.com")!,
        supportsFileManager: true
    ))
}

/// 存储设置页的「打开当前的仓库」入口同样受平台能力约束。
///
/// 这一行在 iOS 上**仍然保留**（它同时展示仓库路径，路径信息对用户有价值），
/// 但必须**不带点击动作**——否则用户点了毫无反应。
@Test func storageSettingOpenRepositoryEntryFollowsPlatformCapability() {
    #expect(StorageSettingView.supportsFileManagerEntry == URLOpenActionPolicy.shouldOfferFileManagerEntry)

    // 当前构建平台的判定必须与全局真源一致，避免出现「某处漏判」。
    #if os(macOS)
    #expect(StorageSettingView.supportsFileManagerEntry)
    #else
    #expect(!StorageSettingView.supportsFileManagerEntry)
    #endif
}

@Test func directStorageSwitchUsesAccurateCompletionMessage() {
    #expect(MigrationProgressView.completionMessageKey(shouldMigrate: true) == "Migration completed")
    #expect(MigrationProgressView.completionMessageKey(shouldMigrate: false) == "Switched to new location. Your existing files are still stored in the previous location.")
    #expect(MigrationProgressView.completionMessage(shouldMigrate: true).isEmpty == false)
    #expect(MigrationProgressView.completionMessage(shouldMigrate: false).isEmpty == false)
}

@Test func migrationWarningTextUsesEnglishResourceKeys() {
    #expect(MigrationProgressView.migrationWarningTitleKey == "Important:")
    #expect(MigrationProgressView.migrationWarningICloudKey.hasPrefix("• If source data is in iCloud"))
    #expect(MigrationProgressView.migrationWarningDoNotCloseKey.hasPrefix("• Do not close the app"))
    #expect(MigrationProgressView.migrationWarningMigrateKey == "• Migrate Data: Move existing data to the new location")
    #expect(MigrationProgressView.migrationWarningUseDirectlyKey == "• Use Directly: Use the new location and leave existing data at the current location")
    #expect(MigrationProgressView.migrationWarningCancelKey == "• Cancel: Keep the original location unchanged")
}

@Test func dataPreservingActionIsPrimaryWhenExistingDataCanMigrate() {
    #expect(MigrationProgressView.usesDataPreservingPrimary(canMigrateExistingData: true))
    #expect(!MigrationProgressView.usesDataPreservingPrimary(canMigrateExistingData: false))
    #expect(MigrationProgressView.useDirectlyConsequenceKey.contains("won't appear in the library"))
}

@Test func migrationErrorAlertUsesEnglishRecoveryGuidance() {
    let message = MigrationProgressView.errorAlertMessage(
        errorMessage: "Permission denied",
        migrationCancelled: false
    )

    #expect(message.contains("Permission denied"))
    #expect(message.contains("No setting changes were saved: the app still uses the original storage location."))
    #expect(message.contains("Recommended next steps:"))
    #expect(message.contains("Retry the migration"))
    #expect(!message.contains("Some files may already have been migrated"))
}

@Test func failedMigrationGuidanceConfirmsSettingWasNotChanged() {
    let message = MigrationProgressView.errorAlertMessage(
        errorMessage: "Disk is full",
        migrationCancelled: false
    )

    #expect(message.hasPrefix("Disk is full"))
    #expect(message.contains("1. Check permissions and available space"))
    #expect(message.contains("3. Retry the migration after resolving the issue."))
    #expect(!message.contains("returned to the original location."))
}

@Test func migrationErrorAlertIncludesCancellationRecoveryNote() {
    let message = MigrationProgressView.errorAlertMessage(
        errorMessage: "Cancelled",
        migrationCancelled: true
    )

    #expect(message.contains("Any files that were moved have been returned to the original location."))
}

@Test func migrationErrorAlertFallsBackForBlankErrors() {
    let message = MigrationProgressView.errorAlertMessage(
        errorMessage: "  ",
        migrationCancelled: false
    )

    #expect(message.hasPrefix("Unknown error"))
}

@Test func storageSettingsClearsDisplayedSelectionAfterReset() {
    #expect(StorageSettingView.targetLocationAfterStorageUpdate(
        currentTarget: .icloud,
        storageLocation: .local
    ) == .local)
    #expect(StorageSettingView.targetLocationAfterStorageUpdate(
        currentTarget: .icloud,
        storageLocation: nil
    ) == .icloud)
    #expect(!StorageSettingView.hasSelectionChanges(
        targetLocation: .icloud,
        storageLocation: nil
    ))
    #expect(StorageSettingView.hasSelectionChanges(
        targetLocation: .icloud,
        storageLocation: .local
    ))
    #expect(!StorageSettingView.hasSelectionChanges(
        targetLocation: .local,
        storageLocation: .local
    ))
}

@Test func storageSettingsSyncsTargetAfterExternalLocationChange() {
    let changed = StorageSettingView.stateAfterStorageUpdate(
        currentTarget: .icloud,
        storageLocation: .local
    )
    #expect(changed.targetLocation == .local)
    #expect(!changed.hasChanges)

    let reset = StorageSettingView.stateAfterStorageUpdate(
        currentTarget: .icloud,
        storageLocation: nil
    )
    #expect(reset.targetLocation == .icloud)
    #expect(!reset.hasChanges)
}

@Test func migrationProgressOnlyAppliesCurrentGenerationUpdates() {
    #expect(MigrationProgressView.shouldApplyMigrationUpdate(
        currentGeneration: 2,
        updateGeneration: 2
    ))
    #expect(!MigrationProgressView.shouldApplyMigrationUpdate(
        currentGeneration: 3,
        updateGeneration: 2
    ))
}

@Test func migrationProgressNormalizesInvalidValues() {
    #expect(MigrationProgressView.normalizedMigrationProgress(.nan) == 0)
    #expect(MigrationProgressView.normalizedMigrationProgress(.infinity) == 0)
    #expect(MigrationProgressView.normalizedMigrationProgress(-0.2) == 0)
    #expect(MigrationProgressView.normalizedMigrationProgress(0.4) == 0.4)
    #expect(MigrationProgressView.normalizedMigrationProgress(1.4) == 1)
}

@Test func migrationStatusUpdatePreservesDownloadStateOnFailure() {
    let files = [
        FileStatus(name: "track.mp3", status: .processing, downloadStatus: .downloading(progress: 0.4))
    ]

    let updated = MigrationProgressView.processedFilesAfterStatusUpdate(
        files,
        fileName: "track.mp3",
        sourceURL: nil,
        error: "failed"
    )

    #expect(updated.count == 1)
    #expect(updated[0].status == .failed("failed"))
    #expect(updated[0].downloadStatus == .downloading(progress: 0.4))
}

@Test func migrationStatusUpdateCompletesOnlyAfterSourceFileLeaves() {
    let source = URL(fileURLWithPath: "/tmp/cisum-storage-source", isDirectory: true)
    let files = [
        FileStatus(name: "track.mp3", status: .pending, downloadStatus: .downloaded)
    ]

    let processing = MigrationProgressView.processedFilesAfterStatusUpdate(
        files,
        fileName: "track.mp3",
        sourceURL: source,
        fileExists: { $0.hasSuffix("/track.mp3") }
    )
    #expect(processing[0].status == .processing)
    #expect(processing[0].downloadStatus == .downloaded)

    let completed = MigrationProgressView.processedFilesAfterStatusUpdate(
        files,
        fileName: "track.mp3",
        sourceURL: source,
        fileExists: { _ in false }
    )
    #expect(completed[0].status == .completed)
    #expect(completed[0].downloadStatus == .local)
}

@Test func migrationStatusUpdateIgnoresUnknownFiles() {
    let files = [
        FileStatus(name: "track.mp3", status: .pending, downloadStatus: .local)
    ]

    let statusUpdated = MigrationProgressView.processedFilesAfterStatusUpdate(
        files,
        fileName: "missing.mp3",
        sourceURL: nil
    )
    let downloadUpdated = MigrationProgressView.processedFilesAfterDownloadStatusUpdate(
        files,
        fileName: "missing.mp3",
        downloadStatus: .downloaded
    )

    #expect(statusUpdated[0].name == "track.mp3")
    #expect(statusUpdated[0].status == .pending)
    #expect(statusUpdated[0].downloadStatus == .local)
    #expect(downloadUpdated[0].status == .pending)
    #expect(downloadUpdated[0].downloadStatus == .local)
}

@Test func migrationSheetOnlyDisablesDismissWhileRunning() {
    #expect(!MigrationProgressView.shouldDisableInteractiveDismiss(
        showConfirmation: true,
        migrationCompleted: false,
        migrationCancelled: false,
        errorMessage: nil
    ))
    #expect(MigrationProgressView.shouldDisableInteractiveDismiss(
        showConfirmation: false,
        migrationCompleted: false,
        migrationCancelled: false,
        errorMessage: nil
    ))
    #expect(!MigrationProgressView.shouldDisableInteractiveDismiss(
        showConfirmation: false,
        migrationCompleted: true,
        migrationCancelled: false,
        errorMessage: nil
    ))
    #expect(!MigrationProgressView.shouldDisableInteractiveDismiss(
        showConfirmation: false,
        migrationCompleted: false,
        migrationCancelled: true,
        errorMessage: nil
    ))
    #expect(!MigrationProgressView.shouldDisableInteractiveDismiss(
        showConfirmation: false,
        migrationCompleted: false,
        migrationCancelled: false,
        errorMessage: "failed"
    ))
}

@Test func missingSourceStorageDoesNotAttemptMigration() {
    let target = URL(fileURLWithPath: "/tmp/cisum-storage-target", isDirectory: true)

    #expect(!MigrationProgressView.shouldPerformMigration(
        sourceURL: nil,
        targetURL: target,
        requestedMigration: true
    ))
    #expect(!MigrationProgressView.shouldPerformMigration(
        sourceURL: target,
        targetURL: nil,
        requestedMigration: true
    ))
    #expect(!MigrationProgressView.shouldPerformMigration(
        sourceURL: target,
        targetURL: target,
        requestedMigration: false
    ))
    #expect(MigrationProgressView.shouldPerformMigration(
        sourceURL: target,
        targetURL: target,
        requestedMigration: true
    ))
}

@Test func migrationActionRequiresExistingSourceStorage() {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    let source = root.appendingPathComponent("source", isDirectory: true)
    let missingSource = root.appendingPathComponent("missing", isDirectory: true)
    defer {
        try? FileManager.default.removeItem(at: root)
    }
    try? FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)

    #expect(MigrationProgressView.canMigrateExistingData(
        sourceLocation: .local,
        sourceURL: source
    ))
    #expect(!MigrationProgressView.canMigrateExistingData(
        sourceLocation: .local,
        sourceURL: missingSource
    ))
    #expect(!MigrationProgressView.canMigrateExistingData(
        sourceLocation: nil,
        sourceURL: source
    ))
    #expect(!MigrationProgressView.canMigrateExistingData(
        sourceLocation: .local,
        sourceURL: nil
    ))
}

@Test func migrationUsesDisplayedSourceAndTargetRoots() throws {
    let displayedSource = URL(fileURLWithPath: "/tmp/cisum-storage-displayed-source", isDirectory: true)
    let displayedTarget = URL(fileURLWithPath: "/tmp/cisum-storage-displayed-target", isDirectory: true)

    let roots = try MigrationProgressView.migrationRoots(
        sourceURL: displayedSource,
        targetURL: displayedTarget,
        requestedMigration: true
    )

    #expect(roots?.source == displayedSource)
    #expect(roots?.target == displayedTarget)
    #expect(try MigrationProgressView.migrationRoots(
        sourceURL: displayedSource,
        targetURL: displayedTarget,
        requestedMigration: false
    ) == nil)
}

@Test func migrationRootResolutionReportsMissingDisplayedRoots() {
    let target = URL(fileURLWithPath: "/tmp/cisum-storage-target", isDirectory: true)

    #expect(throws: MigrationError.self) {
        try MigrationProgressView.migrationRoots(
            sourceURL: nil,
            targetURL: target,
            requestedMigration: true
        )
    }

    #expect(throws: MigrationError.self) {
        try MigrationProgressView.migrationRoots(
            sourceURL: target,
            targetURL: nil,
            requestedMigration: true
        )
    }

    #expect(throws: MigrationError.self) {
        try MigrationProgressView.migrationRoots(
            sourceURL: target,
            targetURL: nil,
            requestedMigration: false
        )
    }
}

@Test func migrationPreviewSkipsDSStoreLikeMigrationManager() throws {
    let source = URL(fileURLWithPath: "/tmp/cisum-storage-source", isDirectory: true)

    let fileNames = try MigrationProgressView.migratableSourceFileNames(
        in: source,
        contentsOfDirectory: { _ in
            ["track.mp3", ".DS_Store", "album"]
        }
    )

    #expect(fileNames == ["album", "track.mp3"])
}

@Test func migrationMovesContentsButKeepsSourceRoot() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    let source = root.appendingPathComponent("source", isDirectory: true)
    let target = root.appendingPathComponent("target", isDirectory: true)
    defer {
        try? FileManager.default.removeItem(at: root)
    }

    try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
    try Data("audio".utf8).write(to: source.appendingPathComponent("track.mp3"))

    let manager = MigrationManager(journalDirectory: root.appendingPathComponent("MigrationJournal", isDirectory: true))
    try manager.migrate(
        from: source,
        to: target,
        progressCallback: nil,
        downloadProgressCallback: nil,
        verbose: false
    )

    #expect(FileManager.default.fileExists(atPath: source.path))
    #expect(FileManager.default.fileExists(atPath: target.appendingPathComponent("track.mp3").path))
    #expect(!FileManager.default.fileExists(atPath: source.appendingPathComponent("track.mp3").path))
}

@Test func migrationRejectsTargetInsideSourceRootBeforeMovingFiles() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    let source = root.appendingPathComponent("source", isDirectory: true)
    let target = source.appendingPathComponent("target", isDirectory: true)
    defer {
        try? FileManager.default.removeItem(at: root)
    }

    try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
    try Data("audio".utf8).write(to: source.appendingPathComponent("track.mp3"))

    let manager = MigrationManager(journalDirectory: root.appendingPathComponent("MigrationJournal", isDirectory: true))

    #expect(MigrationManager.isTargetNestedInSource(sourceRoot: source, targetRoot: target))
    #expect(!MigrationManager.isTargetNestedInSource(sourceRoot: source, targetRoot: source))
    #expect(throws: MigrationError.self) {
        try manager.migrate(
            from: source,
            to: target,
            progressCallback: nil,
            downloadProgressCallback: nil,
            verbose: false
        )
    }

    #expect(FileManager.default.fileExists(atPath: source.appendingPathComponent("track.mp3").path))
    #expect(!FileManager.default.fileExists(atPath: target.path))
}

@Test func migrationTreatsRootSourceAsContainingTarget() {
    let source = URL(fileURLWithPath: "/", isDirectory: true)
    let target = URL(fileURLWithPath: "/tmp/cisum-storage-migration", isDirectory: true)

    #expect(MigrationManager.isTargetNestedInSource(sourceRoot: source, targetRoot: target))
    #expect(!MigrationManager.isTargetNestedInSource(sourceRoot: source, targetRoot: source))
}

@Test func migrationTreatsSymlinkedTargetRootAsSameSource() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    let source = root.appendingPathComponent("source", isDirectory: true)
    let target = root.appendingPathComponent("source-link", isDirectory: true)
    defer {
        try? FileManager.default.removeItem(at: root)
    }

    try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
    let sourceFile = source.appendingPathComponent("track.mp3")
    try Data("audio".utf8).write(to: sourceFile)
    try FileManager.default.createSymbolicLink(at: target, withDestinationURL: source)

    var reportedProgress: Double?
    let manager = MigrationManager(journalDirectory: root.appendingPathComponent("MigrationJournal", isDirectory: true))
    try manager.migrate(
        from: source,
        to: target,
        progressCallback: { progress, _ in
            reportedProgress = progress
        },
        downloadProgressCallback: nil,
        verbose: false
    )

    #expect(reportedProgress == 1.0)
    #expect(FileManager.default.fileExists(atPath: sourceFile.path))
    #expect(!FileManager.default.fileExists(atPath: source.appendingPathComponent("track 2.mp3").path))
}

@Test func migrationRejectsTargetInsideSourceThroughSymlink() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    let source = root.appendingPathComponent("source", isDirectory: true)
    let sourceLink = root.appendingPathComponent("source-link", isDirectory: true)
    let target = sourceLink.appendingPathComponent("target", isDirectory: true)
    defer {
        try? FileManager.default.removeItem(at: root)
    }

    try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
    try Data("audio".utf8).write(to: source.appendingPathComponent("track.mp3"))
    try FileManager.default.createSymbolicLink(at: sourceLink, withDestinationURL: source)

    #expect(MigrationManager.isTargetNestedInSource(sourceRoot: source, targetRoot: target))

    let manager = MigrationManager(journalDirectory: root.appendingPathComponent("MigrationJournal", isDirectory: true))
    #expect(throws: MigrationError.self) {
        try manager.migrate(
            from: source,
            to: target,
            progressCallback: nil,
            downloadProgressCallback: nil,
            verbose: false
        )
    }

    #expect(FileManager.default.fileExists(atPath: source.appendingPathComponent("track.mp3").path))
    #expect(!FileManager.default.fileExists(atPath: target.path))
}

@Test func migrationReportsLocalAvailabilityBeforeMovingFiles() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    let source = root.appendingPathComponent("source", isDirectory: true)
    let target = root.appendingPathComponent("target", isDirectory: true)
    defer {
        try? FileManager.default.removeItem(at: root)
    }

    try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
    try Data("audio".utf8).write(to: source.appendingPathComponent("track.mp3"))

    var statuses: [FileStatus.DownloadStatus] = []
    let manager = MigrationManager(journalDirectory: root.appendingPathComponent("MigrationJournal", isDirectory: true))
    try manager.migrate(
        from: source,
        to: target,
        progressCallback: nil,
        downloadProgressCallback: { _, status in
            statuses.append(status)
        },
        verbose: false
    )

    #expect(statuses.contains(.local))
    #expect(FileManager.default.fileExists(atPath: target.appendingPathComponent("track.mp3").path))
}

@Test func migrationReportsLocalAvailabilityForVisibleFolderDescendants() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    let source = root.appendingPathComponent("source", isDirectory: true)
    let album = source.appendingPathComponent("album", isDirectory: true)
    let disc = album.appendingPathComponent("disc", isDirectory: true)
    let target = root.appendingPathComponent("target", isDirectory: true)
    defer {
        try? FileManager.default.removeItem(at: root)
    }

    try FileManager.default.createDirectory(at: disc, withIntermediateDirectories: true)
    try Data("one".utf8).write(to: album.appendingPathComponent("01.mp3"))
    try Data("two".utf8).write(to: disc.appendingPathComponent("02.mp3"))
    try Data("hidden".utf8).write(to: disc.appendingPathComponent(".hidden.mp3"))

    var statuses: [FileStatus.DownloadStatus] = []
    let manager = MigrationManager(journalDirectory: root.appendingPathComponent("MigrationJournal", isDirectory: true))
    try manager.migrate(
        from: source,
        to: target,
        progressCallback: nil,
        downloadProgressCallback: { _, status in
            statuses.append(status)
        },
        verbose: false
    )

    #expect(statuses.count == 4)
    #expect(statuses.filter { $0 == .local }.count == 2)
    #expect(FileManager.default.fileExists(atPath: target.appendingPathComponent("album/disc/.hidden.mp3").path))
}

@Test func migrationRenamesConflictingTargetFiles() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    let source = root.appendingPathComponent("source", isDirectory: true)
    let target = root.appendingPathComponent("target", isDirectory: true)
    defer {
        try? FileManager.default.removeItem(at: root)
    }

    try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)

    try Data("new".utf8).write(to: source.appendingPathComponent("track.mp3"))
    try Data("existing".utf8).write(to: target.appendingPathComponent("track.mp3"))

    let manager = MigrationManager(journalDirectory: root.appendingPathComponent("MigrationJournal", isDirectory: true))
    try manager.migrate(
        from: source,
        to: target,
        progressCallback: nil,
        downloadProgressCallback: nil,
        verbose: false
    )

    #expect(FileManager.default.fileExists(atPath: target.appendingPathComponent("track.mp3").path))
    #expect(FileManager.default.fileExists(atPath: target.appendingPathComponent("track 2.mp3").path))
    #expect(!FileManager.default.fileExists(atPath: source.appendingPathComponent("track.mp3").path))
}

@Test func migrationRenamesWhenTargetHasDanglingSymlink() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    let source = root.appendingPathComponent("source", isDirectory: true)
    let target = root.appendingPathComponent("target", isDirectory: true)
    let danglingTarget = target.appendingPathComponent("track.mp3")
    defer {
        try? FileManager.default.removeItem(at: root)
    }

    try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
    try Data("new".utf8).write(to: source.appendingPathComponent("track.mp3"))
    try FileManager.default.createSymbolicLink(
        at: danglingTarget,
        withDestinationURL: target.appendingPathComponent("missing.mp3")
    )

    let manager = MigrationManager(journalDirectory: root.appendingPathComponent("MigrationJournal", isDirectory: true))
    try manager.migrate(
        from: source,
        to: target,
        progressCallback: nil,
        downloadProgressCallback: nil,
        verbose: false
    )

    #expect((try? FileManager.default.destinationOfSymbolicLink(atPath: danglingTarget.path)) != nil)
    #expect(FileManager.default.fileExists(atPath: target.appendingPathComponent("track 2.mp3").path))
    #expect(!FileManager.default.fileExists(atPath: source.appendingPathComponent("track.mp3").path))
}

@Test func migrationCopiesSymlinkedFilesAsStandaloneFiles() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    let source = root.appendingPathComponent("source", isDirectory: true)
    let target = root.appendingPathComponent("target", isDirectory: true)
    let external = root.appendingPathComponent("external", isDirectory: true)
    defer {
        try? FileManager.default.removeItem(at: root)
    }

    try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: external, withIntermediateDirectories: true)
    let realFile = external.appendingPathComponent("real.mp3")
    let linkedFile = source.appendingPathComponent("linked.mp3")
    try Data("audio".utf8).write(to: realFile)
    try FileManager.default.createSymbolicLink(at: linkedFile, withDestinationURL: realFile)

    let manager = MigrationManager(journalDirectory: root.appendingPathComponent("MigrationJournal", isDirectory: true))
    try manager.migrate(
        from: source,
        to: target,
        progressCallback: nil,
        downloadProgressCallback: nil,
        verbose: false
    )

    let migratedFile = target.appendingPathComponent("linked.mp3")
    let fileType = try FileManager.default.attributesOfItem(atPath: migratedFile.path)[.type] as? FileAttributeType

    #expect(fileType == .typeRegular)
    #expect((try Data(contentsOf: migratedFile)) == Data("audio".utf8))
    #expect(!FileManager.default.fileExists(atPath: linkedFile.path))
    #expect(FileManager.default.fileExists(atPath: realFile.path))
}

@Test func migrationReportsCompletionOnlyAfterMoveFinishes() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    let source = root.appendingPathComponent("source", isDirectory: true)
    let target = root.appendingPathComponent("target", isDirectory: true)
    defer {
        try? FileManager.default.removeItem(at: root)
    }

    try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)

    let sourceFile = source.appendingPathComponent("track.mp3")
    let renamedTarget = target.appendingPathComponent("track 2.mp3")
    try Data("new".utf8).write(to: sourceFile)
    try Data("existing".utf8).write(to: target.appendingPathComponent("track.mp3"))

    var observations: [(progress: Double, sourceExists: Bool, renamedTargetExists: Bool)] = []
    let manager = MigrationManager(journalDirectory: root.appendingPathComponent("MigrationJournal", isDirectory: true))
    try manager.migrate(
        from: source,
        to: target,
        progressCallback: { progress, _ in
            observations.append((
                progress: progress,
                sourceExists: FileManager.default.fileExists(atPath: sourceFile.path),
                renamedTargetExists: FileManager.default.fileExists(atPath: renamedTarget.path)
            ))
        },
        downloadProgressCallback: nil,
        verbose: false
    )

    #expect(observations.count == 2)
    #expect(observations.first?.progress == 0)
    #expect(observations.first?.sourceExists == true)
    #expect(observations.first?.renamedTargetExists == false)
    #expect(observations.last?.progress == 1)
    #expect(observations.last?.sourceExists == false)
    #expect(observations.last?.renamedTargetExists == true)
}

@Test func emptyMigrationReportsCompleteProgress() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    let source = root.appendingPathComponent("source", isDirectory: true)
    let target = root.appendingPathComponent("target", isDirectory: true)
    defer {
        try? FileManager.default.removeItem(at: root)
    }

    try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)

    var reportedProgress: Double?
    let manager = MigrationManager(journalDirectory: root.appendingPathComponent("MigrationJournal", isDirectory: true))
    try manager.migrate(
        from: source,
        to: target,
        progressCallback: { progress, _ in
            reportedProgress = progress
        },
        downloadProgressCallback: nil,
        verbose: false
    )

    #expect(reportedProgress == 1.0)
    #expect(FileManager.default.fileExists(atPath: target.path))
}

@Test func migrationCancellationStopsBeforeMovingFiles() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    let source = root.appendingPathComponent("source", isDirectory: true)
    let target = root.appendingPathComponent("target", isDirectory: true)
    defer {
        try? FileManager.default.removeItem(at: root)
    }

    try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
    try Data("audio".utf8).write(to: source.appendingPathComponent("track.mp3"))

    let manager = MigrationManager(journalDirectory: root.appendingPathComponent("MigrationJournal", isDirectory: true))
    manager.cancelMigration()

    #expect(throws: MigrationError.self) {
        try manager.migrate(
            from: source,
            to: target,
            progressCallback: nil,
            downloadProgressCallback: nil,
            verbose: false
        )
    }

    #expect(FileManager.default.fileExists(atPath: source.appendingPathComponent("track.mp3").path))
    #expect(!FileManager.default.fileExists(atPath: target.appendingPathComponent("track.mp3").path))
    #expect(!FileManager.default.fileExists(atPath: target.path))
}

@Test func migrationCancellationKeepsPreexistingEmptyTargetDirectory() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    let source = root.appendingPathComponent("source", isDirectory: true)
    let target = root.appendingPathComponent("target", isDirectory: true)
    defer {
        try? FileManager.default.removeItem(at: root)
    }

    try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
    try Data("audio".utf8).write(to: source.appendingPathComponent("track.mp3"))

    let manager = MigrationManager(journalDirectory: root.appendingPathComponent("MigrationJournal", isDirectory: true))
    manager.cancelMigration()

    #expect(throws: MigrationError.self) {
        try manager.migrate(
            from: source,
            to: target,
            progressCallback: nil,
            downloadProgressCallback: nil,
            verbose: false
        )
    }

    #expect(FileManager.default.fileExists(atPath: source.appendingPathComponent("track.mp3").path))
    #expect(FileManager.default.fileExists(atPath: target.path))
    #expect(!FileManager.default.fileExists(atPath: target.appendingPathComponent("track.mp3").path))
}

@Test func migrationCancellationRequestedFromProgressStopsBeforeMovingCurrentFile() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    let source = root.appendingPathComponent("source", isDirectory: true)
    let target = root.appendingPathComponent("target", isDirectory: true)
    defer {
        try? FileManager.default.removeItem(at: root)
    }

    try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
    try Data("audio".utf8).write(to: source.appendingPathComponent("track.mp3"))

    let manager = MigrationManager(journalDirectory: root.appendingPathComponent("MigrationJournal", isDirectory: true))

    #expect(throws: MigrationError.self) {
        try manager.migrate(
            from: source,
            to: target,
            progressCallback: { _, _ in
                manager.cancelMigration()
            },
            downloadProgressCallback: nil,
            verbose: false
        )
    }

    #expect(FileManager.default.fileExists(atPath: source.appendingPathComponent("track.mp3").path))
    #expect(!FileManager.default.fileExists(atPath: target.appendingPathComponent("track.mp3").path))
}

// MARK: - Storage Observer + ViewModel 生命周期（迁移 Phase 1）

@MainActor
@Test func storageObserverPerformsInitialSync() {
    let service = StorageProvider(migratesLegacyRoots: false)
    let capability = StorageSettingsCapabilityAdapter(storage: service)
    let viewModel = StorageSettingsViewModel(storage: capability)
    let observer = StorageProvidingObserver(storage: capability, viewModel: viewModel)
    defer { observer.cancel() }

    // 监听安装前已经存在的状态不能丢失。
    #expect(viewModel.location == service.currentStorageLocation)
    #expect(viewModel.isICloudAvailable == (service.storageRoot(for: .icloud) != nil))
    #expect(viewModel.isLocalStorageAvailable == (service.storageRoot(for: .local) != nil))
}

@MainActor
@Test func storageObserverForwardsLocationChangeToViewModel() {
    let service = StorageProvider(migratesLegacyRoots: false)
    let capability = StorageSettingsCapabilityAdapter(storage: service)
    let viewModel = StorageSettingsViewModel(storage: capability)
    let observer = StorageProvidingObserver(storage: capability, viewModel: viewModel)
    defer { observer.cancel() }

    service.setStorageLocation(.local)
    #expect(viewModel.location == .local)

    service.resetStorageLocation()
    #expect(viewModel.location == nil)
}

@MainActor
@Test func storageObserverCancelStopsViewModelUpdates() {
    let service = TestStorageProviding(currentStorageLocation: nil)
    let capability = StorageSettingsCapabilityAdapter(storage: service)
    let viewModel = StorageSettingsViewModel(storage: capability)
    let observer = StorageProvidingObserver(storage: capability, viewModel: viewModel)

    observer.cancel()
    service.setStorageLocation(.local)
    #expect(viewModel.location == nil)
}


// MARK: - Plugin Data Directory（迁移：插件状态存储到自己的磁盘目录）

@MainActor
@Test func pluginDataDirectoryResolvesUnderDatabaseRootAndCreates() {
    let service = StorageProvider(migratesLegacyRoots: false)
    let dir = service.pluginDataDirectory(for: "PluginManager")

    // 路径为 <databaseRoot>/PluginManager/
    #expect(dir.path.hasPrefix(service.databaseRoot.path))
    #expect(dir.lastPathComponent == "PluginManager")

    // 目录已按需创建
    var isDirectory: ObjCBool = false
    #expect(FileManager.default.fileExists(atPath: dir.path, isDirectory: &isDirectory))
    #expect(isDirectory.boolValue)
}

@MainActor
@Test func pluginDataDirectoryKeepsPerPluginSubdirectories() {
    let service = StorageProvider(migratesLegacyRoots: false)
    let first = service.pluginDataDirectory(for: "PluginAlpha")
    let second = service.pluginDataDirectory(for: "PluginBeta")

    #expect(first.lastPathComponent == "PluginAlpha")
    #expect(second.lastPathComponent == "PluginBeta")
    #expect(first.path != second.path)
}

/// 回归测试：`pluginDataDirectoryPath(for:)` 不得创建目录。
///
/// 目录迁移的语义是「新目录不存在时才搬」。若解析目标路径的 API 会顺手
/// 创建目录，那么这个判断永远为真，迁移永远不执行——旧目录原地留下，
/// 新目录变成空壳，App 读到的是空数据。
@MainActor
@Test func pluginDataDirectoryPathResolvesWithoutCreatingDirectory() {
    let service = StorageProvider(migratesLegacyRoots: false)
    let path = service.pluginDataDirectoryPath(for: "PluginNotCreated")

    #expect(path.lastPathComponent == "PluginNotCreated")
    #expect(path.path.hasPrefix(service.databaseRoot.path))
    // 关键断言：只解析路径，不得产生目录。
    #expect(!FileManager.default.fileExists(atPath: path.path))
}

/// 回归测试：迁移必须在目录被创建之前执行。
///
/// 这正是历史 bug 的现场：先调 `pluginDataDirectory(for:)`（创建目录），
/// 再判断「新目录是否存在」——判断恒为真，迁移被静默跳过。
@MainActor
@Test func legacyDirectoryIsMigratedWhenTargetDirectoryIsNotYetCreated() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("StorageMigrationTests-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)

    let legacyDir = root.appendingPathComponent("audio", isDirectory: true)
    let targetDir = root.appendingPathComponent("AudioDBDataPlugin", isDirectory: true)
    try FileManager.default.createDirectory(at: legacyDir, withIntermediateDirectories: true)
    try Data("legacy-db".utf8).write(to: legacyDir.appendingPathComponent("audio.db"))

    // 只解析路径（不创建），然后迁移。
    let resolvedTarget = root.appendingPathComponent("AudioDBDataPlugin", isDirectory: true)
    #expect(!FileManager.default.fileExists(atPath: resolvedTarget.path))

    let migrated = PluginDataDirectoryMigration.migrate(from: legacyDir, to: resolvedTarget)

    #expect(migrated)
    #expect(!FileManager.default.fileExists(atPath: legacyDir.path))
    #expect(FileManager.default.fileExists(atPath: targetDir.path))
    #expect(FileManager.default.fileExists(atPath: targetDir.appendingPathComponent("audio.db").path))
}

@MainActor
@Test func storagePluginBindsPreexistingSettingsViewModelWhenProviderBecomesAvailable() async throws {
    let plugin = StoragePlugin()
    _ = plugin.makeSettingEntry()

    let originalViewModel = plugin.settingsViewModel
    #expect(originalViewModel != nil)
    #expect(originalViewModel?.location == nil)

    let provider = TestStorageProviding()
    let kernel = KernelCoreContainer()
    try kernel.registerProvider((any CisumProviderStorage.StorageProviding).self, provider)
    try await plugin.onEnable(kernel: kernel)

    #expect(plugin.settingsViewModel === originalViewModel)
    #expect(originalViewModel?.location == .local)
    #expect(originalViewModel?.isICloudAvailable == true)
    #expect(originalViewModel?.isLocalStorageAvailable == true)

    provider.setStorageLocation(.icloud)
    #expect(originalViewModel?.location == .icloud)

    try await plugin.onDisable(kernel: kernel)
}

@MainActor
private final class TestStorageProviding: ObservableObject, CisumProviderStorage.StorageProviding {
    @Published var currentStorageLocation: StorageLocation?
    let databaseRoot = URL(fileURLWithPath: "/tmp/cisum-storage-provider-test", isDirectory: true)

    private var observers: [UUID: (CisumProviderStorage.StorageProvidingEvent) -> Void] = [:]

    init(currentStorageLocation: StorageLocation? = .local) {
        self.currentStorageLocation = currentStorageLocation
    }

    var storageRoot: URL? {
        currentStorageLocation.flatMap(storageRoot(for:))
    }

    var hasUsableStorageLocation: Bool { storageRoot != nil }
    var isICloudStorageAvailable: Bool { storageRoot(for: .icloud) != nil }

    func storageRoot(for location: StorageLocation) -> URL? {
        switch location {
        case .icloud:
            URL(fileURLWithPath: "/tmp/cisum-storage-provider-test/icloud", isDirectory: true)
        case .local:
            URL(fileURLWithPath: "/tmp/cisum-storage-provider-test/local", isDirectory: true)
        case .custom:
            nil
        }
    }

    func databaseFile(name: String) throws -> URL {
        databaseRoot.appendingPathComponent(name, isDirectory: true)
            .appendingPathComponent("\(name).db")
    }

    func pluginDataDirectory(for pluginID: String) -> URL {
        databaseRoot.appendingPathComponent(pluginID, isDirectory: true)
    }

    func setStorageLocation(_ location: StorageLocation?) {
        currentStorageLocation = location
        notify(.locationChanged(location))
        notify(.storageAvailabilityChanged)
    }

    func resetStorageLocation() {
        setStorageLocation(nil)
    }

    func addObserver(
        _ callback: @escaping (CisumProviderStorage.StorageProvidingEvent) -> Void
    ) -> any CisumProviderStorage.StorageProvidingObserverHandle {
        let id = UUID()
        observers[id] = callback
        return TestStorageObserverHandle(provider: self, id: id)
    }

    fileprivate func removeObserver(_ id: UUID) {
        observers.removeValue(forKey: id)
    }

    private func notify(_ event: CisumProviderStorage.StorageProvidingEvent) {
        for observer in observers.values {
            observer(event)
        }
    }
}

@MainActor
private final class TestStorageObserverHandle: CisumProviderStorage.StorageProvidingObserverHandle {
    private weak var provider: TestStorageProviding?
    private let id: UUID

    init(provider: TestStorageProviding, id: UUID) {
        self.provider = provider
        self.id = id
    }

    func cancel() {
        provider?.removeObserver(id)
        provider = nil
    }
}

// MARK: - 迁移：同名目录必须并入（#77）

/// 目标根下已存在同名仓库目录时，源目录必须并入，而不是改名成 `audios 2`。
/// 应用只扫描固定名字的目录，整体改名会让迁过去的媒体永远扫不到。
@Test func migrationMergesIntoExistingRepositoryDirectory() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    let source = root.appendingPathComponent("source", isDirectory: true)
    let target = root.appendingPathComponent("target", isDirectory: true)
    defer {
        try? FileManager.default.removeItem(at: root)
    }

    let sourceAudios = source.appendingPathComponent("audios", isDirectory: true)
    let targetAudios = target.appendingPathComponent("audios", isDirectory: true)
    try FileManager.default.createDirectory(at: sourceAudios, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: targetAudios, withIntermediateDirectories: true)
    try Data("migrated".utf8).write(to: sourceAudios.appendingPathComponent("song.mp3"))
    try Data("existing".utf8).write(to: targetAudios.appendingPathComponent("other.mp3"))

    let manager = MigrationManager(journalDirectory: root.appendingPathComponent("MigrationJournal", isDirectory: true))
    try manager.migrate(
        from: source,
        to: target,
        progressCallback: nil,
        downloadProgressCallback: nil,
        verbose: false
    )

    #expect(FileManager.default.fileExists(atPath: targetAudios.appendingPathComponent("song.mp3").path))
    #expect(FileManager.default.fileExists(atPath: targetAudios.appendingPathComponent("other.mp3").path))
    #expect(!FileManager.default.fileExists(atPath: target.appendingPathComponent("audios 2").path))
    #expect(!FileManager.default.fileExists(atPath: sourceAudios.path))
}

/// 并入时同名文件在**目标目录内部**改名，仍留在可被扫描的目录里。
@Test func migrationMergesNestedDirectoriesAndRenamesConflictingFiles() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    let source = root.appendingPathComponent("source", isDirectory: true)
    let target = root.appendingPathComponent("target", isDirectory: true)
    defer {
        try? FileManager.default.removeItem(at: root)
    }

    let sourceBooks = source.appendingPathComponent("audios_book/author", isDirectory: true)
    let targetBooks = target.appendingPathComponent("audios_book/author", isDirectory: true)
    try FileManager.default.createDirectory(at: sourceBooks, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: targetBooks, withIntermediateDirectories: true)
    try Data("migrated".utf8).write(to: sourceBooks.appendingPathComponent("chapter.mp3"))
    try Data("existing".utf8).write(to: targetBooks.appendingPathComponent("chapter.mp3"))

    let manager = MigrationManager(journalDirectory: root.appendingPathComponent("MigrationJournal", isDirectory: true))
    try manager.migrate(
        from: source,
        to: target,
        progressCallback: nil,
        downloadProgressCallback: nil,
        verbose: false
    )

    #expect(FileManager.default.fileExists(atPath: targetBooks.appendingPathComponent("chapter.mp3").path))
    #expect(FileManager.default.fileExists(atPath: targetBooks.appendingPathComponent("chapter 2.mp3").path))
    #expect(!FileManager.default.fileExists(atPath: source.appendingPathComponent("audios_book").path))
}

// MARK: - 存储配置写入失败不得广播（#78）

private func isAvailabilityEvent(_ event: CisumProviderStorage.StorageProvidingEvent) -> Bool {
    if case .storageAvailabilityChanged = event { return true }
    return false
}

@MainActor
@Test func failedLocationWriteDoesNotBroadcastOrPersist() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)

    // 配置目录被同名普通文件占用：建目录与写入必然失败。
    try Data("occupied".utf8).write(
        to: root.appendingPathComponent(StoragePlugin.pluginID, isDirectory: false)
    )

    let provider = StorageProvider(databaseRoot: root)
    var events: [CisumProviderStorage.StorageProvidingEvent] = []
    let handle = provider.addObserver { events.append($0) }
    defer { handle.cancel() }

    #expect(throws: (any Error).self) {
        try provider.persistStorageLocation(.local)
    }
    #expect(events.isEmpty)

    // 协议入口同样不得把失败的写入广播成变更。
    provider.setStorageLocation(.local)
    #expect(events.isEmpty)
    #expect(provider.currentStorageLocation == nil)
}

@MainActor
@Test func failedLocationResetPropagatesAndKeepsConfigurationOnDisk() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    let fileURL = root
        .appendingPathComponent(StoragePlugin.pluginID, isDirectory: true)
        .appendingPathComponent("storage-location.json", isDirectory: false)
    defer {
        try? FileManager.default.setAttributes([.immutable: false], ofItemAtPath: fileURL.path)
        try? FileManager.default.removeItem(at: root)
    }

    let provider = StorageProvider(databaseRoot: root)
    try provider.persistStorageLocation(.local)
    #expect(provider.currentStorageLocation == .local)

    // 配置文件不可删除：重置必须抛错，且旧配置必须留在磁盘上。
    try FileManager.default.setAttributes([.immutable: true], ofItemAtPath: fileURL.path)

    var events: [CisumProviderStorage.StorageProvidingEvent] = []
    let handle = provider.addObserver { events.append($0) }
    defer { handle.cancel() }

    #expect(throws: (any Error).self) {
        try provider.persistStorageLocation(nil)
    }
    #expect(events.isEmpty)
    #expect(FileManager.default.fileExists(atPath: fileURL.path))

    // 协议入口同样不得把失败的重置广播成「已重置」。
    provider.resetStorageLocation()
    #expect(events.isEmpty)
    #expect(provider.currentStorageLocation == .local)
}

// MARK: - 运行时 iCloud 身份 / 账号变化（#79）

@MainActor
@Test func storageProviderBroadcastsAvailabilityOnICloudIdentityChange() {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let provider = StorageProvider(databaseRoot: root)
    var events: [CisumProviderStorage.StorageProvidingEvent] = []
    let handle = provider.addObserver { events.append($0) }
    defer { handle.cancel() }

    NotificationCenter.default.post(name: .NSUbiquityIdentityDidChange, object: nil)

    #expect(events.count == 1)
    #expect(isAvailabilityEvent(events[0]))
}

@MainActor
@Test func storageProviderBroadcastsAvailabilityOnCloudKitAccountChange() {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let provider = StorageProvider(databaseRoot: root)
    var events: [CisumProviderStorage.StorageProvidingEvent] = []
    let handle = provider.addObserver { events.append($0) }
    defer { handle.cancel() }

    NotificationCenter.default.post(name: .CKAccountChanged, object: nil)

    #expect(events.count == 1)
    #expect(isAvailabilityEvent(events[0]))
}
