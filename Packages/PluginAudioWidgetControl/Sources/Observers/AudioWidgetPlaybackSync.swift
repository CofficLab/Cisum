import AVFoundation
import Foundation
import MagicKit

/// 把播放状态与当前曲目同步到宿主注入的 Widget 数据入口。
///
/// Widget 只读 App Group 里的 `WidgetData`，App 侧不写就永远是
/// 「Not Playing」；状态与曲目变化、App 回到前台时都要重写一次。
@MainActor
final class AudioWidgetPlaybackSync: SuperLog {
    nonisolated static let emoji = "🐶"
    nonisolated static let verbose = false

    private weak var playback: (any WidgetPlaybackCapability)?
    private let saveWidgetData: @Sendable (String, String, Bool, Data?) -> Void
    private let loadCoverArt: @Sendable (URL) async -> Data?
    private var handle: (any WidgetPlaybackObserverHandle)?
    private var activationToken: NSObjectProtocol?
    private var pendingSync: Task<Void, Never>?

    init(
        playback: (any WidgetPlaybackCapability)?,
        saveWidgetData: @escaping @Sendable (String, String, Bool, Data?) -> Void,
        loadCoverArt: @escaping @Sendable (URL) async -> Data? = AudioWidgetPlaybackSync.loadArtworkData
    ) {
        self.playback = playback
        self.saveWidgetData = saveWidgetData
        self.loadCoverArt = loadCoverArt

        handle = playback?.addObserver { [weak self] event in
            guard let self, let playback = self.playback else { return }
            switch event {
            case .stateChanged:
                self.sync(url: playback.currentURL)
            case .assetChanged(let url):
                self.sync(url: url)
            }
        }

        activationToken = NotificationCenter.default.addObserver(
            forName: AudioWidgetActivation.notificationName,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.syncCurrentState()
            }
        }
    }

    /// 按当前播放状态重写一次 Widget 数据。
    func syncCurrentState() {
        sync(url: playback?.currentURL)
    }

    func cancel() {
        handle?.cancel()
        handle = nil
        if let activationToken {
            NotificationCenter.default.removeObserver(activationToken)
        }
        activationToken = nil
        pendingSync?.cancel()
        pendingSync = nil
    }

    private func sync(url: URL?) {
        pendingSync?.cancel()
        pendingSync = nil

        guard let url else {
            saveWidgetData(AudioWidgetSyncPolicy.idleTitle, AudioWidgetSyncPolicy.artist, false, nil)
            return
        }

        let title = AudioWidgetSyncPolicy.title(for: url)
        pendingSync = Task { @MainActor [weak self] in
            guard let self else { return }
            let coverArt = await loadCoverArt(url)
            guard !Task.isCancelled,
                  AudioWidgetSyncPolicy.shouldApply(requestedAsset: url, currentAsset: playback?.currentURL) else {
                return
            }
            saveWidgetData(title, AudioWidgetSyncPolicy.artist, playback?.state == .playing, coverArt)
        }
    }

    /// 读取文件内嵌封面；读取失败时 Widget 退回渐变背景。
    nonisolated private static func loadArtworkData(for url: URL) async -> Data? {
        guard let metadata = try? await AVAsset(url: url).load(.commonMetadata),
              let artworkItem = metadata.first(where: { $0.commonKey == .commonKeyArtwork }),
              let value = try? await artworkItem.load(.value) else {
            return nil
        }
        return value as? Data
    }
}
