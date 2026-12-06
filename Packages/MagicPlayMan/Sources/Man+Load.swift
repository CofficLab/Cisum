import AVFoundation
import Combine
import Foundation
import LumiUI
import MagicKit
import OSLog
import SwiftUI

enum MagicPlayManDownloadRequestPolicy {
    static func shouldApplyResult(requestedAsset: URL, currentAsset: URL?) -> Bool {
        MagicPlayManAssetIdentity.representsSameAsset(requestedAsset, currentAsset)
    }

    static func shouldFinishDownload(requestedAsset: URL, currentAsset: URL?) -> Bool {
        MagicPlayManAssetIdentity.representsSameAsset(requestedAsset, currentAsset)
    }
}

enum MagicPlayManDownloadObserverPolicy {
    static func shouldUseObserver(requestedAsset: URL, observedAsset: URL?) -> Bool {
        MagicPlayManAssetIdentity.representsSameAsset(requestedAsset, observedAsset)
    }
}

/// 固定间隔节流：窗口内首个值立即放行，窗口期间只保留最新值，窗口结束时补发一次。
///
/// 语义等价于 Combine 的 `throttle(for:scheduler:latest: true)`，但由 `Task.sleep`
/// 计时而不是主队列。`cancel()` 是同步的：订阅被撤销后不得再有迟到的值被放行。
final class MagicPlayManProgressThrottle: @unchecked Sendable {
    private let lock = NSLock()
    private let interval: Duration
    private var isCancelled = false
    private var windowTask: Task<Void, Never>?
    private var pending: Double?

    init(interval: Duration) {
        self.interval = interval
    }

    func cancel() {
        lock.lock()
        isCancelled = true
        pending = nil
        let task = windowTask
        windowTask = nil
        lock.unlock()

        task?.cancel()
    }

    func submit(_ value: Double, deliver: @escaping @Sendable (Double) -> Void) {
        lock.lock()
        guard !isCancelled else {
            lock.unlock()
            return
        }

        guard windowTask == nil else {
            pending = value
            lock.unlock()
            return
        }

        let interval = self.interval
        lock.unlock()

        deliver(value)

        let task = Task { [weak self] in
            try? await Task.sleep(for: interval)
            self?.closeWindow(deliver: deliver)
        }

        lock.lock()
        guard !isCancelled else {
            lock.unlock()
            task.cancel()
            return
        }
        windowTask = task
        lock.unlock()
    }

    private func closeWindow(deliver: @escaping @Sendable (Double) -> Void) {
        lock.lock()
        windowTask = nil
        let value = pending
        pending = nil
        let cancelled = isCancelled
        lock.unlock()

        guard !cancelled, let value else { return }
        submit(value, deliver: deliver)
    }
}

enum MagicPlayManAssetIdentity {
    static func representsSameAsset(_ lhs: URL?, _ rhs: URL?) -> Bool {
        switch (lhs, rhs) {
        case (.none, .none):
            return true
        case let (.some(lhs), .some(rhs)):
            guard lhs.isFileURL, rhs.isFileURL else {
                return lhs == rhs
            }

            return canonicalIdentity(for: lhs) == canonicalIdentity(for: rhs)
        default:
            return false
        }
    }

    private static func canonicalIdentity(for url: URL) -> String {
        if isDanglingSymlink(url) {
            return url.standardizedFileURL.path
        }

        return url.resolvingSymlinksInPath().standardizedFileURL.path
    }

    private static func isDanglingSymlink(_ url: URL) -> Bool {
        guard (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true else {
            return false
        }

        return !FileManager.default.fileExists(atPath: url.path)
    }
}

extension Set where Element == URL {
    func containsSameAsset(as asset: URL) -> Bool {
        contains { MagicPlayManAssetIdentity.representsSameAsset($0, asset) }
    }

    mutating func removeSameAsset(as asset: URL) {
        self = filter { !MagicPlayManAssetIdentity.representsSameAsset($0, asset) }
    }
}

extension MagicPlayMan {
    /// 下载并缓存资源
    /// - Parameters:
    ///   - url: 要下载的资源 URL
    ///   - reason: 更新原因
    ///   - onFinished: 下载完成后的回调（主线程执行）
    @MainActor
    func downloadAndCache(_ url: URL, reason: String, onFinished: (() -> Void)? = nil) {
        guard cache != nil else {
            onFinished?()
            return
        }

        // 走下载网关判定（生产实现等价于 hasLocalContent，且优于 isDownloaded：
        // dataless 文件的 isDownloaded 不可靠），测试注入的替身因此能生效。
        if ICloudDownloadControl.shared.downloader.hasLocalContent(url) {
            onFinished?()
            return
        }

        self.setState(.loading(.downloading(0)), reason: "\(reason).\(self.className).downloadAndCache")

        // 添加节流控制
        let progressSubject = CurrentValueSubject<Double, Never>(0)
        let progressObserver = url.onDownloading(verbose: self.verbose, caller: self.className + ".downloadAndCache") { progress in
            progressSubject.send(progress)
        }

        // 使用节流限制更新频率
        let progressThrottle = MagicPlayManProgressThrottle(interval: .milliseconds(1000))
        let progressUpdateObserver = progressSubject
            .handleEvents(receiveCancel: { progressThrottle.cancel() })
            .sink { [weak self] progress in
                guard let self = self else { return }
                progressThrottle.submit(progress) { [self] progress in
                    Task { @MainActor in
                        // 只有在加载状态时才更新下载进度，避免与播放状态冲突
                        if case .loading = self.state,
                           MagicPlayManDownloadRequestPolicy.shouldApplyResult(
                               requestedAsset: url,
                               currentAsset: self.currentURL
                           ) {
                            let progress = MagicPlayManPlaybackTimePolicy.normalizedUnitProgress(progress)
                            self.setState(.loading(.downloading(progress)), reason: "\(reason).\(self.className).downloadProgress")
                        }
                    }
                }
            }

        cancellables.insert(progressUpdateObserver)

        // 监听下载完成
        let finishObserver = url.onDownloadFinished(verbose: self.verbose, caller: self.className) { [weak self] in
            guard let self = self else { return }
            Task { @MainActor in
                guard MagicPlayManDownloadRequestPolicy.shouldFinishDownload(
                    requestedAsset: url,
                    currentAsset: self.currentURL
                ) else {
                    if self.verbose {
                        os_log("\(self.t)⚠️ URL changed during download completion, ignoring stale result for: \(url.title)")
                    }
                    self.cleanupDownloadObservers(for: url)
                    return
                }

                guard self.cleanupDownloadObservers(for: url) else {
                    return
                }

                // 下载完成后执行回调
                onFinished?()
            }
        }

        // 存储下载监听器引用
        self.setCurrentDownloadObservers((url, progressObserver, finishObserver))

        // 开始下载
        Task {
            do {
                try await url.ensureLocalAvailability()

                await MainActor.run {
                    guard MagicPlayManDownloadRequestPolicy.shouldFinishDownload(
                        requestedAsset: url,
                        currentAsset: self.currentURL
                    ) else {
                        if self.verbose {
                            os_log("\(self.t)⚠️ URL changed after ensuring local availability, ignoring stale result for: \(url.title)")
                        }
                        self.cleanupDownloadObservers(for: url)
                        return
                    }

                    guard self.cleanupDownloadObservers(for: url) else {
                        return
                    }

                    onFinished?()
                }
            } catch {
                await MainActor.run {
                    guard MagicPlayManDownloadRequestPolicy.shouldApplyResult(
                        requestedAsset: url,
                        currentAsset: self.currentURL
                    ) else {
                        if self.verbose {
                            os_log("\(self.t)⚠️ URL changed during download failure, ignoring error for: \(url.title)")
                        }
                        self.cleanupDownloadObservers(for: url)
                        return
                    }

                    // 下载失败时清理监听器
                    guard self.cleanupDownloadObservers(for: url) else {
                        return
                    }
                    self.setState(.failed(Self.playbackFailure(for: error)), reason: "\(reason).\(self.className).downloadAndCache")
                }
            }
        }
    }

    /// 把下载错误归类为播放失败态。
    ///
    /// iCloud 相关失败单独成态（文案与恢复建议不同），其余归为网络错误。
    private static func playbackFailure(for error: Error) -> PlaybackState.PlaybackError {
        if let iCloudError = error as? ICloudDownloadError, iCloudError.isICloudDownloadFailure {
            return .iCloudDownloadFailed(iCloudError.errorDescription ?? "iCloud")
        }

        return .networkError(error.localizedDescription)
    }

    /// 清理下载监听器
    @MainActor
    @discardableResult
    private func cleanupDownloadObservers(for requestedAsset: URL) -> Bool {
        guard let observers = currentDownloadObservers,
              MagicPlayManDownloadObserverPolicy.shouldUseObserver(
                  requestedAsset: requestedAsset,
                  observedAsset: observers.asset
              ) else {
            return false
        }

        observers.progressObserver.cancel()
        observers.finishObserver.cancel()
        setCurrentDownloadObservers(nil)
        return true
    }
}

// MARK: - Preview

#Preview("MagicPlayMan") {
    MagicPlayMan.getPreviewView()
}
