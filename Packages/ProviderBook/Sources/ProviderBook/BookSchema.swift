import SwiftData

/// 书库当前的数据模型版本。
///
/// 单版本 + 空迁移计划：容器按版本登记，模型变更时新增 `V2` 并在
/// 迁移计划中补一个 `MigrationStage`，避免无版本漂移导致的静默换库。
enum BookSchemaV1: VersionedSchema {
    static var versionIdentifier: Schema.Version { .init(1, 0, 0) }

    static var models: [any PersistentModel.Type] { [BookModel.self, BookState.self] }
}

enum BookMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [BookSchemaV1.self] }

    static var stages: [MigrationStage] { [] }
}
