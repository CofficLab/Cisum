import Foundation
import OSLog

/// 一次迁移的变更日志。
///
/// 迁移是「逐项搬文件」的多步操作，文件系统没有跨多项的事务。为了让失败、
/// 取消、崩溃都能回到一致状态，每次变更**先写日志再执行**：
///
/// - 文件搬走前记下「从哪到哪」（含符号链接的原始指向）；
/// - 删除搬空的源目录前记下目录路径；
/// - 全部搬完并校验通过后记下 `verified`。
///
/// 日志用 NDJSON 追加写，每行一条记录，写完立即 `synchronize()` 落盘。
/// 崩溃最多留下半行，读取时丢弃无法解码的行即可。
struct MigrationJournal: Equatable, Sendable {
    struct Header: Codable, Equatable, Sendable {
        var id: UUID
        var sourceRoot: String
        var targetRoot: String
        var createdTargetRoot: Bool
        var createdAt: Date
    }

    struct Move: Codable, Equatable, Sendable {
        var source: String
        var target: String
        /// 源是符号链接时的原始指向；回滚时据此把链接原样恢复，
        /// 而不是留下一个被解引用后的普通文件。
        var symlinkDestination: String?
    }

    enum RecordType: String, Codable, Sendable {
        case header
        case move
        case removeDirectory
        case verified
    }

    struct Record: Codable, Equatable, Sendable {
        var type: RecordType
        var header: Header?
        var move: Move?
        var path: String?
    }

    var header: Header
    var moves: [Move] = []
    var removedDirectories: [String] = []
    var isVerified = false
}

/// 追加写迁移日志。
///
/// 只在迁移线程上使用；`journal` 与文件内容保持同步，
/// 供失败路径在同一进程内直接回滚，无需重新读盘。
final class MigrationJournalWriter {
    static let fileName = "migration-journal.ndjson"

    let fileURL: URL
    private(set) var journal: MigrationJournal
    private var handle: FileHandle?

    init(
        directory: URL,
        sourceRoot: URL,
        targetRoot: URL,
        createdTargetRoot: Bool
    ) throws {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        fileURL = directory.appendingPathComponent(Self.fileName, isDirectory: false)
        if fileManager.fileExists(atPath: fileURL.path) {
            try fileManager.removeItem(at: fileURL)
        }
        guard fileManager.createFile(atPath: fileURL.path, contents: nil) else {
            throw CocoaError(.fileWriteUnknown)
        }

        handle = try FileHandle(forWritingTo: fileURL)
        let header = MigrationJournal.Header(
            id: UUID(),
            sourceRoot: sourceRoot.path,
            targetRoot: targetRoot.path,
            createdTargetRoot: createdTargetRoot,
            createdAt: Date()
        )
        journal = MigrationJournal(header: header)
        try write(MigrationJournal.Record(type: .header, header: header))
    }

    func recordMove(from source: URL, to target: URL) throws {
        let move = MigrationJournal.Move(
            source: source.path,
            target: target.path,
            symlinkDestination: try? FileManager.default.destinationOfSymbolicLink(atPath: source.path)
        )
        try write(MigrationJournal.Record(type: .move, move: move))
        journal.moves.append(move)
    }

    func recordRemovedDirectory(_ directory: URL) throws {
        try write(MigrationJournal.Record(type: .removeDirectory, path: directory.path))
        journal.removedDirectories.append(directory.path)
    }

    func markVerified() throws {
        try write(MigrationJournal.Record(type: .verified))
        journal.isVerified = true
    }

    func close() {
        try? handle?.close()
        handle = nil
    }

    func delete() {
        close()
        try? FileManager.default.removeItem(at: fileURL)
    }

    private func write(_ record: MigrationJournal.Record) throws {
        guard let handle else { throw CocoaError(.fileWriteUnknown) }
        var line = try JSONEncoder().encode(record)
        line.append(0x0A)
        try handle.write(contentsOf: line)
        try handle.synchronize()
    }
}

/// 读取 / 删除迁移日志。
enum MigrationJournalStore {
    static func load(from directory: URL) -> MigrationJournal? {
        let url = directory.appendingPathComponent(MigrationJournalWriter.fileName, isDirectory: false)
        guard let data = try? Data(contentsOf: url) else { return nil }

        var journal: MigrationJournal?
        // 崩溃可能截断最后一行：解码失败的行直接跳过，其余照常应用。
        for line in data.split(separator: 0x0A) where !line.isEmpty {
            guard let record = try? JSONDecoder().decode(
                MigrationJournal.Record.self,
                from: Data(line)
            ) else { continue }

            switch record.type {
            case .header:
                guard let header = record.header else { return nil }
                journal = MigrationJournal(header: header)
            case .move:
                if let move = record.move {
                    journal?.moves.append(move)
                }
            case .removeDirectory:
                if let path = record.path {
                    journal?.removedDirectories.append(path)
                }
            case .verified:
                journal?.isVerified = true
            }
        }
        return journal
    }

    static func delete(in directory: URL) {
        let url = directory.appendingPathComponent(MigrationJournalWriter.fileName, isDirectory: false)
        try? FileManager.default.removeItem(at: url)
    }
}

/// 按日志逆序撤销一次迁移。
///
/// 回滚必须**幂等**：崩溃后重放、或日志写完后变更尚未执行时，都要得出正确结果。
/// 规则以源路径为准——源还在说明这一项没搬走（或跨卷复制未完成），
/// 只清理目标副本；源不在才把目标搬回来。
enum MigrationRollback {
    struct Report: Equatable, Sendable {
        var restoredFiles = 0
        var removedTargetCopies = 0
        var recreatedDirectories = 0
        var failures: [String] = []

        var succeeded: Bool { failures.isEmpty }
    }

    static func rollback(_ journal: MigrationJournal) -> Report {
        var report = Report()
        let fileManager = FileManager.default

        // 先重建被删掉的源目录（逆序：先父后子），否则搬回文件时父目录不存在。
        for path in journal.removedDirectories.reversed() {
            do {
                try fileManager.createDirectory(
                    at: URL(fileURLWithPath: path, isDirectory: true),
                    withIntermediateDirectories: true
                )
                report.recreatedDirectories += 1
            } catch {
                report.failures.append("\(path): \(error.localizedDescription)")
            }
        }

        for move in journal.moves.reversed() {
            let source = URL(fileURLWithPath: move.source)
            let target = URL(fileURLWithPath: move.target)
            let sourceExists = pathExists(source)
            let targetExists = pathExists(target)

            do {
                switch (sourceExists, targetExists) {
                case (true, true):
                    // 跨卷复制完成但源尚未删除：目标只是副本，丢弃它。
                    try fileManager.removeItem(at: target)
                    report.removedTargetCopies += 1
                case (false, true):
                    try fileManager.createDirectory(
                        at: source.deletingLastPathComponent(),
                        withIntermediateDirectories: true
                    )
                    if let symlinkDestination = move.symlinkDestination {
                        // 迁移时符号链接被复制成了普通文件；恢复链接本身。
                        try fileManager.removeItem(at: target)
                        try fileManager.createSymbolicLink(
                            at: source,
                            withDestinationURL: URL(
                                fileURLWithPath: symlinkDestination,
                                relativeTo: source.deletingLastPathComponent()
                            )
                        )
                    } else {
                        try fileManager.moveItem(at: target, to: source)
                    }
                    report.restoredFiles += 1
                case (true, false):
                    // 日志已写、变更未执行。
                    break
                case (false, false):
                    report.failures.append("\(move.source) -> \(move.target): both ends missing")
                }
            } catch {
                report.failures.append("\(move.source): \(error.localizedDescription)")
            }
        }

        if journal.header.createdTargetRoot {
            let targetRoot = URL(fileURLWithPath: journal.header.targetRoot, isDirectory: true)
            if let contents = try? fileManager.contentsOfDirectory(
                at: targetRoot,
                includingPropertiesForKeys: nil
            ), contents.isEmpty {
                try? fileManager.removeItem(at: targetRoot)
            }
        }

        return report
    }

    static func pathExists(_ url: URL) -> Bool {
        if FileManager.default.fileExists(atPath: url.path) {
            return true
        }
        return (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) != nil
    }
}

/// 启动时 / 开始新迁移前处理遗留日志。
enum MigrationRecovery {
    enum Outcome: Equatable, Sendable {
        case nothingToDo
        /// 迁移已提交（目标就是当前库），只需收尾删除日志。
        case finalizedCommittedMigration
        case rolledBack(restoredFiles: Int)
        case failed(String)
    }

    /// - Parameters:
    ///   - journalDirectory: 日志目录。
    ///   - isTargetActive: 判断日志记录的目标根是否就是当前生效的存储根。
    ///     已提交的迁移绝不能回滚，否则会把当前库搬走。
    static func recoverIfNeeded(
        journalDirectory: URL,
        isTargetActive: @Sendable (String) -> Bool
    ) -> Outcome {
        guard let journal = MigrationJournalStore.load(from: journalDirectory) else {
            return .nothingToDo
        }

        if journal.isVerified, isTargetActive(journal.header.targetRoot) {
            MigrationJournalStore.delete(in: journalDirectory)
            return .finalizedCommittedMigration
        }

        let report = MigrationRollback.rollback(journal)
        guard report.succeeded else {
            return .failed(report.failures.joined(separator: "; "))
        }
        MigrationJournalStore.delete(in: journalDirectory)
        return .rolledBack(restoredFiles: report.restoredFiles)
    }
}
