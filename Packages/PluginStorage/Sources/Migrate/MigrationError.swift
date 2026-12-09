import Foundation

enum MigrationError: LocalizedError {
    case sourceDirectoryNotFound
    case targetDirectoryNotFound
    case fileOperationFailed(String)
    case verificationFailed(String)
    case rollbackFailed(String)
    case migrationCancelled

    var errorDescription: String? {
        switch self {
        case .sourceDirectoryNotFound:
            return String(localized: "Source folder not found", bundle: .module)
        case .targetDirectoryNotFound:
            return String(localized: "Target folder not found", bundle: .module)
        case .fileOperationFailed(let message):
            return String(localized: "File operation failed: \(message)", bundle: .module)
        case .verificationFailed(let message):
            return String(localized: "Migration verification failed: \(message)", bundle: .module)
        case .rollbackFailed(let message):
            return String(
                localized: "Rolling back the migration failed: \(message). Files that were moved remain in the new location and will be restored automatically on next launch.",
                bundle: .module
            )
        case .migrationCancelled:
            return String(
                localized: "Migration was cancelled. All moved files were returned to the original location.",
                bundle: .module
            )
        }
    }
}
