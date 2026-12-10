import Foundation
import Testing
@testable import CisumProviderStorage

@Suite("数据根整根迁移")
struct DataRootMigrationTests {
    private func makeParent() throws -> URL {
        let parent = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        return parent
    }

    private func write(_ text: String, to url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    @Test func nameParsingOnlyAcceptsVersionedOrUnversionedRoots() {
        #expect(DataRootMigration.parseRootName("db_production_v4")?.environment == "production")
        #expect(DataRootMigration.parseRootName("db_production_v4")?.version == 4)
        #expect(DataRootMigration.parseRootName("db_production")?.environment == "production")
        #expect(DataRootMigration.parseRootName("db_production")?.version == nil)
        #expect(DataRootMigration.parseRootName("db_debug_v12")?.version == 12)
        #expect(DataRootMigration.parseRootName("db_production_vx") == nil)
        #expect(DataRootMigration.parseRootName("backups") == nil)
    }

    @Test func unversionedRootIsMergedIntoCurrentRoot() throws {
        let parent = try makeParent()
        defer { try? FileManager.default.removeItem(at: parent) }

        try write("audio", to: parent.appendingPathComponent("db_production/audio/audio.db"))
        try write("location", to: parent.appendingPathComponent("db_production/com.coffic.cisum.plugin.storage/storage-location.json"))

        let current = parent.appendingPathComponent("db_production_v4")
        let migrated = DataRootMigration.migrateLegacyRoots(into: current)

        #expect(migrated)
        #expect(FileManager.default.fileExists(atPath: current.appendingPathComponent("audio/audio.db").path))
        #expect(FileManager.default.fileExists(atPath: current.appendingPathComponent("com.coffic.cisum.plugin.storage/storage-location.json").path))
        // 3.x 的旧根被搬空后需要移除，避免下次启动重复合并。
        #expect(!FileManager.default.fileExists(atPath: parent.appendingPathComponent("db_production").path))
    }

    @Test func olderVersionedRootsAreMergedNewestFirst() throws {
        let parent = try makeParent()
        defer { try? FileManager.default.removeItem(at: parent) }

        try write("v2-order", to: parent.appendingPathComponent("db_production_v2/audio/order.txt"))
        try write("v3-order", to: parent.appendingPathComponent("db_production_v3/audio/order.txt"))
        try write("v2-only", to: parent.appendingPathComponent("db_production_v2/books/progress.txt"))

        let current = parent.appendingPathComponent("db_production_v4")
        DataRootMigration.migrateLegacyRoots(into: current)

        // 冲突条目由较新的旧根提供，较旧根只填补空缺。
        let order = try String(contentsOf: current.appendingPathComponent("audio/order.txt"), encoding: .utf8)
        #expect(order == "v3-order")
        #expect(FileManager.default.fileExists(atPath: current.appendingPathComponent("books/progress.txt").path))
    }

    @Test func currentRootEntriesAreNeverOverwritten() throws {
        let parent = try makeParent()
        defer { try? FileManager.default.removeItem(at: parent) }

        try write("legacy", to: parent.appendingPathComponent("db_production/audio/audio.db"))
        try write("current", to: parent.appendingPathComponent("db_production_v4/audio/audio.db"))

        DataRootMigration.migrateLegacyRoots(into: parent.appendingPathComponent("db_production_v4"))

        let text = try String(
            contentsOf: parent.appendingPathComponent("db_production_v4/audio/audio.db"),
            encoding: .utf8
        )
        #expect(text == "current")
        // 冲突残留让旧根非空：必须保留原样，不能删除用户数据。
        let legacyRoot = parent.appendingPathComponent("db_production")
        #expect(FileManager.default.fileExists(atPath: legacyRoot.appendingPathComponent("audio/audio.db").path))
    }

    @Test func migrationIsIdempotent() throws {
        let parent = try makeParent()
        defer { try? FileManager.default.removeItem(at: parent) }

        try write("likes", to: parent.appendingPathComponent("db_production/audio_like.db"))
        let current = parent.appendingPathComponent("db_production_v4")

        DataRootMigration.migrateLegacyRoots(into: current)
        let secondRun = DataRootMigration.migrateLegacyRoots(into: current)

        #expect(!secondRun)
        #expect(FileManager.default.fileExists(atPath: current.appendingPathComponent("audio_like.db").path))
    }

    @Test func otherEnvironmentRootsAreIgnored() throws {
        let parent = try makeParent()
        defer { try? FileManager.default.removeItem(at: parent) }

        try write("debug", to: parent.appendingPathComponent("db_debug/audio/audio.db"))
        let current = parent.appendingPathComponent("db_production_v4")

        let migrated = DataRootMigration.migrateLegacyRoots(into: current)

        #expect(!migrated)
        #expect(FileManager.default.fileExists(atPath: parent.appendingPathComponent("db_debug/audio/audio.db").path))
    }

    @Test func futureVersionRootsAreIgnored() throws {
        let parent = try makeParent()
        defer { try? FileManager.default.removeItem(at: parent) }

        try write("future", to: parent.appendingPathComponent("db_production_v9/audio/audio.db"))
        let current = parent.appendingPathComponent("db_production_v4")

        let migrated = DataRootMigration.migrateLegacyRoots(into: current)

        #expect(!migrated)
    }
}
