import Foundation

/// 条目离开「正在下载」结果集时的完成判定。
///
/// 离开结果集有四种原因：下载完成、失败、被取消、被删除。只有系统明确报告
/// 内容已在本地时才能补发 100%；其余情况必须视为**未完成**，并清空进度账本——
/// 否则失败的文件会在 UI 上一直显示为已下载，且重试时单调合并会吞掉新进度。
enum CloudDownloadRemovalPolicy {
    /// 纯判定：便于单元测试直接覆盖状态矩阵。
    static func isDownloadComplete(
        downloadingStatus: URLUbiquitousItemDownloadingStatus?,
        hasDownloadingError: Bool
    ) -> Bool {
        guard !hasDownloadingError else { return false }

        switch downloadingStatus {
        case .current, .downloaded: return true
        // `.notDownloaded` 与「读不到状态」（条目已被删除 / 磁盘不可读）都不得谎报完成。
        case .notDownloaded: return false
        default: return false
        }
    }

    /// 综合条目属性与磁盘两侧的状态判定是否下载完成。
    ///
    /// 磁盘读数优先：通知里的 `NSMetadataItem` 是离开那一刻的快照，可能仍带着
    /// 下载中的旧状态；磁盘才是当前真值。
    static func isDownloadComplete(item: NSMetadataItem, url: URL) -> Bool {
        let itemError = item.value(forAttribute: NSMetadataUbiquitousItemDownloadingErrorKey) != nil
        let itemStatus = downloadingStatus(
            from: item.value(forAttribute: NSMetadataUbiquitousItemDownloadingStatusKey)
        )

        let errorKey = URLResourceKey(rawValue: "NSURLUbiquitousItemDownloadingErrorKey")
        let values = try? url.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey, errorKey])

        return isDownloadComplete(
            downloadingStatus: values?.ubiquitousItemDownloadingStatus ?? itemStatus,
            hasDownloadingError: itemError || values?.allValues[errorKey] != nil
        )
    }

    /// 查询属性用的字符串状态 → `URLUbiquitousItemDownloadingStatus`。
    private static func downloadingStatus(from attribute: Any?) -> URLUbiquitousItemDownloadingStatus? {
        guard let raw = attribute as? String else { return nil }

        switch raw {
        case NSMetadataUbiquitousItemDownloadingStatusCurrent: return .current
        case NSMetadataUbiquitousItemDownloadingStatusDownloaded: return .downloaded
        case NSMetadataUbiquitousItemDownloadingStatusNotDownloaded: return .notDownloaded
        default: return nil
        }
    }
}
