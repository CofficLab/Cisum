import Foundation
import Testing
@testable import PluginStorage

// MARK: - 测试辅助

/// 在指定文件上失败 / 静默跳过的迁移管理器，用来模拟搬移中途出错。
private final class FailingMigrationManager: MigrationManager {
    enum Mode {
        /// 该文件搬移时直接抛错（模拟权限、IO 错误）。
        case throwOn(String)
        /// 该文件被静默跳过（源还在、目标没有），迁移末尾的完整性校验会发现。
        case skip(String)
    }

    private let mode: Mode

    init(mode: Mode, journalDirectory: URL) {
        self.mode = mode
        super.init(journalDirectory: journalDirectory)
    }

    override func migrateItem(from sourceFile: URL, to targetFile: URL) throws {
        switch mode {
        case .throwOn(let name):
            guard sourceFile.lastPathComponent == name else {
                return try super.migrateItem(from: sourceFile, to: targetFile)
            }
            throw CocoaError(.fileWriteNoPermission)
        case .skip(let name):
            guard sourceFile.lastPathComponent == name else {
                return try super.migrateItem(from: sourceFile, to: targetFile)
            }
            // 什么都不做：模拟搬运被意外遗漏。
        }
    }
}

private struct MigrationTestRoots {
    let root: URL
    let source: URL
    let target: URL
    let journalDirectory: URL

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        source = root.appendingPathComponent("source", isDirectory: true)
        target = root.appendingPathComponent("target", isDirectory: true)
        journalDirectory = root.appendingPathComponent("journal", isDirectory: true)
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
    }

    func cleanUp() {
        try? FileManager.default.removeItem(at: root)
    }

    var fileManager: FileManager { .default }
}

private func write(_ text: String, to url: URL) throws {
    try Data(text.utf8).write(to: url)
}

// MARK: - 失败 / 取消后的回滚

/// 回归 #148：中途失败后，已经搬走的文件必须回到源位置，而不是留在目标位置
/// 变成 App 永远扫不到的孤儿。
@Test func failedMoveRollsBackAlreadyMovedItems() throws {
    let roots = try MigrationTestRoots()
    defer { roots.cleanUp() }
    try write("a", to: roots.source.appendingPathComponent("a.mp3"))
    try write("b", to: roots.source.appendingPathComponent("b.mp3"))

    let manager = FailingMigrationManager(mode: .throwOn("b.mp3"), journalDirectory: roots.journalDirectory)
    #expect(throws: MigrationError.self) {
        try manager.migrate(
            from: roots.source,
            to: roots.target,
            progressCallback: nil,
            downloadProgressCallback: nil,
            verbose: false
        )
    }

    // 源必须完整：失败前搬走的 a.mp3 也要回来。
    #expect(roots.fileManager.fileExists(atPath: roots.source.appendingPathComponent("a.mp3").path))
    #expect(roots.fileManager.fileExists(atPath: roots.source.appendingPathComponent("b.mp3").path))
    // 本次创建的空目标目录应被删除。
    #expect(!roots.fileManager.fileExists(atPath: roots.target.path))
    // 日志收敛干净，不会影响下一次迁移。
    #expect(MigrationJournalStore.load(from: roots.journalDirectory) == nil)
}

/// 取消与失败走同一条恢复路径：已搬走的文件全部送回源位置。
@Test func cancellationAfterPartialMovesRestoresSource() throws {
    let roots = try MigrationTestRoots()
    defer { roots.cleanUp() }
    try write("a", to: roots.source.appendingPathComponent("a.mp3"))
    try write("b", to: roots.source.appendingPathComponent("b.mp3"))

    let manager = MigrationManager(journalDirectory: roots.journalDirectory)
    #expect(throws: MigrationError.self) {
        try manager.migrate(
            from: roots.source,
            to: roots.target,
            progressCallback: { progress, file in
                // 第一项搬完后（进度从 0 变为非 0 的那次回调）请求取消。
                if file == "a.mp3", progress > 0 {
                    manager.cancelMigration()
                }
            },
            downloadProgressCallback: nil,
            verbose: false
        )
    }

    #expect(roots.fileManager.fileExists(atPath: roots.source.appendingPathComponent("a.mp3").path))
    #expect(roots.fileManager.fileExists(atPath: roots.source.appendingPathComponent("b.mp3").path))
    #expect(!roots.fileManager.fileExists(atPath: roots.target.path))
    #expect(MigrationJournalStore.load(from: roots.journalDirectory) == nil)
}

/// 完整性校验发现遗漏（某项没搬走）时，已搬走的文件必须回滚、源数据保持完整。
@Test func verificationFailureRollsBackAndThrows() throws {
    let roots = try MigrationTestRoots()
    defer { roots.cleanUp() }
    try write("a", to: roots.source.appendingPathComponent("a.mp3"))
    try write("b", to: roots.source.appendingPathComponent("b.mp3"))

    let manager = FailingMigrationManager(mode: .skip("b.mp3"), journalDirectory: roots.journalDirectory)

    do {
        try manager.migrate(
            from: roots.source,
            to: roots.target,
            progressCallback: nil,
            downloadProgressCallback: nil,
            verbose: false
        )
        Issue.record("Expected verification failure")
    } catch let error as MigrationError {
        guard case .verificationFailed = error else {
            Issue.record("Expected verificationFailed, got \(error)")
            return
        }
    }

    #expect(try Data(contentsOf: roots.source.appendingPathComponent("a.mp3")) == Data("a".utf8))
    #expect(try Data(contentsOf: roots.source.appendingPathComponent("b.mp3")) == Data("b".utf8))
    #expect(!roots.fileManager.fileExists(atPath: roots.target.path))
    #expect(MigrationJournalStore.load(from: roots.journalDirectory) == nil)
}

/// 写入日志发生在搬移之前：搬移本身失败时，回滚看到「源还在、目标不在」，
/// 不做任何多余动作，也不会误删源文件。
@Test func journalWriteAheadDoesNotDisturbSourceWhenMoveFailsBeforeTouchingFiles() throws {
    let roots = try MigrationTestRoots()
    defer { roots.cleanUp() }
    try write("audio", to: roots.source.appendingPathComponent("track.mp3"))

    let manager = FailingMigrationManager(mode: .throwOn("track.mp3"), journalDirectory: roots.journalDirectory)
    #expect(throws: MigrationError.self) {
        try manager.migrate(
            from: roots.source,
            to: roots.target,
            progressCallback: nil,
            downloadProgressCallback: nil,
            verbose: false
        )
    }

    #expect(try Data(contentsOf: roots.source.appendingPathComponent("track.mp3")) == Data("audio".utf8))
    #expect(MigrationJournalStore.load(from: roots.journalDirectory) == nil)
}

/// 合并路径删除了搬空的源目录；回滚必须先重建目录再把文件搬回去。
@Test func rollbackRecreatesEmptiedMergeDirectories() throws {
    let roots = try MigrationTestRoots()
    defer { roots.cleanUp() }

    let sourceAudios = roots.source.appendingPathComponent("audios", isDirectory: true)
    let targetAudios = roots.target.appendingPathComponent("audios", isDirectory: true)
    try roots.fileManager.createDirectory(at: sourceAudios, withIntermediateDirectories: true)
    try roots.fileManager.createDirectory(at: targetAudios, withIntermediateDirectories: true)
    try write("migrated", to: sourceAudios.appendingPathComponent("song.mp3"))
    try write("existing", to: targetAudios.appendingPathComponent("other.mp3"))
    try write("fail", to: roots.source.appendingPathComponent("z-fail.mp3"))

    let manager = FailingMigrationManager(mode: .throwOn("z-fail.mp3"), journalDirectory: roots.journalDirectory)
    #expect(throws: MigrationError.self) {
        try manager.migrate(
            from: roots.source,
            to: roots.target,
            progressCallback: nil,
            downloadProgressCallback: nil,
            verbose: false
        )
    }

    // 合并完成后 source/audios 已被删除，回滚必须把它连同内容一起恢复。
    #expect(try Data(contentsOf: sourceAudios.appendingPathComponent("song.mp3")) == Data("migrated".utf8))
    #expect(!roots.fileManager.fileExists(atPath: targetAudios.appendingPathComponent("song.mp3").path))
    // 目标原有内容不受影响，目标目录本身也不是本次创建的，必须保留。
    #expect(try Data(contentsOf: targetAudios.appendingPathComponent("other.mp3")) == Data("existing".utf8))
}

// MARK: - 提交 / 收尾

/// 迁移成功但位置未提交前，日志必须保留在盘上；提交成功后收尾删除。
@Test func verifiedJournalIsKeptUntilCommitThenDeleted() throws {
    let roots = try MigrationTestRoots()
    defer { roots.cleanUp() }
    try write("audio", to: roots.source.appendingPathComponent("track.mp3"))

    let manager = MigrationManager(journalDirectory: roots.journalDirectory)
    try manager.migrate(
        from: roots.source,
        to: roots.target,
        progressCallback: nil,
        downloadProgressCallback: nil,
        verbose: false
    )

    let journal = MigrationJournalStore.load(from: roots.journalDirectory)
    #expect(journal?.isVerified == true)

    manager.completeMigration()
    #expect(MigrationJournalStore.load(from: roots.journalDirectory) == nil)
    #expect(roots.fileManager.fileExists(atPath: roots.target.appendingPathComponent("track.mp3").path))
}

/// 提交存储位置失败时，`rollbackMigration()` 必须把文件全部搬回源位置。
@Test func rollbackMigrationRestoresFilesAfterFailedCommit() throws {
    let roots = try MigrationTestRoots()
    defer { roots.cleanUp() }
    try write("audio", to: roots.source.appendingPathComponent("track.mp3"))
    try roots.fileManager.createDirectory(at: roots.target, withIntermediateDirectories: true)

    let manager = MigrationManager(journalDirectory: roots.journalDirectory)
    try manager.migrate(
        from: roots.source,
        to: roots.target,
        progressCallback: nil,
        downloadProgressCallback: nil,
        verbose: false
    )

    try manager.rollbackMigration()

    #expect(try Data(contentsOf: roots.source.appendingPathComponent("track.mp3")) == Data("audio".utf8))
    #expect(!roots.fileManager.fileExists(atPath: roots.target.appendingPathComponent("track.mp3").path))
    // 目标是预先存在的空目录，回滚不能顺手删掉它。
    #expect(roots.fileManager.fileExists(atPath: roots.target.path))
    #expect(MigrationJournalStore.load(from: roots.journalDirectory) == nil)
}

/// 符号链接在回滚后应恢复成链接本身，而不是留下被解引用后的普通文件。
@Test func rollbackRestoresSymlinkedFilesAsLinks() throws {
    let roots = try MigrationTestRoots()
    defer { roots.cleanUp() }

    let external = roots.root.appendingPathComponent("external", isDirectory: true)
    try roots.fileManager.createDirectory(at: external, withIntermediateDirectories: true)
    let realFile = external.appendingPathComponent("real.mp3")
    try write("audio", to: realFile)
    let link = roots.source.appendingPathComponent("linked.mp3")
    try roots.fileManager.createSymbolicLink(at: link, withDestinationURL: realFile)

    let manager = MigrationManager(journalDirectory: roots.journalDirectory)
    try manager.migrate(
        from: roots.source,
        to: roots.target,
        progressCallback: nil,
        downloadProgressCallback: nil,
        verbose: false
    )
    try manager.rollbackMigration()

    #expect((try? roots.fileManager.destinationOfSymbolicLink(atPath: link.path)) != nil)
    #expect(roots.fileManager.fileExists(atPath: realFile.path))
    #expect(!roots.fileManager.fileExists(atPath: roots.target.appendingPathComponent("linked.mp3").path))
}

// MARK: - 崩溃恢复

/// 模拟崩溃后重启：未提交的迁移必须自动回滚，库恢复完整。
@Test func crashRecoveryRollsBackUncommittedMigration() throws {
    let roots = try MigrationTestRoots()
    defer { roots.cleanUp() }
    try write("a", to: roots.source.appendingPathComponent("a.mp3"))
    try write("b", to: roots.source.appendingPathComponent("b.mp3"))

    let manager = MigrationManager(journalDirectory: roots.journalDirectory)
    try manager.migrate(
        from: roots.source,
        to: roots.target,
        progressCallback: nil,
        downloadProgressCallback: nil,
        verbose: false
    )
    // 不调用 completeMigration()，等同提交前进程被杀。

    let outcome = MigrationRecovery.recoverIfNeeded(
        journalDirectory: roots.journalDirectory,
        isTargetActive: { _ in false }
    )

    guard case .rolledBack(let restoredFiles) = outcome else {
        Issue.record("Expected rolledBack, got \(outcome)")
        return
    }
    #expect(restoredFiles == 2)
    #expect(roots.fileManager.fileExists(atPath: roots.source.appendingPathComponent("a.mp3").path))
    #expect(roots.fileManager.fileExists(atPath: roots.source.appendingPathComponent("b.mp3").path))
    #expect(!roots.fileManager.fileExists(atPath: roots.target.path))
    #expect(MigrationJournalStore.load(from: roots.journalDirectory) == nil)
}

/// 迁移已经提交（目标就是当前存储位置）但日志没来得及删：重启只收尾，绝不回滚。
@Test func crashRecoveryFinalizesCommittedMigrationWithoutRollingBack() throws {
    let roots = try MigrationTestRoots()
    defer { roots.cleanUp() }
    try write("audio", to: roots.source.appendingPathComponent("track.mp3"))

    let manager = MigrationManager(journalDirectory: roots.journalDirectory)
    try manager.migrate(
        from: roots.source,
        to: roots.target,
        progressCallback: nil,
        downloadProgressCallback: nil,
        verbose: false
    )

    let outcome = MigrationRecovery.recoverIfNeeded(
        journalDirectory: roots.journalDirectory,
        isTargetActive: { $0 == roots.target.path }
    )

    #expect(outcome == .finalizedCommittedMigration)
    #expect(roots.fileManager.fileExists(atPath: roots.target.appendingPathComponent("track.mp3").path))
    #expect(!roots.fileManager.fileExists(atPath: roots.source.appendingPathComponent("track.mp3").path))
    #expect(MigrationJournalStore.load(from: roots.journalDirectory) == nil)
}

/// 没有日志时恢复是空操作。
@Test func recoveryIsNoOpWithoutJournal() throws {
    let roots = try MigrationTestRoots()
    defer { roots.cleanUp() }

    #expect(
        MigrationRecovery.recoverIfNeeded(
            journalDirectory: roots.journalDirectory,
            isTargetActive: { _ in false }
        ) == .nothingToDo
    )
}

// MARK: - 日志与校验清单

/// 日志是 NDJSON：崩溃截断的半行要被忽略，前面的记录照常生效。
@Test func journalStoreIgnoresTruncatedTrailingLine() throws {
    let roots = try MigrationTestRoots()
    defer { roots.cleanUp() }
    try roots.fileManager.createDirectory(at: roots.journalDirectory, withIntermediateDirectories: true)

    let journalURL = roots.journalDirectory.appendingPathComponent(MigrationJournalWriter.fileName)
    let header = MigrationJournal.Header(
        id: UUID(),
        sourceRoot: roots.source.path,
        targetRoot: roots.target.path,
        createdTargetRoot: true,
        createdAt: Date()
    )
    let headerLine = try JSONEncoder().encode(MigrationJournal.Record(type: .header, header: header))
    let moveLine = try JSONEncoder().encode(
        MigrationJournal.Record(
            type: .move,
            move: .init(
                source: roots.source.appendingPathComponent("a.mp3").path,
                target: roots.target.appendingPathComponent("a.mp3").path,
                symlinkDestination: nil
            )
        )
    )
    var data = Data()
    data.append(headerLine)
    data.append(0x0A)
    data.append(moveLine)
    data.append(0x0A)
    data.append(contentsOf: Array("{\"type\":\"move\",\"move\":{\"sou".utf8))
    try data.write(to: journalURL)

    let journal = MigrationJournalStore.load(from: roots.journalDirectory)
    #expect(journal?.header.id == header.id)
    #expect(journal?.moves.count == 1)
    #expect(journal?.isVerified == false)
}

/// 校验清单统计文件数与字节数，跳过 `.DS_Store`，符号链接按目标内容计。
@Test func inventoryCountsFilesBytesAndResolvesSymlinks() throws {
    let roots = try MigrationTestRoots()
    defer { roots.cleanUp() }

    let folder = roots.source.appendingPathComponent("album", isDirectory: true)
    try roots.fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
    try write("12345", to: folder.appendingPathComponent("a.mp3"))
    try write("123", to: folder.appendingPathComponent("b.mp3"))
    try write("ignored", to: folder.appendingPathComponent(".DS_Store"))

    let external = roots.root.appendingPathComponent("external.mp3")
    try write("1234", to: external)
    try roots.fileManager.createSymbolicLink(
        at: folder.appendingPathComponent("linked.mp3"),
        withDestinationURL: external
    )

    let inventory = MigrationManager.inventory(of: folder)
    #expect(inventory.fileCount == 3)
    #expect(inventory.totalBytes == Int64(5 + 3 + 4))
}
