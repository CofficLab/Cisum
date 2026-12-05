import AVFoundation
import Combine
import XCTest
@testable import MagicPlayMan
import MagicKit

/// 旧播放请求的迟到结果不得落到用户新选的资源上。
///
/// 覆盖：
/// - #36：旧请求的 iCloud 下载失败不得清掉新请求的 item / 状态；
/// - #45：新选择必须立刻清零播放位置，而不是等下载与可播性校验结束；
/// - #52：旧 `stop()` 的异步完成不得覆盖更新的播放状态。
@MainActor
final class PlaybackStaleRequestTests: XCTestCase {
    override func tearDown() {
        ICloudDownloadControl.shared.reset()
        super.tearDown()
    }

    // MARK: - #36

    func testStaleICloudFailureDoesNotInterruptNewerPlayback() async throws {
        let folder = try makeTemporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }

        let pending = folder.appendingPathComponent("pending.mp3")
        try Data(repeating: 1, count: 1024).write(to: pending)
        let local = try makeSilentWAV(in: folder, named: "local.wav")

        ICloudDownloadControl.shared.override(PerAssetDownloader(neverCompletes: pending))
        ICloudDownloadControl.shared.overrideTimeout(1)

        let man = MagicPlayMan()
        var failures: [PlaybackState.PlaybackError] = []
        let handle = man.events.onPlaybackFailed.sink { failures.append($0) }
        defer { handle.cancel() }

        let staleRequest = Task {
            await man.play(pending, autoPlay: false, reason: "stale.icloud")
        }
        let reachedDownloading = await waitUntil { man.state.isDownloading }
        XCTAssertTrue(reachedDownloading, "未进入下载态，当前状态：\(man.state)")

        await man.play(local, autoPlay: false, reason: "newer.local")
        await staleRequest.value

        XCTAssertEqual(man.currentURL, local)
        XCTAssertFalse(man.state.isFailed, "旧请求的 iCloud 失败落到了新请求上：\(man.state)")
        XCTAssertTrue(failures.isEmpty, "旧请求发布了失败事件：\(failures)")
    }

    // MARK: - #45

    func testNewSelectionClearsPreviousPlaybackPositionWhileDownloading() async throws {
        let folder = try makeTemporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }

        let pending = folder.appendingPathComponent("pending.mp3")
        try Data(repeating: 1, count: 1024).write(to: pending)

        ICloudDownloadControl.shared.override(PerAssetDownloader(neverCompletes: pending))
        ICloudDownloadControl.shared.overrideTimeout(30)

        let man = MagicPlayMan()
        man.setCurrentURL(URL(fileURLWithPath: "/tmp/previous.mp3"))
        man.setDuration(120)
        man.setCurrentTime(60, reason: "seed")
        man.setProgress(0.5)

        let playTask = Task {
            await man.play(pending, autoPlay: false, reason: "issue45")
        }
        let reachedDownloading = await waitUntil { man.state.isDownloading }
        XCTAssertTrue(reachedDownloading, "未进入下载态，当前状态：\(man.state)")

        XCTAssertEqual(man.currentURL, pending)
        XCTAssertEqual(man.currentTime, 0, "新选择在下载期间仍带着上一首的播放位置")
        XCTAssertEqual(man.duration, 0, "新选择在下载期间仍带着上一首的时长")
        XCTAssertEqual(man.progress, 0, "新选择在下载期间仍带着上一首的进度")

        // 旧 item 若还挂着，周期时间观察者会把上一首的位置带回来。
        try await Task.sleep(nanoseconds: 800_000_000)
        XCTAssertEqual(man.currentTime, 0, "旧 item 的时间观察者把上一首的位置带回来了")
        XCTAssertEqual(man.progress, 0)

        man.cancelPendingLoad(reason: "issue45.cleanup")
        await playTask.value
    }

    // MARK: - #52

    func testStaleStopCompletionDoesNotOverwriteNewerPlayback() {
        let man = MagicPlayMan()
        let stopped = URL(fileURLWithPath: "/tmp/stopped.mp3")
        man.setCurrentURL(stopped)
        man.setDuration(120)
        man.setCurrentTime(60, reason: "seed")
        man.setProgress(0.5)
        man.setState(.playing, reason: "seed")

        let stopToken = man.beginPlayRequest(for: stopped)

        // stop() 等待 seek 期间，新的请求接管并建立了自己的播放状态。
        let newer = URL(fileURLWithPath: "/tmp/newer.mp3")
        man.beginPlayRequest(for: newer)
        man.setCurrentURL(newer)
        man.setDuration(120)
        man.setCurrentTime(30, reason: "newer")
        man.setProgress(0.25)
        man.setState(.playing, reason: "newer")

        man.applyStoppedState(token: stopToken, reason: "stale.stop")

        XCTAssertEqual(man.currentTime, 30, "旧 stop 覆盖了新请求的播放位置")
        XCTAssertEqual(man.progress, 0.25, "旧 stop 覆盖了新请求的进度")
        XCTAssertEqual(man.state, .playing, "旧 stop 把新请求的播放状态改成了 stopped")
    }

    func testCurrentStopCompletionStillAppliesStoppedState() {
        let man = MagicPlayMan()
        let asset = URL(fileURLWithPath: "/tmp/stopped.mp3")
        man.setCurrentURL(asset)
        man.setDuration(120)
        man.setCurrentTime(60, reason: "seed")
        man.setProgress(0.5)
        man.setState(.playing, reason: "seed")

        man.applyStoppedState(token: man.beginPlayRequest(for: asset), reason: "stop")

        XCTAssertEqual(man.currentTime, 0)
        XCTAssertEqual(man.progress, 0)
        XCTAssertEqual(man.state, .stopped)
    }

    // MARK: - Helpers

    private func waitUntil(
        timeout: TimeInterval = 3,
        _ condition: @MainActor () -> Bool
    ) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        return condition()
    }

    private func makeTemporaryFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("PlaybackStaleRequestTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private func makeSilentWAV(in folder: URL, named name: String) throws -> URL {
        let url = folder.appendingPathComponent(name)
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1))
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        let frameCount = AVAudioFrameCount(44_100)
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount))
        buffer.frameLength = frameCount
        try file.write(from: buffer)
        return url
    }
}

/// 只让指定资产永远下不下来，其余资产视为本地可用。
private final class PerAssetDownloader: UbiquitousItemDownloading, @unchecked Sendable {
    private let neverCompletes: URL

    init(neverCompletes: URL) {
        self.neverCompletes = neverCompletes
    }

    func isICloudBacked(_ url: URL) -> Bool { true }
    func hasLocalContent(_ url: URL) -> Bool { url != neverCompletes }
    func startDownload(_ url: URL) throws {}
    func downloadProgress(_ url: URL) -> Double { 0 }
}
