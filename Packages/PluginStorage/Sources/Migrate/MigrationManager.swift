import MagicKit
import Foundation
import LumiUI
import OSLog

typealias ProgressCallback = (Double, String) -> Void
typealias DownloadProgressCallback = (String, FileStatus.DownloadStatus) -> Void

class MigrationManager: ObservableObject, SuperLog, SuperThread, @unchecked Sendable {
    static let emoji: String = "👵"

    /// 迁移日志默认目录。
    ///
    /// 放在应用专属支持目录：它必须独立于源卷和目标卷——数据搬走一半时
    /// 两端都可能不可读，日志不能跟着一起失联。
    nonisolated static var defaultJournalDirectory: URL {
        MagicApp.getAppSpecificSupportDirectory()
            .appendingPathComponent("MigrationJournal", isDirectory: true)
    }

    let journalDirectory: URL

    /// 已校验、等待提交存储位置的迁移日志。
    ///
    /// 迁移的全部文件都已在目标位置时，这里保留一份日志：
    /// 提交成功 → `completeMigration()` 收尾删除；
    /// 提交失败 → `rollbackMigration()` 把文件全部搬回原位置。
    private var pendingJournal: MigrationJournalWriter?

    private let cancellationLock = NSLock()
    private var cancellationRequested = false

    init(journalDirectory: URL = MigrationManager.defaultJournalDirectory) {
        self.journalDirectory = journalDirectory
    }

    var isCancelled: Bool {
        cancellationLock.lock()
        let value = cancellationRequested
        cancellationLock.unlock()
        return value
    }

    func cancelMigration() {
        cancellationLock.lock()
        cancellationRequested = true
        cancellationLock.unlock()
    }

    func resetCancellation() {
        cancellationLock.lock()
        cancellationRequested = false
        cancellationLock.unlock()
    }

    func migrate(
        from sourceRoot: URL,
        to targetRoot: URL,
        progressCallback: ProgressCallback?,
        downloadProgressCallback: DownloadProgressCallback?,
        verbose: Bool
    ) throws {
        os_log(.info, "\(self.t)Starting migration task")

        let targetRootExistedBeforeMigration = FileManager.default.fileExists(atPath: targetRoot.path)

        do {
            if Self.resolvedStandardizedPath(for: sourceRoot) == Self.resolvedStandardizedPath(for: targetRoot) {
                progressCallback?(1.0, "")
                os_log(.info, "\(self.t)Source and target directories are the same, skipping migration")
                return
            }
            guard !Self.isTargetNestedInSource(sourceRoot: sourceRoot, targetRoot: targetRoot) else {
                throw MigrationError.fileOperationFailed(String(localized: "Target folder cannot be inside the source folder", bundle: .module))
            }

            // 上一次被中断的迁移必须先恢复到一致状态，否则新日志会覆盖回滚依据。
            try recoverInterruptedMigration()

            // Get all files and filter out .DS_Store.
            var files = try FileManager.default.contentsOfDirectory(
                at: sourceRoot,
                includingPropertiesForKeys: nil
            ).filter { $0.lastPathComponent != ".DS_Store" }

            files.sort { $0.lastPathComponent < $1.lastPathComponent }
            os_log(.info, "\(self.t)Found \(files.count) files to migrate, excluding .DS_Store")

            try FileManager.default.createDirectory(
                at: targetRoot,
                withIntermediateDirectories: true
            )
            os_log(.info, "\(self.t)Created target directory")

            guard !files.isEmpty else {
                progressCallback?(1.0, "")
                os_log(.info, "\(self.t)Source directory is empty, migration completed")
                return
            }

            try migrateFiles(
                files,
                sourceRoot: sourceRoot,
                targetRoot: targetRoot,
                targetRootExistedBeforeMigration: targetRootExistedBeforeMigration,
                progressCallback: progressCallback,
                downloadProgressCallback: downloadProgressCallback,
                verbose: verbose
            )

            os_log(.info, "\(self.t)Keeping source directory")
            os_log(.info, "\(self.t)Migration completed, processed \(files.count) files")
        } catch {
            os_log(.error, "\(self.t)Migration error: \(error.localizedDescription)")
            Self.removeEmptyTargetDirectoryCreatedForFailedMigration(
                targetRoot,
                targetRootExistedBeforeMigration: targetRootExistedBeforeMigration
            )
            if let migrationError = error as? MigrationError {
                throw migrationError
            } else {
                throw MigrationError.fileOperationFailed(error.localizedDescription)
            }
        }

        os_log(.info, "\(self.t)Migration task finished")
    }

    // MARK: - Commit / rollback

    /// 存储位置提交成功后收尾：删除已校验的日志。
    func completeMigration() {
        pendingJournal?.delete()
        pendingJournal = nil
    }

    /// 存储位置提交失败时调用：按日志把已迁移的文件全部搬回原位置。
    ///
    /// 回滚失败时保留日志，下次启动会用同一份日志重试恢复。
    func rollbackMigration() throws {
        guard let journal = pendingJournal else { return }
        pendingJournal = nil

        let report = MigrationRollback.rollback(journal.journal)
        guard report.succeeded else {
            journal.close()
            throw MigrationError.rollbackFailed(report.failures.joined(separator: "; "))
        }
        journal.delete()
    }

    private func migrateFiles(
        _ files: [URL],
        sourceRoot: URL,
        targetRoot: URL,
        targetRootExistedBeforeMigration: Bool,
        progressCallback: ProgressCallback?,
        downloadProgressCallback: DownloadProgressCallback?,
        verbose: Bool
    ) throws {
        let journal = try MigrationJournalWriter(
            directory: journalDirectory,
            sourceRoot: sourceRoot,
            targetRoot: targetRoot,
            createdTargetRoot: !targetRootExistedBeforeMigration
        )

        do {
            for (index, sourceFile) in files.enumerated() {
                try throwIfCancelled()

                let fileName = sourceFile.lastPathComponent

                os_log(.info, "\(self.t)Migrating file: \(fileName) (\(index + 1)/\(files.count))")

                progressCallback?(Double(index) / Double(files.count), fileName)

                try throwIfCancelled()

                try prepareForMigration(
                    sourceFile,
                    downloadProgressCallback: downloadProgressCallback
                )

                try throwIfCancelled()

                do {
                    try migrateItemLogged(sourceFile, in: targetRoot, journal: journal)
                    progressCallback?(Double(index + 1) / Double(files.count), fileName)
                } catch {
                    os_log(.error, "\(self.t)Migration failed: \(fileName) - \(error.localizedDescription)")
                    // 取消必须原样上抛；校验失败已经携带了具体原因。
                    if let migrationError = error as? MigrationError,
                       case .migrationCancelled = migrationError {
                        throw migrationError
                    }
                    if let migrationError = error as? MigrationError,
                       case .verificationFailed = migrationError {
                        throw migrationError
                    }
                    throw MigrationError.fileOperationFailed("\(fileName): \(error.localizedDescription)")
                }
            }

            try throwIfCancelled()

            let leftovers = try FileManager.default.contentsOfDirectory(atPath: sourceRoot.path)
                .filter { $0 != ".DS_Store" }
            guard leftovers.isEmpty else {
                throw MigrationError.verificationFailed(
                    String(
                        localized: "Source folder still contains \(leftovers.count) item(s) after migration",
                        bundle: .module
                    )
                )
            }

            try journal.markVerified()
            journal.close()
            pendingJournal = journal
        } catch {
            // 任何中断都逆序撤回已完成的变更，保证源位置仍是完整的一份数据。
            let report = MigrationRollback.rollback(journal.journal)
            if report.succeeded {
                journal.delete()
            } else {
                journal.close()
                throw MigrationError.rollbackFailed(report.failures.joined(separator: "; "))
            }

            if let migrationError = error as? MigrationError {
                throw migrationError
            }
            throw MigrationError.fileOperationFailed(error.localizedDescription)
        }
    }

    private func throwIfCancelled() throws {
        if isCancelled {
            os_log(.info, "\(self.t)Migration task was canceled")
            throw MigrationError.migrationCancelled
        }
    }

    /// 搬一项（或并入同名目录），并在动手前把变更写进日志。
    private func migrateItemLogged(
        _ sourceFile: URL,
        in targetRoot: URL,
        journal: MigrationJournalWriter
    ) throws {
        if let existingDirectory = Self.existingDirectory(matching: sourceFile, in: targetRoot) {
            try mergeDirectory(from: sourceFile, into: existingDirectory, journal: journal)
            os_log(.info, "\(self.t)Merged directory into existing target: \(sourceFile.lastPathComponent)")
            return
        }

        let expected = Self.inventory(of: sourceFile)
        let targetFile = uniqueDestination(for: sourceFile, in: targetRoot)
        try journal.recordMove(from: sourceFile, to: targetFile)
        try migrateItem(from: sourceFile, to: targetFile)

        let actual = Self.inventory(of: targetFile)
        guard actual == expected else {
            throw MigrationError.verificationFailed(
                "\(sourceFile.lastPathComponent): expected \(expected), found \(actual)"
            )
        }

        os_log(.info, "\(self.t)Migrated successfully: \(sourceFile.lastPathComponent) -> \(targetFile.lastPathComponent)")
    }

    static func isTargetNestedInSource(sourceRoot: URL, targetRoot: URL) -> Bool {
        let sourcePath = resolvedStandardizedPath(for: sourceRoot)
        let targetPath = resolvedStandardizedPath(for: targetRoot)

        return targetPath != sourcePath && targetPath.hasPrefix(childPrefix(for: sourcePath))
    }

    static func resolvedStandardizedPath(for url: URL) -> String {
        let fileManager = FileManager.default
        var existingAncestor = url
        var missingComponents: [String] = []

        while !fileManager.fileExists(atPath: existingAncestor.path),
              existingAncestor.path != existingAncestor.deletingLastPathComponent().path {
            missingComponents.insert(existingAncestor.lastPathComponent, at: 0)
            existingAncestor.deleteLastPathComponent()
        }

        var resolvedURL = existingAncestor.resolvingSymlinksInPath().standardizedFileURL
        for component in missingComponents {
            resolvedURL.appendPathComponent(component)
        }

        return resolvedURL.standardizedFileURL.path
    }

    private static func childPrefix(for parentPath: String) -> String {
        parentPath.hasSuffix("/") ? parentPath : parentPath + "/"
    }

    private static func removeEmptyTargetDirectoryCreatedForFailedMigration(
        _ targetRoot: URL,
        targetRootExistedBeforeMigration: Bool
    ) {
        guard !targetRootExistedBeforeMigration else {
            return
        }

        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: targetRoot.path, isDirectory: &isDirectory),
              isDirectory.boolValue,
              let contents = try? FileManager.default.contentsOfDirectory(at: targetRoot, includingPropertiesForKeys: nil),
              contents.isEmpty else {
            return
        }

        try? FileManager.default.removeItem(at: targetRoot)
    }

    private func recoverInterruptedMigration() throws {
        guard let stale = MigrationJournalStore.load(from: journalDirectory) else { return }

        os_log(.info, "\(self.t)Found unfinished migration journal; rolling it back before starting")
        let report = MigrationRollback.rollback(stale)
        guard report.succeeded else {
            throw MigrationError.rollbackFailed(report.failures.joined(separator: "; "))
        }
        MigrationJournalStore.delete(in: journalDirectory)
    }

    private func prepareForMigration(
        _ sourceFile: URL,
        downloadProgressCallback: DownloadProgressCallback?
    ) throws {
        if sourceFile.isFolder {
            for child in fileDescendants(of: sourceFile) {
                try ensureLocalAvailability(
                    for: child,
                    displayName: sourceFile.lastPathComponent,
                    downloadProgressCallback: downloadProgressCallback
                )
            }
        } else {
            try ensureLocalAvailability(
                for: sourceFile,
                displayName: sourceFile.lastPathComponent,
                downloadProgressCallback: downloadProgressCallback
            )
        }
    }

    private func fileDescendants(of folder: URL) -> AnySequence<URL> {
        guard let enumerator = FileManager.default.enumerator(
            at: folder,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return AnySequence([])
        }

        return AnySequence {
            AnyIterator {
                while let url = enumerator.nextObject() as? URL {
                    if !url.isFolder {
                        return url
                    }
                }

                return nil
            }
        }
    }

    private func ensureLocalAvailability(
        for url: URL,
        displayName: String,
        downloadProgressCallback: DownloadProgressCallback?
    ) throws {
        downloadProgressCallback?(displayName, .downloading(progress: url.getDownloadProgressSnapshot()))
        try url.ensureLocalAvailabilitySync()
        downloadProgressCallback?(displayName, .local)
    }

    /// 实际搬运一项。符号链接按内容复制成普通文件（外部目标保持不动）。
    func migrateItem(from sourceFile: URL, to targetFile: URL) throws {
        let resolvedSource = sourceFile.resolvingSymlinksInPath().standardizedFileURL
        let standardizedSource = sourceFile.standardizedFileURL

        guard Self.representsSymlink(sourceFile),
              FileManager.default.fileExists(atPath: resolvedSource.path),
              resolvedSource.path != standardizedSource.path else {
            try FileManager.default.moveItem(at: sourceFile, to: targetFile)
            return
        }

        try FileManager.default.copyItem(at: resolvedSource, to: targetFile)
        try FileManager.default.removeItem(at: sourceFile)
    }

    /// 目标下已存在的同名目录；源不是普通目录时返回 `nil`（符号链接按文件处理）。
    private static func existingDirectory(matching sourceFile: URL, in directory: URL) -> URL? {
        guard sourceFile.isFolder, !representsSymlink(sourceFile) else { return nil }

        let candidate = directory.appendingPathComponent(sourceFile.lastPathComponent, isDirectory: true)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: candidate.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            return nil
        }

        return candidate
    }

    /// 把源目录的内容并入已存在的同名目标目录。
    ///
    /// 应用只扫描固定名字的仓库目录（`audios` / `audios_book` 等）。整体改名成
    /// `audios 2` 会让迁过去的媒体永远扫不到，因此同名目录必须**逐项并入**，
    /// 个别重名文件在目标目录内部改名，冲突名保留在可被扫描的目录里。
    private func mergeDirectory(
        from sourceDirectory: URL,
        into targetDirectory: URL,
        journal: MigrationJournalWriter
    ) throws {
        let children = try FileManager.default.contentsOfDirectory(
            at: sourceDirectory,
            includingPropertiesForKeys: nil
        )
        .filter { $0.lastPathComponent != ".DS_Store" }
        .sorted { $0.lastPathComponent < $1.lastPathComponent }

        for child in children {
            try throwIfCancelled()

            if let existingDirectory = Self.existingDirectory(matching: child, in: targetDirectory) {
                try mergeDirectory(from: child, into: existingDirectory, journal: journal)
                continue
            }

            let expected = Self.inventory(of: child)
            let destination = uniqueDestination(for: child, in: targetDirectory)
            try journal.recordMove(from: child, to: destination)
            try migrateItem(from: child, to: destination)

            let actual = Self.inventory(of: destination)
            guard actual == expected else {
                throw MigrationError.verificationFailed(
                    "\(child.lastPathComponent): expected \(expected), found \(actual)"
                )
            }
        }

        try removeEmptiedSourceDirectory(sourceDirectory, journal: journal)
    }

    /// 合并完成后删除已被搬空的源目录。
    ///
    /// 只在目录确实搬空时删除：留下任何未迁移的内容都属于迁移失败，绝不能
    /// 顺带把用户数据删掉。删除动作同样写进日志，回滚时据此重建目录。
    private func removeEmptiedSourceDirectory(
        _ directory: URL,
        journal: MigrationJournalWriter
    ) throws {
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: directory.path)
            .filter { $0 != ".DS_Store" }
        guard leftovers.isEmpty else {
            throw MigrationError.fileOperationFailed(
                "\(directory.lastPathComponent): source directory is not empty after merge"
            )
        }

        try journal.recordRemovedDirectory(directory)
        try FileManager.default.removeItem(at: directory)
    }

    private static func representsSymlink(_ url: URL) -> Bool {
        (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) != nil
    }

    /// 文件清单（文件数 + 总字节数），用于迁移前后的完整性校验。
    ///
    /// `.DS_Store` 不算迁移内容——迁移本身就会跳过它。
    struct Inventory: Equatable, CustomStringConvertible, Sendable {
        var fileCount = 0
        var totalBytes: Int64 = 0

        var description: String {
            "\(fileCount) file(s), \(totalBytes) byte(s)"
        }
    }

    static func inventory(of url: URL) -> Inventory {
        inventory(of: url, depth: 0)
    }

    private static func inventory(of url: URL, depth: Int) -> Inventory {
        let fileManager = FileManager.default

        // 符号链接按解析后的内容计：迁移会把链接复制成内容。
        if depth < 32,
           let destination = try? fileManager.destinationOfSymbolicLink(atPath: url.path) {
            let resolved = URL(
                fileURLWithPath: destination,
                relativeTo: url.deletingLastPathComponent()
            )
            return inventory(of: resolved, depth: depth + 1)
        }

        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
            return Inventory()
        }

        if !isDirectory.boolValue {
            let size = ((try? fileManager.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.int64Value ?? 0
            return Inventory(fileCount: 1, totalBytes: size)
        }

        var result = Inventory()
        guard let enumerator = fileManager.enumerator(at: url, includingPropertiesForKeys: nil) else {
            return result
        }

        for case let child as URL in enumerator {
            if child.lastPathComponent == ".DS_Store" {
                continue
            }

            if (try? fileManager.destinationOfSymbolicLink(atPath: child.path)) != nil {
                let nested = inventory(of: child, depth: depth + 1)
                result.fileCount += nested.fileCount
                result.totalBytes += nested.totalBytes
                continue
            }

            var childIsDirectory: ObjCBool = false
            guard fileManager.fileExists(atPath: child.path, isDirectory: &childIsDirectory),
                  !childIsDirectory.boolValue else {
                continue
            }

            let size = ((try? fileManager.attributesOfItem(atPath: child.path))?[.size] as? NSNumber)?.int64Value ?? 0
            result.fileCount += 1
            result.totalBytes += size
        }

        return result
    }

    private func uniqueDestination(for sourceFile: URL, in targetRoot: URL) -> URL {
        var isDirectory: ObjCBool = false
        FileManager.default.fileExists(atPath: sourceFile.path, isDirectory: &isDirectory)

        let sourceIsDirectory = isDirectory.boolValue
        let pathExtension = sourceIsDirectory ? "" : sourceFile.pathExtension
        let rawBaseName = sourceIsDirectory
            ? sourceFile.lastPathComponent
            : sourceFile.deletingPathExtension().lastPathComponent
        let baseName = rawBaseName.isEmpty ? "Migrated Item" : rawBaseName

        var candidate = destination(
            named: baseName,
            pathExtension: pathExtension,
            in: targetRoot,
            isDirectory: sourceIsDirectory
        )
        var suffix = 2

        while Self.pathExistsIncludingSymlink(candidate) {
            candidate = destination(
                named: "\(baseName) \(suffix)",
                pathExtension: pathExtension,
                in: targetRoot,
                isDirectory: sourceIsDirectory
            )
            suffix += 1
        }

        return candidate
    }

    private static func pathExistsIncludingSymlink(_ url: URL) -> Bool {
        if FileManager.default.fileExists(atPath: url.path) {
            return true
        }

        return (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) != nil
    }

    private func destination(
        named name: String,
        pathExtension: String,
        in directory: URL,
        isDirectory: Bool
    ) -> URL {
        let destination = directory.appendingPathComponent(name, isDirectory: isDirectory)
        guard !pathExtension.isEmpty else {
            return destination
        }

        return destination.appendingPathExtension(pathExtension)
    }
}
