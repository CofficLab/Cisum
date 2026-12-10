#if os(macOS)
import Foundation
import SwiftData
import Testing
@testable import PluginAudioCopy

/// 回归：版本化之前创建的库必须还能被版本化容器原样打开。
@Suite(.serialized)
struct CopyTaskSchemaCompatibilityTests {
    @Test
    func unversionedStoreOpensWithVersionedSchemaAndKeepsTasks() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("CopyTaskSchema-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let databaseURL = directory.appendingPathComponent("copy.db")
        let legacySchema = Schema([CopyTask.self])
        let legacyConfiguration = ModelConfiguration(
            schema: legacySchema,
            url: databaseURL,
            allowsSave: true,
            cloudKitDatabase: .none
        )

        do {
            let legacyContainer = try ModelContainer(
                for: legacySchema,
                configurations: [legacyConfiguration]
            )
            let context = ModelContext(legacyContainer)
            context.insert(CopyTask(
                bookmark: Data([0x01, 0x02]),
                destination: directory,
                originalFilename: "Legacy.mp3"
            ))
            try context.save()
        }

        let schema = Schema(versionedSchema: CopyTaskSchemaV1.self)
        let configuration = ModelConfiguration(
            schema: schema,
            url: databaseURL,
            allowsSave: true,
            cloudKitDatabase: .none
        )
        let container = try ModelContainer(
            for: schema,
            migrationPlan: CopyTaskMigrationPlan.self,
            configurations: [configuration]
        )
        let context = ModelContext(container)
        let tasks = try context.fetch(FetchDescriptor<CopyTask>())

        #expect(tasks.count == 1)
        #expect(tasks.first?.originalFilename == "Legacy.mp3")
    }
}
#endif
