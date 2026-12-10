import Foundation
import Testing
@testable import CisumProviderStorage

@Suite("插件数据目录迁移")
struct PluginDataDirectoryMigrationTests {
    /// 迁移只在「旧目录存在且新目录不存在」时发生。
    @Test
    func migratesLegacyDirectoryWhenCurrentIsMissing() throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let legacy = root.appendingPathComponent("legacy", isDirectory: true)
        let current = root.appendingPathComponent("PluginX", isDirectory: true)
        try FileManager.default.createDirectory(at: legacy, withIntermediateDirectories: true)
        let payload = legacy.appendingPathComponent("data.db")
        try Data("payload".utf8).write(to: payload)

        let migrated = PluginDataDirectoryMigration.migrate(from: legacy, to: current)

        #expect(migrated)
        #expect(!FileManager.default.fileExists(atPath: legacy.path))
        #expect(FileManager.default.fileExists(atPath: current.path))
        // 旧目录里的内容必须一起搬过去，否则用户会看到数据消失。
        #expect(FileManager.default.fileExists(atPath: current.appendingPathComponent("data.db").path))
    }

    /// 新目录已存在时不迁移：宁可留下孤儿旧目录，也不覆盖用户的新数据。
    @Test
    func skipsWhenCurrentDirectoryAlreadyExists() throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let legacy = root.appendingPathComponent("legacy", isDirectory: true)
        let current = root.appendingPathComponent("PluginX", isDirectory: true)
        try FileManager.default.createDirectory(at: legacy, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: current, withIntermediateDirectories: true)
        let currentPayload = current.appendingPathComponent("data.db")
        try Data("new".utf8).write(to: currentPayload)

        let migrated = PluginDataDirectoryMigration.migrate(from: legacy, to: current)

        #expect(!migrated)
        #expect(FileManager.default.fileExists(atPath: legacy.path))
        // 新目录的内容必须保持原样。
        #expect(try Data(contentsOf: currentPayload) == Data("new".utf8))
    }

    /// 旧目录不存在时直接返回，不报错。
    @Test
    func skipsWhenLegacyDirectoryIsMissing() throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let legacy = root.appendingPathComponent("missing", isDirectory: true)
        let current = root.appendingPathComponent("PluginX", isDirectory: true)

        let migrated = PluginDataDirectoryMigration.migrate(from: legacy, to: current)

        #expect(!migrated)
        #expect(!FileManager.default.fileExists(atPath: current.path))
    }

    /// 链式迁移：目录名改过多轮时，从**最早**的历史目录一路搬到当前目录。
    ///
    /// 这是插件 id 从「类型名」改为「反向 DNS」后的真实场景：
    /// `audio` → `AudioDBDataPlugin` → `com.coffic.cisum.plugin.audio-db-data`。
    @Test
    func migratesFromEarliestLegacyDirectoryInChain() throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let earliest = root.appendingPathComponent("audio", isDirectory: true)
        try FileManager.default.createDirectory(at: earliest, withIntermediateDirectories: true)
        try Data("old".utf8).write(to: earliest.appendingPathComponent("audio.db"))

        let pluginID = "com.coffic.cisum.plugin.audio-db-data"
        let current = root.appendingPathComponent(pluginID, isDirectory: true)

        let migrated = PluginDataDirectoryMigration.migrate(
            legacyDirectoryNames: ["audio", "AudioDBDataPlugin"],
            pluginID: pluginID,
            dataRootDirectory: root
        )

        #expect(migrated)
        #expect(!FileManager.default.fileExists(atPath: earliest.path))
        #expect(FileManager.default.fileExists(atPath: current.path))
        #expect(FileManager.default.fileExists(atPath: current.appendingPathComponent("audio.db").path))
    }

    /// 链式迁移：中间那轮的历史目录存在时，也应被搬到当前目录。
    @Test
    func migratesFromIntermediateLegacyDirectoryInChain() throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let intermediate = root.appendingPathComponent("AudioDBDataPlugin", isDirectory: true)
        try FileManager.default.createDirectory(at: intermediate, withIntermediateDirectories: true)
        try Data("mid".utf8).write(to: intermediate.appendingPathComponent("audio.db"))

        let pluginID = "com.coffic.cisum.plugin.audio-db-data"
        let current = root.appendingPathComponent(pluginID, isDirectory: true)

        let migrated = PluginDataDirectoryMigration.migrate(
            legacyDirectoryNames: ["audio", "AudioDBDataPlugin"],
            pluginID: pluginID,
            dataRootDirectory: root
        )

        #expect(migrated)
        #expect(!FileManager.default.fileExists(atPath: intermediate.path))
        #expect(FileManager.default.fileExists(atPath: current.appendingPathComponent("audio.db").path))
    }

    /// 链式迁移：所有历史目录都不存在时，什么都不做。
    @Test
    func chainMigrationIsNoOpWhenNoLegacyDirectoryExists() throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let pluginID = "com.coffic.cisum.plugin.audio-db-data"
        let migrated = PluginDataDirectoryMigration.migrate(
            legacyDirectoryNames: ["audio", "AudioDBDataPlugin"],
            pluginID: pluginID,
            dataRootDirectory: root
        )

        #expect(!migrated)
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent(pluginID).path))
    }

    /// 链式迁移：新目录已有内容时，不动任何历史目录。
    @Test
    func chainMigrationSkipsWhenCurrentDirectoryHasContent() throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let legacy = root.appendingPathComponent("audio", isDirectory: true)
        try FileManager.default.createDirectory(at: legacy, withIntermediateDirectories: true)
        try Data("old".utf8).write(to: legacy.appendingPathComponent("audio.db"))

        let pluginID = "com.coffic.cisum.plugin.audio-db-data"
        let current = root.appendingPathComponent(pluginID, isDirectory: true)
        try FileManager.default.createDirectory(at: current, withIntermediateDirectories: true)
        try Data("new".utf8).write(to: current.appendingPathComponent("audio.db"))

        let migrated = PluginDataDirectoryMigration.migrate(
            legacyDirectoryNames: ["audio", "AudioDBDataPlugin"],
            pluginID: pluginID,
            dataRootDirectory: root
        )

        #expect(!migrated)
        #expect(FileManager.default.fileExists(atPath: legacy.path))
        // 新目录的内容必须保持原样。
        #expect(
            try Data(contentsOf: current.appendingPathComponent("audio.db")) == Data("new".utf8)
        )
    }

    /// 旧路径是文件而不是目录时不迁移。
    @Test
    func skipsWhenLegacyPathIsAFile() throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let legacy = root.appendingPathComponent("legacy")
        let current = root.appendingPathComponent("PluginX", isDirectory: true)
        try Data("file".utf8).write(to: legacy)

        let migrated = PluginDataDirectoryMigration.migrate(from: legacy, to: current)

        #expect(!migrated)
        #expect(FileManager.default.fileExists(atPath: legacy.path))
    }

    /// 目标目录枚举失败时必须视为「未知」：不能删除，也不能把旧目录搬进去。
    ///
    /// 回归 #139：旧实现把 `contentsOfDirectory` 的错误吞成空数组，
    /// 于是一个装满用户数据的目录被当作空壳删除。
    @Test
    func destinationListingFailureNeverDeletesPopulatedDirectory() throws {
        // root 会绕过目录读权限，权限型用例在 root 下无意义。
        guard geteuid() != 0 else { return }

        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let legacy = root.appendingPathComponent("legacy", isDirectory: true)
        try FileManager.default.createDirectory(at: legacy, withIntermediateDirectories: true)
        try Data("old".utf8).write(to: legacy.appendingPathComponent("data.db"))

        let current = root.appendingPathComponent("PluginX", isDirectory: true)
        try FileManager.default.createDirectory(at: current, withIntermediateDirectories: true)
        let currentPayload = current.appendingPathComponent("data.db")
        try Data("new".utf8).write(to: currentPayload)

        try FileManager.default.setAttributes(
            [.posixPermissions: 0o000],
            ofItemAtPath: current.path
        )
        defer {
            try? FileManager.default.setAttributes(
                [.posixPermissions: 0o755],
                ofItemAtPath: current.path
            )
        }

        let migrated = PluginDataDirectoryMigration.migrate(from: legacy, to: current)

        #expect(!migrated)
        #expect(FileManager.default.fileExists(atPath: legacy.path))
        #expect(FileManager.default.fileExists(atPath: current.path))
        // 恢复权限后确认用户数据仍在原处。
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755],
            ofItemAtPath: current.path
        )
        #expect(try Data(contentsOf: currentPayload) == Data("new".utf8))
    }

    /// 空的旧目录没有可搬的数据：跳过它，继续迁移更旧的一份。
    @Test
    func chainSkipsEmptyNewestLegacyDirectoryAndMigratesOlder() throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let newest = root.appendingPathComponent("AudioDBDataPlugin", isDirectory: true)
        try FileManager.default.createDirectory(at: newest, withIntermediateDirectories: true)

        let oldest = root.appendingPathComponent("audio", isDirectory: true)
        try FileManager.default.createDirectory(at: oldest, withIntermediateDirectories: true)
        try Data("old".utf8).write(to: oldest.appendingPathComponent("audio.db"))

        let pluginID = "com.coffic.cisum.plugin.audio-db-data"
        let current = root.appendingPathComponent(pluginID, isDirectory: true)

        let migrated = PluginDataDirectoryMigration.migrate(
            legacyDirectoryNames: ["audio", "AudioDBDataPlugin"],
            pluginID: pluginID,
            dataRootDirectory: root
        )

        #expect(migrated)
        #expect(!FileManager.default.fileExists(atPath: oldest.path))
        #expect(FileManager.default.fileExists(atPath: current.appendingPathComponent("audio.db").path))
    }

    /// 多个旧目录同时存在时，迁移最新的一份，而不是最旧的一份。
    ///
    /// 回归 #140：旧实现从最旧开始、搬到第一个就返回，结果最新的数据
    /// 永久留在孤儿目录里。更旧的目录保留原样（不删除、不合并），
    /// 避免过期数据覆盖新数据。
    @Test
    func chainMigratesNewestLegacyDirectoryWhenSeveralExist() throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let oldest = root.appendingPathComponent("audio", isDirectory: true)
        try FileManager.default.createDirectory(at: oldest, withIntermediateDirectories: true)
        try Data("old".utf8).write(to: oldest.appendingPathComponent("audio.db"))

        let newest = root.appendingPathComponent("AudioDBDataPlugin", isDirectory: true)
        try FileManager.default.createDirectory(at: newest, withIntermediateDirectories: true)
        try Data("new".utf8).write(to: newest.appendingPathComponent("audio.db"))

        let pluginID = "com.coffic.cisum.plugin.audio-db-data"
        let current = root.appendingPathComponent(pluginID, isDirectory: true)

        let migrated = PluginDataDirectoryMigration.migrate(
            legacyDirectoryNames: ["audio", "AudioDBDataPlugin"],
            pluginID: pluginID,
            dataRootDirectory: root
        )

        #expect(migrated)
        #expect(!FileManager.default.fileExists(atPath: newest.path))
        #expect(try Data(contentsOf: current.appendingPathComponent("audio.db")) == Data("new".utf8))
        // 更旧的目录保留原样。
        #expect(FileManager.default.fileExists(atPath: oldest.path))
        #expect(try Data(contentsOf: oldest.appendingPathComponent("audio.db")) == Data("old".utf8))
    }

    /// 目标是空壳目录（已证明为空）时仍应迁移：先移除空壳再搬入。
    @Test
    func migratesIntoProvablyEmptyDestination() throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let legacy = root.appendingPathComponent("legacy", isDirectory: true)
        try FileManager.default.createDirectory(at: legacy, withIntermediateDirectories: true)
        try Data("old".utf8).write(to: legacy.appendingPathComponent("data.db"))

        let current = root.appendingPathComponent("PluginX", isDirectory: true)
        try FileManager.default.createDirectory(at: current, withIntermediateDirectories: true)

        let migrated = PluginDataDirectoryMigration.migrate(from: legacy, to: current)

        #expect(migrated)
        #expect(!FileManager.default.fileExists(atPath: legacy.path))
        #expect(try Data(contentsOf: current.appendingPathComponent("data.db")) == Data("old".utf8))
    }
}

private func temporaryRoot() throws -> URL {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("ProviderStorageTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    return root
}
