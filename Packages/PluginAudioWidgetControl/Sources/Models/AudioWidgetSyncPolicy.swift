import Foundation

/// Widget 数据同步策略：决定「写什么」与「什么时候可以写」。
enum AudioWidgetSyncPolicy {
    /// 无播放内容时写入的标题（与 `WidgetData.empty` 保持一致）。
    static let idleTitle = "Not Playing"
    static let artist = "Cisum"

    static func title(for url: URL) -> String {
        url.deletingPathExtension().lastPathComponent
    }

    /// 封面读取是异步的：曲目在读取期间被换掉时丢弃这次结果，
    /// 避免把旧封面写到新曲目上。
    static func shouldApply(requestedAsset: URL, currentAsset: URL?) -> Bool {
        guard let currentAsset else { return false }
        return requestedAsset.isSameFileLocation(as: currentAsset)
    }
}
