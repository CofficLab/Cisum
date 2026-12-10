import LumiUI

import OSLog
import SwiftUI
import CisumProviderStorage
import MagicKit

enum MigrationProgressUpdatePolicy {
    static func shouldApplyUpdate(currentGeneration: Int, updateGeneration: Int) -> Bool {
        currentGeneration == updateGeneration
    }

    static func normalizedProgress(_ progress: Double) -> Double {
        guard progress.isFinite else { return 0 }
        return min(max(progress, 0), 1)
    }
}

enum MigrationProgressErrorMessagePolicy {
    static func alertMessage(errorMessage: String?, migrationCancelled: Bool) -> String {
        let details = errorMessage?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedDetails = details?.isEmpty == false
            ? details!
            : String(localized: "Unknown error", bundle: .module)
        let rollbackNote = migrationCancelled
            ? "\n\n" + String(localized: "Any files that were moved have been returned to the original location.", bundle: .module)
            : ""

        let steps = [
            String(localized: "1. Check permissions and available space for both storage locations.", bundle: .module),
            String(localized: "2. Review the data in both storage locations if any files were moved.", bundle: .module),
            String(localized: "3. Retry the migration after resolving the issue.", bundle: .module),
        ]

        return [
            resolvedDetails,
            String(localized: "No setting changes were saved: the app still uses the original storage location.", bundle: .module)
                + rollbackNote,
            String(localized: "Recommended next steps:", bundle: .module) + "\n" + steps.joined(separator: "\n"),
        ].joined(separator: "\n\n")
    }
}

struct MigrationProgressView: View {
    @LumiTheme private var appTheme
    @StateObject private var migrationManager = MigrationManager()
    let sourceLocation: StorageLocation?
    let targetLocation: StorageLocation
    let sourceURL: URL?
    let targetURL: URL?
    let onDismiss: () -> Void
    /// 存储能力（Capabilities 目录收窄）：迁移成功后据此提交新存储位置。
    let storage: any StorageSettingsCapability

    @State private var processedFiles: [FileStatus] = []
    @State private var sourceFiles: [String] = []
    @State private var targetFiles: [String] = []
    @State private var errorMessage: String?
    @State private var migrationProgress = 0.0
    @State private var currentMigratingFile = ""
    @State private var completionMessage = ""
    @State private var showConfirmation = true // 用于显示确认对话框
    @State private var migrationCompleted = false // 添加新状态变量
    @State private var migrationCancelled = false // 添加新状态来跟踪取消状态
    @State private var cancellationRequested = false
    @State private var showCancelConfirmation = false
    @State private var migrationGeneration = 0

    // 添加 errorAlertMessage 计算属性
    var errorAlertMessage: String {
        Self.errorAlertMessage(errorMessage: errorMessage, migrationCancelled: migrationCancelled)
    }

    nonisolated static func errorAlertMessage(errorMessage: String?, migrationCancelled: Bool) -> String {
        MigrationProgressErrorMessagePolicy.alertMessage(
            errorMessage: errorMessage,
            migrationCancelled: migrationCancelled
        )
    }

    nonisolated static func completionMessage(shouldMigrate: Bool) -> String {
        localizedCompletionMessage(for: completionMessageKey(shouldMigrate: shouldMigrate))
    }

    nonisolated static func completionMessageKey(shouldMigrate: Bool) -> String {
        shouldMigrate
            ? "Migration completed"
            : "Switched to new location. Your existing files are still stored in the previous location."
    }

    nonisolated static var useDirectlyConsequenceKey: String {
        "Your existing files will stay at the current location and won't appear in the library if you use the new location directly."
    }

    private nonisolated static func localizedCompletionMessage(for key: String) -> String {
        String(localized: String.LocalizationValue(key), bundle: .module)
    }

    nonisolated static var migrationWarningTitleKey: String { "Important:" }
    nonisolated static var migrationWarningICloudKey: String {
        "• If source data is in iCloud and has files that are not downloaded, migration may take longer while downloads finish"
    }
    nonisolated static var migrationWarningDoNotCloseKey: String {
        "• Do not close the app during migration. If it closes unexpectedly, moved files are restored on next launch"
    }
    nonisolated static var migrationWarningMigrateKey: String {
        "• Migrate Data: Move existing data to the new location"
    }
    nonisolated static var migrationWarningUseDirectlyKey: String {
        "• Use Directly: Use the new location and leave existing data at the current location"
    }

    /// 有可迁移数据时，保住数据的「Migrate Data」才是主按钮；否则「Use
    /// Directly」没有可丢的东西，可以作为主按钮。
    nonisolated static func usesDataPreservingPrimary(canMigrateExistingData: Bool) -> Bool {
        canMigrateExistingData
    }
    nonisolated static var migrationWarningCancelKey: String {
        "• Cancel: Keep the original location unchanged"
    }

    private nonisolated static func localizedStorageText(_ key: String) -> String {
        String(localized: String.LocalizationValue(key), bundle: .module)
    }

    nonisolated static func shouldPerformMigration(sourceURL: URL?, targetURL: URL?, requestedMigration: Bool) -> Bool {
        requestedMigration && sourceURL != nil && targetURL != nil
    }

    nonisolated static func canMigrateExistingData(sourceLocation: StorageLocation?, sourceURL: URL?) -> Bool {
        guard sourceLocation != nil, let sourceURL else { return false }
        return FileManager.default.fileExists(atPath: sourceURL.path)
    }

    nonisolated static func shouldDisableInteractiveDismiss(
        showConfirmation: Bool,
        migrationCompleted: Bool,
        migrationCancelled: Bool,
        errorMessage: String?
    ) -> Bool {
        !showConfirmation && !migrationCompleted && !migrationCancelled && errorMessage == nil
    }

    nonisolated static func migrationRoots(
        sourceURL: URL?,
        targetURL: URL?,
        requestedMigration: Bool
    ) throws -> (source: URL, target: URL)? {
        guard let targetURL else {
            throw MigrationError.targetDirectoryNotFound
        }

        guard requestedMigration else { return nil }
        guard let sourceURL else {
            throw MigrationError.sourceDirectoryNotFound
        }

        return (sourceURL, targetURL)
    }

    nonisolated static func migratableSourceFileNames(
        in sourceURL: URL,
        contentsOfDirectory: (String) throws -> [String] = FileManager.default.contentsOfDirectory(atPath:)
    ) throws -> [String] {
        try contentsOfDirectory(sourceURL.path)
            .filter { $0 != ".DS_Store" }
            .sorted()
    }

    private func prepareForRetry() {
        migrationGeneration += 1
        migrationManager.resetCancellation()
        processedFiles.removeAll()
        sourceFiles.removeAll()
        targetFiles.removeAll()
        errorMessage = nil
        migrationProgress = 0.0
        currentMigratingFile = ""
        completionMessage = ""
        migrationCompleted = false
        migrationCancelled = false
        cancellationRequested = false
        loadSourceFiles()
        loadTargetFiles()
    }

    var body: some View {
        VStack(spacing: DesignTokens.Spacing.sm) {
            RepositoryInfoView(
                title: String(localized: "Source Library", bundle: .module),
                location: sourceLocation,
                url: sourceURL
            )
            .frame(minHeight: 160, maxHeight: 220)

            HStack {
                Spacer()
                Image(systemName: "arrow.down")
                    .foregroundStyle(appTheme.textSecondary)
                    .imageScale(.large)
                    .font(.system(size: 12))
                Spacer()
            }
            .frame(height: DesignTokens.Spacing.sm)

            RepositoryInfoView(
                title: String(localized: "Target Library", bundle: .module),
                location: targetLocation,
                url: targetURL
            )
            .frame(minHeight: 160, maxHeight: 220)

            AppCard(
                style: .subtle,
                cornerRadius: DesignTokens.Radius.sm,
                padding: EdgeInsets(
                    top: DesignTokens.Spacing.sm,
                    leading: DesignTokens.Spacing.md,
                    bottom: DesignTokens.Spacing.sm,
                    trailing: DesignTokens.Spacing.md
                ),
                showShadow: false
            ) {
                VStack(alignment: .leading, spacing: 8) {
                    Label {
                        Text(Self.localizedStorageText(Self.migrationWarningTitleKey))
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill")
                    }
                    .font(DesignTokens.Typography.bodyEmphasized)
                    .foregroundStyle(appTheme.warning)

                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
                        Text(Self.localizedStorageText(Self.migrationWarningICloudKey))
                            .lineLimit(nil)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(Self.localizedStorageText(Self.migrationWarningDoNotCloseKey))
                            .lineLimit(nil)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(Self.localizedStorageText(Self.migrationWarningMigrateKey))
                            .lineLimit(nil)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(Self.localizedStorageText(Self.migrationWarningUseDirectlyKey))
                            .foregroundStyle(appTheme.textPrimary)
                            .lineLimit(nil)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(Self.localizedStorageText(Self.migrationWarningCancelKey))
                            .lineLimit(nil)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .font(DesignTokens.Typography.caption1)
                    .foregroundStyle(appTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                // 让长文案在可用宽度内换行，不锁死 400 点（iPhone 上会被裁切）。
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity)

            if !showConfirmation {
                migrationStatusView
            }

            if showConfirmation {
                confirmationButtons
            } else {
                actionButtons
            }
        }
        .padding(DesignTokens.Spacing.md)
        .onAppear {
            loadSourceFiles()
            loadTargetFiles()
        }
        .interactiveDismissDisabled(Self.shouldDisableInteractiveDismiss(
            showConfirmation: showConfirmation,
            migrationCompleted: migrationCompleted,
            migrationCancelled: migrationCancelled,
            errorMessage: errorMessage
        ))
    }

    private func startMigration(shouldMigrate: Bool) async {
        migrationGeneration += 1
        let generation = migrationGeneration

        do {
            let migrationRoots = try Self.migrationRoots(
                sourceURL: sourceURL,
                targetURL: targetURL,
                requestedMigration: shouldMigrate
            )

            if let migrationRoots {
                let manager = migrationManager
                manager.resetCancellation()

                try await Task.detached(priority: .userInitiated) {
                    try manager.migrate(
                        from: migrationRoots.source,
                        to: migrationRoots.target,
                        progressCallback: { progress, file in
                            Task { @MainActor in
                                guard Self.shouldApplyMigrationUpdate(
                                    currentGeneration: self.migrationGeneration,
                                    updateGeneration: generation
                                ) else { return }
                                self.migrationProgress = Self.normalizedMigrationProgress(progress)
                                self.currentMigratingFile = file
                                self.updateFileStatus(file)
                            }
                        },
                        downloadProgressCallback: { file, downloadStatus in
                            Task { @MainActor in
                                guard Self.shouldApplyMigrationUpdate(
                                    currentGeneration: self.migrationGeneration,
                                    updateGeneration: generation
                                ) else { return }
                                self.updateFileDownloadStatus(file, downloadStatus: downloadStatus)
                            }
                        },
                        verbose: true
                    )
                }.value
            } else {
                // 如果选择直接使用，立即将进度设置为 100%
                await MainActor.run {
                    self.migrationProgress = 1.0
                }
            }

            // 更新存储位置：只有配置真的落盘之后才能报完成。
            let commitErrorMessage: String? = await MainActor.run {
                do {
                    try storage.setStorageLocation(targetLocation)
                    return nil
                } catch {
                    return error.localizedDescription
                }
            }

            if let commitErrorMessage {
                // 写入失败：媒体已搬到目标，但位置没保存。必须按日志把文件
                // 全部搬回原位置，否则 App 仍指向源位置，用户会看到「文件少了」。
                // 回滚可能涉及整个库，放到后台线程，避免卡住界面。
                let manager = migrationManager
                let rollbackMessage: String? = await Task.detached(priority: .userInitiated) {
                    do {
                        try manager.rollbackMigration()
                        return nil
                    } catch {
                        return error.localizedDescription
                    }
                }.value

                await MainActor.run {
                    guard Self.shouldApplyMigrationUpdate(
                        currentGeneration: self.migrationGeneration,
                        updateGeneration: generation
                    ) else { return }

                    let message = [commitErrorMessage, rollbackMessage]
                        .compactMap { $0 }
                        .joined(separator: "\n")
                    self.errorMessage = message
                    self.updateFileStatus(self.currentMigratingFile, error: message)
                }
                return
            }

            await MainActor.run {
                guard Self.shouldApplyMigrationUpdate(
                    currentGeneration: self.migrationGeneration,
                    updateGeneration: generation
                ) else { return }

                self.migrationManager.completeMigration()

                let completionMessage = Self.completionMessage(shouldMigrate: migrationRoots != nil)
                self.migrationCompleted = true
                self.completionMessage = completionMessage
                self.currentMigratingFile = completionMessage
            }
        } catch MigrationError.migrationCancelled {
            await MainActor.run {
                guard Self.shouldApplyMigrationUpdate(
                    currentGeneration: self.migrationGeneration,
                    updateGeneration: generation
                ) else { return }
                self.cancellationRequested = false
                self.migrationCancelled = true
                self.currentMigratingFile = String(localized: "Migration Cancelled", bundle: .module)
            }
        } catch {
            await MainActor.run {
                guard Self.shouldApplyMigrationUpdate(
                    currentGeneration: self.migrationGeneration,
                    updateGeneration: generation
                ) else { return }
                self.cancellationRequested = false
                self.errorMessage = error.localizedDescription
                self.updateFileStatus(self.currentMigratingFile, error: error.localizedDescription)
            }
        }
    }

    nonisolated static func shouldApplyMigrationUpdate(currentGeneration: Int, updateGeneration: Int) -> Bool {
        MigrationProgressUpdatePolicy.shouldApplyUpdate(
            currentGeneration: currentGeneration,
            updateGeneration: updateGeneration
        )
    }

    nonisolated static func normalizedMigrationProgress(_ progress: Double) -> Double {
        MigrationProgressUpdatePolicy.normalizedProgress(progress)
    }

    nonisolated static func processedFilesAfterStatusUpdate(
        _ processedFiles: [FileStatus],
        fileName: String,
        sourceURL: URL?,
        error: String? = nil,
        fileExists: (String) -> Bool = FileManager.default.fileExists(atPath:)
    ) -> [FileStatus] {
        guard let index = processedFiles.firstIndex(where: { $0.name == fileName }) else {
            return processedFiles
        }

        var updatedFiles = processedFiles
        let currentFile = processedFiles[index]

        if let error {
            updatedFiles[index] = FileStatus(
                name: fileName,
                status: .failed(error),
                downloadStatus: currentFile.downloadStatus
            )
            return updatedFiles
        }

        let sourceFileExists = sourceURL.map {
            fileExists($0.appendingPathComponent(fileName).path)
        } ?? false

        updatedFiles[index] = FileStatus(
            name: fileName,
            status: sourceFileExists ? .processing : .completed,
            downloadStatus: sourceFileExists ? currentFile.downloadStatus : .local
        )
        return updatedFiles
    }

    nonisolated static func processedFilesAfterDownloadStatusUpdate(
        _ processedFiles: [FileStatus],
        fileName: String,
        downloadStatus: FileStatus.DownloadStatus
    ) -> [FileStatus] {
        guard let index = processedFiles.firstIndex(where: { $0.name == fileName }) else {
            return processedFiles
        }

        var updatedFiles = processedFiles
        let currentFile = processedFiles[index]
        updatedFiles[index] = FileStatus(
            name: fileName,
            status: currentFile.status,
            downloadStatus: downloadStatus
        )
        return updatedFiles
    }

    private func loadSourceFiles() {
        guard let sourceURL = sourceURL else { return }

        do {
            sourceFiles = try Self.migratableSourceFileNames(in: sourceURL)

            // 初始化所有文件为待处理状态
            processedFiles = sourceFiles.map { fileName in
                FileStatus(
                    name: fileName,
                    status: .pending,
                    downloadStatus: .local // 初始状态默认为本地文件
                )
            }
        } catch {
            os_log(.error, "Error loading source files: \(error.localizedDescription)")
        }
    }

    private func loadTargetFiles() {
        guard let targetURL = targetURL else { return }

        do {
            let fileManager = FileManager.default
            targetFiles = try fileManager.contentsOfDirectory(atPath: targetURL.path)
                .sorted()
        } catch {
            os_log(.error, "Error loading target files: \(error.localizedDescription)")
        }
    }

    private func updateFileStatus(_ fileName: String, error: String? = nil) {
        processedFiles = Self.processedFilesAfterStatusUpdate(
            processedFiles,
            fileName: fileName,
            sourceURL: sourceURL,
            error: error
        )

        if let error {
            errorMessage = error
        }
    }

    // 添加新方法来更新文件的下载状态
    private func updateFileDownloadStatus(_ fileName: String, downloadStatus: FileStatus.DownloadStatus) {
        processedFiles = Self.processedFilesAfterDownloadStatusUpdate(
            processedFiles,
            fileName: fileName,
            downloadStatus: downloadStatus
        )
    }

    private var confirmationButtons: some View {
        let canMigrate = Self.canMigrateExistingData(sourceLocation: sourceLocation, sourceURL: sourceURL)
        let dataPreservingIsPrimary = Self.usesDataPreservingPrimary(canMigrateExistingData: canMigrate)

        return VStack(spacing: DesignTokens.Spacing.xs) {
            HStack(spacing: DesignTokens.Spacing.sm) {
                AppButton(
                    String(localized: "Cancel", bundle: .module),
                    style: .tonal,
                    size: .small
                ) {
                    onDismiss()
                }
                .help(String(localized: "Keep the original location unchanged", bundle: .module))

                AppButton(
                    String(localized: "Use Directly", bundle: .module),
                    style: dataPreservingIsPrimary ? .secondary : .primary,
                    size: .small
                ) {
                    showConfirmation = false

                    Task {
                        await startMigration(shouldMigrate: false)
                    }
                }
                .help(String(localized: "Use the new location directly and leave existing data at the current location", bundle: .module))

                if canMigrate {
                    AppButton(
                        String(localized: "Migrate Data", bundle: .module),
                        style: dataPreservingIsPrimary ? .primary : .secondary,
                        size: .small
                    ) {
                        showConfirmation = false

                        Task {
                            await startMigration(shouldMigrate: true)
                        }
                    }
                    .help(String(localized: "Move existing data to the new location", bundle: .module))
                }
            }

            if canMigrate {
                Text(Self.localizedStorageText(Self.useDirectlyConsequenceKey))
                    .font(DesignTokens.Typography.caption1)
                    .foregroundStyle(appTheme.textSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.top, DesignTokens.Spacing.xs)
        .frame(maxWidth: 500)
    }

    private var actionButtons: some View {
        Group {
            if errorMessage == nil {
                if migrationCompleted || migrationCancelled {
                    AppButton(
                        String(localized: "Done", bundle: .module),
                        style: .primary,
                        size: .small
                    ) {
                        onDismiss()
                    }
                } else {
                    AppButton(
                        String(localized: cancellationRequested ? "Cancelling..." : "Cancel Migration", bundle: .module),
                        style: .destructive,
                        size: .small
                    ) {
                        showCancelConfirmation = true
                    }
                    .disabled(cancellationRequested)
                    .alert(Text("Cancel migration?", bundle: .module), isPresented: $showCancelConfirmation) {
                        Button(role: .cancel) { } label: {
                            Text("Continue Migration", bundle: .module)
                        }
                        Button(role: .destructive) {
                            cancellationRequested = true
                            migrationManager.cancelMigration()
                        } label: {
                            Text("Confirm Cancel", bundle: .module)
                        }
                    } message: {
                        Text("Cancelling stops the migration and returns all moved files to the original location.", bundle: .module)
                    }
                }
            } else {
                HStack(spacing: DesignTokens.Spacing.sm) {
                    AppButton(
                        String(localized: "Retry", bundle: .module),
                        style: .primary,
                        size: .small
                    ) {
                        prepareForRetry()
                        showConfirmation = true
                    }

                    AppButton(
                        String(localized: "Give Up", bundle: .module),
                        style: .secondary,
                        size: .small
                    ) {
                        onDismiss()
                    }
                }
            }
        }
        .padding(.vertical, DesignTokens.Spacing.xs)
    }

    // 修改状态显示部分
    private var migrationStatusView: some View {
        AppCard(
            style: .subtle,
            cornerRadius: DesignTokens.Radius.sm,
            padding: EdgeInsets(
                top: DesignTokens.Spacing.sm,
                leading: DesignTokens.Spacing.md,
                bottom: DesignTokens.Spacing.sm,
                trailing: DesignTokens.Spacing.md
            ),
            showShadow: false
        ) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Migration Status", bundle: .module)
                    .font(DesignTokens.Typography.bodyEmphasized)
                    .foregroundStyle(appTheme.textPrimary)

                if migrationCompleted {
                    Text(completionMessage.isEmpty ? Self.completionMessage(shouldMigrate: true) : completionMessage)
                        .font(DesignTokens.Typography.body)
                        .foregroundStyle(appTheme.success)
                } else if migrationCancelled {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Migration Cancelled", bundle: .module)
                            .font(DesignTokens.Typography.body)
                            .foregroundStyle(appTheme.warning)

                        AppButton(
                            String(localized: "Retry Migration", bundle: .module),
                            style: .primary,
                            size: .small
                        ) {
                            prepareForRetry()
                            showConfirmation = true
                        }
                    }
                } else if errorMessage != nil {
                    // 失败时给出完整恢复指引：确认位置未被改动、说明文件在哪儿、
                    // 再列下一步；只甩一行原始错误用户无从判断该做什么。
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Migration failed", bundle: .module)
                            .font(DesignTokens.Typography.bodyEmphasized)
                            .foregroundStyle(appTheme.error)

                        Text(errorAlertMessage)
                            .font(DesignTokens.Typography.caption1)
                            .foregroundStyle(appTheme.textSecondary)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    Text(cancellationRequested ? "Cancelling..." : "Migrating...", bundle: .module)
                        .font(DesignTokens.Typography.body)
                        .foregroundStyle(appTheme.info)
                }

                if !migrationCancelled {
                    ProgressView(value: migrationProgress)
                        .tint(appTheme.primary)
                        .padding(.top, 4)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }
}
