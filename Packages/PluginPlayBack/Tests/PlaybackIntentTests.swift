@testable import PluginPlayBack
import MagicPlayMan
import ProviderPlayback
import XCTest

/// 播放意图边界：`play` 必须出声，`load` 只能装载。
///
/// #35 的根因是 Provider 把两个意图都发成 `autoPlay: false`，
/// 于是有声书「装上了却永远不播」。这里用真实可播放的 WAV 锁定二者差异。
@MainActor
final class PlaybackIntentTests: XCTestCase {
    func testPlayStartsPlayback() async throws {
        let url = try Self.makeTemporaryWavFile()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        let provider = PlaybackProvider(playback: MagicPlayMan())
        await provider.play(url, startTime: 0)

        let started = await Self.waitUntil { provider.isPlaying }
        XCTAssertTrue(started, "play(_:startTime:) 必须开始播放，当前状态：\(provider.state)")
    }

    func testLoadKeepsAssetPaused() async throws {
        let url = try Self.makeTemporaryWavFile()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        let provider = PlaybackProvider(playback: MagicPlayMan())
        await provider.load(url)

        let loaded = await Self.waitUntil { provider.currentURL == url }
        XCTAssertTrue(loaded, "load(_:) 应装载资源，当前状态：\(provider.state)")
        XCTAssertFalse(provider.isPlaying, "load(_:) 不得开始播放，当前状态：\(provider.state)")
    }

    private static func waitUntil(
        timeout: TimeInterval = 5,
        _ condition: @MainActor () -> Bool
    ) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        return condition()
    }

    /// 生成 1 秒静音 PCM WAV，保证资产可播放（假 mp3 过不了可播放性校验）。
    private static func makeTemporaryWavFile() throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("PlaybackIntentTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("tone.wav")

        let sampleRate: UInt32 = 8000
        let frames: UInt32 = sampleRate
        var data = Data()

        func append<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }

        data.append(contentsOf: Array("RIFF".utf8))
        append(UInt32(36 + frames * 2))
        data.append(contentsOf: Array("WAVEfmt ".utf8))
        append(UInt32(16))
        append(UInt16(1))
        append(UInt16(1))
        append(sampleRate)
        append(sampleRate * 2)
        append(UInt16(2))
        append(UInt16(16))
        data.append(contentsOf: Array("data".utf8))
        append(frames * 2)
        for _ in 0..<frames { append(Int16(0)) }

        try data.write(to: file)
        return file
    }
}
