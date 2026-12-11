import ProviderPlayback

/// 控制按钮组的外观决策：各状态显示什么图标、谁处于激活态。
///
/// 纯函数抽出便于单测；视觉呈现见 PlayerControlButton。
enum ControlButtonsAppearancePolicy {
    /// 播放键图标：载入/下载中变 ✕（点击含义是「取消挂起加载」），其余为播放/暂停。
    static func playPauseIconName(isPlaying: Bool, isBusy: Bool) -> String {
        if isBusy { return "xmark" }
        return isPlaying ? "pause.fill" : "play.fill"
    }

    static func playPauseAccessibilityLabel(isPlaying: Bool, isBusy: Bool) -> String {
        if isBusy { return "Cancel download" }
        return isPlaying ? "Pause" : "Play"
    }

    /// 播放模式图标：顺序 / 单曲循环 / 随机 / 全部循环。
    static func playModeIconName(for mode: PlaybackMode) -> String {
        switch mode {
        case .sequence: "music.note.list"
        case .loop: "repeat.1"
        case .shuffle: "shuffle"
        case .repeatAll: "repeat"
        }
    }

    /// 模式按钮激活态：顺序播放是关闭态，其余三种都算开启。
    static func isPlayModeActive(_ mode: PlaybackMode) -> Bool {
        mode != .sequence
    }
}
