import Foundation

/// 重置存储位置失败。
enum ResetError: LocalizedError {
    /// 内核里没有可用的存储服务，重置没有发生。
    case storageUnavailable

    var errorDescription: String? {
        switch self {
        case .storageUnavailable:
            return String(localized: "Storage service is unavailable", bundle: .module)
        }
    }
}
