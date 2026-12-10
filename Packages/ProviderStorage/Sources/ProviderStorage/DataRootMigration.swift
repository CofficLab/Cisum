import Foundation
import OSLog

/// 数据根目录的整根迁移。
///
/// 数据根目录名带主版本号（`db_production_v4`）。版本号变化会让 App 落到一个
/// 全新的空目录：存储位置配置、曲库、书籍进度、点赞全部「消失」——数据其实
/// 还在旧根里，但没有任何代码会去看它。3.x 时代的根甚至没有版本号
/// （`db_production`），同样落在视线之外。
///
/// 本迁移在 `StorageProvider` 解析出当前根之后、任何插件打开自己的目录之前
/// 执行：把更早的根（无版本号的和更老版本号的）逐项**合并**进当前根。
///
/// ## 语义
///
/// - **当前根里的条目优先级最高**：同名条目已存在时跳过，绝不覆盖。
/// - **多个旧根按版本从新到旧合并**：冲突时更新的旧根胜出，更老的只填补空缺。
/// - **只搬、不删非空旧根**：旧根搬空后才移除；仍有冲突残留时保留原样，
///   宁可留下可见的孤儿目录，也不丢任何数据。
/// - **失败不阻塞启动**：记录日志，下次启动重试；枚举失败绝不当成空目录。
public enum DataRootMigration {
    private static let logger = Logger(
        subsystem: "com.coffic.cisum",
        category: "data-root-migration"
    )

    /// 把历史数据根合并进 `databaseRoot`。
    ///
    /// `databaseRoot` 可以不存在；本方法会先创建它。
    ///
    /// - Returns: 是否至少搬动了一个条目。
    @discardableResult
    public static func migrateLegacyRoots(
        into databaseRoot: URL,
        fileManager: FileManager = .default
    ) -> Bool {
        do {
            try fileManager.createDirectory(at: databaseRoot, withIntermediateDirectories: true)
        } catch {
            logger.error(
                "Creating data root \(databaseRoot.path, privacy: .public) failed: \(error.localizedDescription, privacy: .public)"
            )
            return false
        }

        let candidates = legacyRoots(for: databaseRoot, fileManager: fileManager)
        var migratedAnything = false
        for legacyRoot in candidates {
            migratedAnything = merge(legacyRoot, into: databaseRoot, fileManager: fileManager) || migratedAnything
        }
        return migratedAnything
    }

    /// 找到与当前根同环境、且更早的历史根，按「从新到旧」排序。
    static func legacyRoots(for databaseRoot: URL, fileManager: FileManager = .default) -> [URL] {
        let parent = databaseRoot.deletingLastPathComponent()
        let currentName = databaseRoot.lastPathComponent
        guard let current = parseRootName(currentName) else { return [] }

        guard let siblings = try? fileManager.contentsOfDirectory(
            at: parent,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            logger.error("Listing \(parent.path, privacy: .public) failed; skipping data root migration")
            return []
        }

        var versioned: [(version: Int, url: URL)] = []
        var unversioned: [URL] = []
        for sibling in siblings {
            guard let parsed = parseRootName(sibling.lastPathComponent),
                  parsed.environment == current.environment,
                  sibling.standardizedFileURL != databaseRoot.standardizedFileURL else {
                continue
            }
            var isDirectory: ObjCBool = false
            guard fileManager.fileExists(atPath: sibling.path, isDirectory: &isDirectory),
                  isDirectory.boolValue else { continue }

            switch parsed.version {
            case let .some(version):
                guard version < current.majorVersion else { continue }
                versioned.append((version, sibling))
            case .none:
                unversioned.append(sibling)
            }
        }

        // 从新到旧：冲突条目由较新的旧根提供；无版本号的根最老，最后合并。
        let sortedVersioned = versioned
            .sorted { $0.version > $1.version }
            .map(\.url)
        return sortedVersioned + unversioned
    }

    struct RootName {
        let environment: String
        /// `nil` 表示无版本号的历史命名（3.x 及更早）。
        let version: Int?
        let majorVersion: Int
    }

    /// 解析 `db_<env>` 或 `db_<env>_v<N>`；其它名称返回 `nil`。
    static func parseRootName(_ name: String) -> RootName? {
        let parts = name.split(separator: "_")
        guard parts.count == 2 || parts.count == 3, parts[0] == "db" else { return nil }
        let environment = String(parts[1])
        guard parts.count == 2 else {
            guard let version = Int(parts[2].dropFirst()), parts[2].hasPrefix("v") else { return nil }
            return RootName(environment: environment, version: version, majorVersion: version)
        }
        return RootName(environment: environment, version: nil, majorVersion: 0)
    }

    /// 把 `legacyRoot` 里当前根缺失的条目搬过去；搬空的旧根随后移除。
    ///
    /// - Returns: 是否至少搬动了一个条目。
    private static func merge(_ legacyRoot: URL, into databaseRoot: URL, fileManager: FileManager) -> Bool {
        let entries: [String]
        do {
            entries = try fileManager.contentsOfDirectory(atPath: legacyRoot.path)
        } catch {
            logger.error(
                "Listing legacy data root \(legacyRoot.path, privacy: .public) failed; skipping it"
            )
            return false
        }

        var movedAnything = false
        for entry in entries where entry != ".DS_Store" {
            let source = legacyRoot.appendingPathComponent(entry)
            let destination = databaseRoot.appendingPathComponent(entry)
            if fileManager.fileExists(atPath: destination.path) {
                // 当前根已有同名条目：保留当前数据，不覆盖。
                continue
            }
            do {
                try fileManager.moveItem(at: source, to: destination)
                movedAnything = true
            } catch {
                logger.error(
                    "Moving \(source.path, privacy: .public) to \(destination.path, privacy: .public) failed: \(error.localizedDescription, privacy: .public)"
                )
            }
        }

        removeIfEmpty(legacyRoot, fileManager: fileManager)
        return movedAnything
    }

    /// 旧根已经搬空（只省 `.DS_Store`）时移除；非空或无法枚举时原样保留。
    private static func removeIfEmpty(_ legacyRoot: URL, fileManager: FileManager) {
        guard let remaining = try? fileManager.contentsOfDirectory(atPath: legacyRoot.path) else { return }
        guard remaining.allSatisfy({ $0 == ".DS_Store" }) else { return }
        try? fileManager.removeItem(at: legacyRoot)
    }
}
