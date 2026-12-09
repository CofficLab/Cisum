import Foundation
import SwiftData
import Testing
@testable import PluginAudioLike

/// 回归：版本化之前创建的库必须还能被版本化容器原样打开。
@Suite(.serialized)
struct AudioLikeSchemaCompatibilityTests {
    @Test
    func unversionedStoreOpensWithVersionedSchemaAndKeepsLikes() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AudioLikeSchema-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let databaseURL = directory.appendingPathComponent("audio-like.db")
        let legacySchema = Schema([AudioLikeModel.self])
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
            context.insert(AudioLikeModel(
                audioId: "legacy-id",
                url: directory.appendingPathComponent("Legacy.mp3"),
                liked: true
            ))
            try context.save()
        }

        let schema = Schema(versionedSchema: AudioLikeSchemaV1.self)
        let configuration = ModelConfiguration(
            schema: schema,
            url: databaseURL,
            allowsSave: true,
            cloudKitDatabase: .none
        )
        let container = try ModelContainer(
            for: schema,
            migrationPlan: AudioLikeMigrationPlan.self,
            configurations: [configuration]
        )
        let context = ModelContext(container)
        let likes = try context.fetch(AudioLikeModel.descriptorAll)

        #expect(likes.count == 1)
        #expect(likes.first?.audioId == "legacy-id")
        #expect(likes.first?.liked == true)
    }
}
