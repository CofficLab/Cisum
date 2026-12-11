import Foundation
import SwiftData
import Testing
import ProviderBookData
@testable import ProviderBook

/// 回归：版本化之前创建的库必须还能被版本化容器原样打开。
///
/// 已有用户的 `books.db` 是旧代码（无 `VersionedSchema`）创建的；
/// 换成版本化 schema 后如果打不开，就等于把所有用户的书库变成空库。
@Suite(.serialized)
struct BookSchemaCompatibilityTests {
    @Test
    func unversionedStoreOpensWithVersionedSchemaAndKeepsBooks() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("BookSchema-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let databaseURL = directory.appendingPathComponent("books.db")
        let legacySchema = Schema([BookModel.self, BookState.self])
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
            context.insert(BookModel(url: directory.appendingPathComponent("Legacy.m4b")))
            try context.save()
        }

        let container = try BookConfig.getContainer(pluginDirectory: directory)
        let context = ModelContext(container)
        let books = try context.fetch(BookModel.descriptorAll)

        #expect(books.count == 1)
        #expect(books.first?.url.lastPathComponent == "Legacy.m4b")
    }
}
