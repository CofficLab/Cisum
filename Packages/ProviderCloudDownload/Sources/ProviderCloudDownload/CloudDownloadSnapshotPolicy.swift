import Foundation

/// 资源键快照 → 进度的纯判定。
///
/// 真实资源键读数在非 iCloud 环境无法构造（`isUbiquitousItem` 永远为 `false`），
/// 因此把判定与读取分开，让状态矩阵可以被单元测试直接覆盖。
///
/// 契约与 `CloudDownloadProviding.progress(for:)` 一致：**只有**已下载或非 iCloud
/// 文件返回 `1`；正在下载返回系统百分比的即时读数；其余（明确未下载 / 无法判定）
/// 一律返回 `0`——把 dataless 占位文件报成 100% 会让失败 / 被驱逐的文件在 UI 上
/// 一直显示为已下载。
enum CloudDownloadSnapshotPolicy {
    static func progress(
        isUbiquitousItem: Bool,
        downloadingStatus: URLUbiquitousItemDownloadingStatus?,
        isDownloading: Bool,
        percentDownloaded: Double?,
        fileExists: Bool
    ) -> Double {
        // 非 iCloud 文件不参与下载：本地存在即视为完成。
        guard isUbiquitousItem else { return fileExists ? 1 : 0 }

        // `.current` / `.downloaded` 表示内容已在本地，与 kit 的快照口径保持一致。
        if let downloadingStatus, downloadingStatus == .current || downloadingStatus == .downloaded {
            return 1
        }

        // 未在下载：`.notDownloaded` 与「读不到状态」都不得谎报完成。
        guard isDownloading else { return 0 }

        if let percentDownloaded, percentDownloaded > 0 {
            return CloudDownloadProgressPolicy.normalized(percentDownloaded / 100)
        }
        return 0
    }
}
