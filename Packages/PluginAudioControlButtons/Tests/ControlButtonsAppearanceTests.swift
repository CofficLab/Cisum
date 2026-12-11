import ProviderPlayback
import Testing
@testable import PluginAudioControlButtons

@Test func playPauseIconReflectsBusyThenPlayingState() {
    #expect(ControlButtonsAppearancePolicy.playPauseIconName(isPlaying: false, isBusy: false) == "play.fill")
    #expect(ControlButtonsAppearancePolicy.playPauseIconName(isPlaying: true, isBusy: false) == "pause.fill")
    // 载入/下载中变 ✕：点击含义是「取消挂起加载」，与播放状态无关。
    #expect(ControlButtonsAppearancePolicy.playPauseIconName(isPlaying: true, isBusy: true) == "xmark")
    #expect(ControlButtonsAppearancePolicy.playPauseIconName(isPlaying: false, isBusy: true) == "xmark")
}

@Test func playPauseAccessibilityLabelNamesTheCancelExitWhileBusy() {
    #expect(ControlButtonsAppearancePolicy.playPauseAccessibilityLabel(isPlaying: false, isBusy: false) == "Play")
    #expect(ControlButtonsAppearancePolicy.playPauseAccessibilityLabel(isPlaying: true, isBusy: false) == "Pause")
    #expect(ControlButtonsAppearancePolicy.playPauseAccessibilityLabel(isPlaying: true, isBusy: true) == "Cancel download")
    #expect(ControlButtonsAppearancePolicy.playPauseAccessibilityLabel(isPlaying: false, isBusy: true) == "Cancel download")
}

@Test func playModeIconsCoverAllFourModes() {
    #expect(ControlButtonsAppearancePolicy.playModeIconName(for: .sequence) == "music.note.list")
    #expect(ControlButtonsAppearancePolicy.playModeIconName(for: .loop) == "repeat.1")
    #expect(ControlButtonsAppearancePolicy.playModeIconName(for: .shuffle) == "shuffle")
    #expect(ControlButtonsAppearancePolicy.playModeIconName(for: .repeatAll) == "repeat")
}

@Test func playModeIsActiveExceptInSequence() {
    #expect(!ControlButtonsAppearancePolicy.isPlayModeActive(.sequence))
    #expect(ControlButtonsAppearancePolicy.isPlayModeActive(.loop))
    #expect(ControlButtonsAppearancePolicy.isPlayModeActive(.shuffle))
    #expect(ControlButtonsAppearancePolicy.isPlayModeActive(.repeatAll))
}
