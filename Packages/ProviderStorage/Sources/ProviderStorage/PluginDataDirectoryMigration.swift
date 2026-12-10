import Foundation
import OSLog

/// 插件数据目录迁移工具。
///
/// 插件的数据目录名从「业务化命名」（`audio`、`books_db`、`FileLog` …）
/// 一路演进到「反向 DNS」（`com.coffic.cisum.plugin.audio-db-data`）。
/// 目录名变了，旧目录里的数据就必须搬到新目录，否则用户会看到数据「凭空消失」。
///
/// ## 迁移语义
///
/// - **新目录为空或不存在时才迁移**。新目录里已经有内容说明新布局已经
///   跑过（或用户已有数据），此时不动任何东西——宁可留下一个孤儿旧目录，
///   也不要覆盖用户的新数据。
/// - **无法证明目标为空时绝不删除**。枚举目标目录失败（权限、I/O 错误）
///   时把状态视为「未知」，跳过本次迁移并记日志，而不是当作空目录清掉。
/// - **失败不抛错，下次启动重试**。迁移失败不阻塞启动；旧目录保持原样，
///   每次启动都会重新尝试，直到成功或目标目录出现内容。
/// - **多个旧目录同时存在时优先最新的一份**。历史目录名按「从旧到新」
///   登记；从新到旧挑第一个有内容的旧目录迁移，避免把过期数据搬过去，
///   却把用户最新的一份永久遗留在孤儿目录里。
///
/// ## 目录存在性的陷阱
///
/// 迁移必须在目标目录被创建**之前**执行。`pluginDataDirectory(for:)` 会创建
/// 目录，若先用它拿到目标路径，「新目录是否已存在」的判断就永远为真，
/// 迁移永远不执行——旧目录原地留下，新目录变成空壳，App 读到的是空数据。
/// 因此这里统一用「只解析路径」的方式计算目标路径，插件不要自己拼。
public enum PluginDataDirectoryMigration {
    private static let logger = Logger(
        subsystem: "com.coffic.cisum",
        category: "plugin-data-directory-migration"
    )
    /// 把历史目录迁移到当前插件目录。
    ///
    /// - Parameters:
    ///   - legacyDirectoryNames: 历史目录名，按时间**从旧到新**排列。
    ///   - pluginID: 当前插件 id（新目录名 = 插件 id）。
    ///   - dataRootDirectory: 数据根目录（插件目录直接位于其下）。
    /// - Returns: 迁移是否实际执行。
    @discardableResult
    public static func migrate(
        legacyDirectoryNames: [String],
        pluginID: String,
        dataRootDirectory: URL
    ) -> Bool {
        let currentDirectory = dataRootDirectory
            .appendingPathComponent(pluginID, isDirectory: true)

        switch destinationState(of: currentDirectory) {
        case .populated, .unreadable:
            return false
        case .missing, .empty:
            break
        }

        // 历史目录名按「从旧到新」登记。多个同时存在时，最新的一份才是
        // 用户当前的进度：从新到旧挑第一个有内容的旧目录迁移。空壳旧目录
        // 没有可搬的数据，跳过它继续尝试更旧的一份。
        for legacyName in legacyDirectoryNames.reversed() {
            let legacyDirectory = dataRootDirectory
                .appendingPathComponent(legacyName, isDirectory: true)
            guard isPopulatedDirectory(legacyDirectory) else { continue }
            return migrate(from: legacyDirectory, to: currentDirectory)
        }
        return false
    }

    /// 把 `legacyDirectory` 迁移到 `currentDirectory`。
    ///
    /// - Parameters:
    ///   - legacyDirectory: 旧目录（不存在则直接返回）。
    ///   - currentDirectory: 新目录（已有内容或无法读取则跳过）。
    /// - Returns: 迁移是否实际执行。
    @discardableResult
    public static func migrate(
        from legacyDirectory: URL,
        to currentDirectory: URL
    ) -> Bool {
        let fm = FileManager.default

        var legacyIsDirectory: ObjCBool = false
        guard fm.fileExists(atPath: legacyDirectory.path, isDirectory: &legacyIsDirectory),
              legacyIsDirectory.boolValue else {
            return false
        }

        switch destinationState(of: currentDirectory) {
        case .populated:
            // 新目录已有内容 → 跳过，避免覆盖用户的新数据。
            return false
        case .unreadable:
            // 无法证明目标为空：宁可跳过，也绝不能删除可能装着用户数据的目录。
            return false
        case .missing:
            return move(legacyDirectory, to: currentDirectory)
        case .empty:
            // 目标目录可能已被创建成空壳（见上方说明）：已证明为空，先移除再搬。
            do {
                try fm.removeItem(at: currentDirectory)
            } catch {
                logger.error(
                    "Removing empty destination \(currentDirectory.path, privacy: .public) failed: \(error.localizedDescription, privacy: .public)"
                )
                return false
            }
            return move(legacyDirectory, to: currentDirectory)
        }
    }

    private static func move(_ legacyDirectory: URL, to currentDirectory: URL) -> Bool {
        do {
            try FileManager.default.moveItem(at: legacyDirectory, to: currentDirectory)
            return true
        } catch {
            // 迁移失败不阻塞启动：旧目录保持原样，下次启动重试。
            logger.error(
                "Moving \(legacyDirectory.path, privacy: .public) to \(currentDirectory.path, privacy: .public) failed: \(error.localizedDescription, privacy: .public)"
            )
            return false
        }
    }

    private enum DestinationState {
        case missing
        case empty
        case populated
        /// 目录存在但无法枚举：不能把它当作空目录处理。
        case unreadable
    }

    private static func destinationState(of directory: URL) -> DestinationState {
        let fm = FileManager.default
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: directory.path, isDirectory: &isDirectory) else {
            return .missing
        }
        // 同名文件不是可迁移目标，也绝不能被删除。
        guard isDirectory.boolValue else { return .populated }

        do {
            let contents = try fm.contentsOfDirectory(atPath: directory.path)
            return contents.isEmpty ? .empty : .populated
        } catch {
            logger.error(
                "Listing destination \(directory.path, privacy: .public) failed; skipping migration: \(error.localizedDescription, privacy: .public)"
            )
            return .unreadable
        }
    }

    /// 目录是否存在且包含内容。空壳目录（无内容）不算。
    private static func isPopulatedDirectory(_ directory: URL) -> Bool {
        let fm = FileManager.default
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: directory.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            return false
        }
        guard let contents = try? fm.contentsOfDirectory(atPath: directory.path) else {
            logger.error(
                "Listing legacy \(directory.path, privacy: .public) failed; skipping it"
            )
            return false
        }
        return !contents.isEmpty
    }
}
