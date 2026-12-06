import Foundation

/// 宿主注入的 Widget 数据写入口。
///
/// 插件包不能依赖 App target 的 `WidgetData`，由宿主在接线期注入真正实现；
/// 未注入时写入被丢弃，Widget 保持上一次的值。
public enum AudioWidgetDataHost {
    public typealias SaveWidgetData = @Sendable (String, String, Bool, Data?) -> Void

    private nonisolated(unsafe) static var saveWidgetDataHandler: SaveWidgetData = { _, _, _, _ in }

    public static func configure(saveWidgetData: @escaping SaveWidgetData) {
        saveWidgetDataHandler = saveWidgetData
    }

    static func saveWidgetData(title: String, artist: String, isPlaying: Bool, coverArt: Data?) {
        saveWidgetDataHandler(title, artist, isPlaying, coverArt)
    }
}
