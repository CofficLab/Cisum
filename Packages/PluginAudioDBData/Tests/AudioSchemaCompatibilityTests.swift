import Foundation
import SwiftData
import Testing
@testable import PluginAudioDBData

/// 回归：版本化之前创建的库必须还能被版本化容器原样打开。
@Suite(.serialized)
struct AudioSchemaCompatibilityTests {
    @Test
    func unversionedStoreOpensWithVersionedSchemaAndKeepsAudios() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AudioSchema-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let databaseURL = directory.appendingPathComponent("audio.db")
        let legacySchema = Schema([AudioModel.self])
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
            context.insert(AudioModel(directory.appendingPathComponent("Legacy.mp3")))
            try context.save()
        }

        let container = try AudioConfigRepo.getContainer(databaseURL: databaseURL)
        let context = ModelContext(container)
        let audios = try context.fetch(AudioModel.descriptorAll)

        #expect(audios.count == 1)
        #expect(audios.first?.url.lastPathComponent == "Legacy.mp3")
    }
}
