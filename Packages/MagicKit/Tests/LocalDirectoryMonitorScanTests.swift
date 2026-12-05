import Foundation
import Testing

@testable import MagicKit

// MARK: - 尾沿去抖

/// 前沿过滤会永久丢掉一串突发的最终状态；尾沿去抖必须保证「最后一次之后
/// 一定交付一次」，且只交付一次。
@Suite("尾沿去抖")
struct TrailingDebounceTests {
    @Test
    func burstsCollapseIntoASingleTrailingDelivery() async throws {
        let debounce = TrailingDebounce()
        let counter = DeliveryCounter()

        for _ in 0..<5 {
            debounce.schedule(after: 0.05) { await counter.record() }
        }

        try await Task.sleep(for: .milliseconds(400))
        #expect(await counter.value == 1)
    }

    /// 突发之后的新事件必须重启安静期——旧的那一代不能再交付。
    @Test
    func supersededGenerationNeverDelivers() async throws {
        let debounce = TrailingDebounce()
        let counter = DeliveryCounter()

        debounce.schedule(after: 0.05) { await counter.record() }
        try await Task.sleep(for: .milliseconds(200))
        #expect(await counter.value == 1)

        debounce.schedule(after: 0.3) { await counter.record() }
        debounce.schedule(after: 0.3) { await counter.record() }
        try await Task.sleep(for: .milliseconds(100))
        #expect(await counter.value == 1, "被取代的那一代不得交付")

        try await Task.sleep(for: .milliseconds(500))
        #expect(await counter.value == 2)
    }

    @Test
    func cancelDropsPendingDelivery() async throws {
        let debounce = TrailingDebounce()
        let counter = DeliveryCounter()

        debounce.schedule(after: 0.05) { await counter.record() }
        debounce.cancel()

        try await Task.sleep(for: .milliseconds(400))
        #expect(await counter.value == 0)
    }
}

private actor DeliveryCounter {
    private(set) var value = 0
    func record() { value += 1 }
}

// MARK: - 本地目录监控

@Suite("本地目录监控")
struct LocalDirectoryMonitorScanTests {
    /// 仓库 UI 把每个子目录里的文件展平成一张列表，监控器因此必须递归下钻。
    /// 只枚举顶层会让按 `Artist/Album/song.mp3` 整理的仓库看起来是空的。
    @Test
    func initialScanEnumeratesNestedAudioFiles() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("cisum-local-monitor-nested-\(UUID().uuidString)", isDirectory: true)
        let nested = root.appendingPathComponent("Artist/Album", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        let nestedAudio = nested.appendingPathComponent("song.mp3")
        try Data("audio".utf8).write(to: nestedAudio)

        let box = LocalScanBox()
        let monitor = LocalDirectoryMonitor(
            directoryURL: root,
            verbose: false,
            caller: "LocalDirectoryMonitorScanTests",
            debounceInterval: 0.05
        ) { files, isFirst, error in
            await box.record(files: files, isFirst: isFirst, error: error)
        }

        let cancellable = monitor.start()
        defer { cancellable.cancel() }

        let delivered = await box.waitForFirstCallback()
        #expect(delivered, "启动后必须回调一次 onChange")
        #expect(box.error == nil)
        #expect(box.isFirst == true)

        let identities = Set((box.items ?? []).map { $0.standardizedFileURL.path })
        #expect(identities.contains(nestedAudio.standardizedFileURL.path))
    }

    /// 目录不存在时仍然必须回调（带 error），否则等待首次同步的调用方永久挂起。
    @Test
    func missingDirectoryStillDeliversAFailedInitialCallback() async throws {
        let missing = FileManager.default.temporaryDirectory
            .appendingPathComponent("cisum-local-monitor-missing-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: missing, withIntermediateDirectories: true)
        let notADirectory = missing.appendingPathComponent("file.mp3")
        try Data("audio".utf8).write(to: notADirectory)

        let box = LocalScanBox()
        let monitor = LocalDirectoryMonitor(
            directoryURL: notADirectory,
            verbose: false,
            caller: "LocalDirectoryMonitorScanTests"
        ) { files, isFirst, error in
            await box.record(files: files, isFirst: isFirst, error: error)
        }

        let cancellable = monitor.start()
        defer { cancellable.cancel() }

        #expect(await box.waitForFirstCallback(), "启动失败也必须回调一次 onChange")
        #expect(box.error != nil)
    }
}

private final class LocalScanBox: @unchecked Sendable {
    private let lock = NSLock()
    private var didReceiveFirst = false

    var error: Error?
    var items: [URL]?
    var isFirst: Bool?

    func record(files: [URL], isFirst: Bool, error: Error?) async {
        lock.lock()
        defer { lock.unlock() }
        guard !didReceiveFirst else { return }
        didReceiveFirst = true
        items = files
        self.isFirst = isFirst
        self.error = error
    }

    func waitForFirstCallback(timeout: TimeInterval = 10) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            lock.lock()
            let received = didReceiveFirst
            lock.unlock()
            if received { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        lock.lock()
        defer { lock.unlock() }
        return didReceiveFirst
    }
}
