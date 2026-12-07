import Foundation
import MagicKit
import OSLog
import ProviderScene

@MainActor
final class AudioDownloadViewModel: SuperLog {
    static let emoji = "⬇️"
    private static let verbose = false
    /// 播放与提示能力（Capabilities 目录收窄），`weak` 持有。
    private weak var playback: (any AudioDownloadCapability)?
    private weak var toast: (any AudioDownloadToastCapability)?
    private var currentScene: AppScene?
    private var generation = 0
    private var activeDownloadAssets: [URL] = []

    init(
        playback: (any AudioDownloadCapability)?,
        toast: (any AudioDownloadToastCapability)? = nil
    ) {
        self.playback = playback
        self.toast = toast
    }

    func handleSceneChange(_ scene: AppScene?) {
        if scene != .music {
            generation = AudioDownloadRequestPolicy.generationAfterDeactivation(generation)
        }
        currentScene = scene
        guard scene == .music else { return }
        handleAssetChanged(playback?.currentURL)
    }

    func handleAssetChanged(_ url: URL?) {
        guard AudioDownloadRequestPolicy.shouldStartDownload(
            isSceneActive: currentScene == .music,
            asset: url,
            isNotDownloaded: url?.isNotDownloaded ?? false,
            activeDownloads: activeDownloadAssets
        ) else { return }
        let requestGeneration = generation
        activeDownloadAssets.append(url!)
        Task { @MainActor [weak self] in
            defer { self?.activeDownloadAssets.removeAll { $0.isSameFileLocation(as: url!) } }
            guard let self, shouldApply(requestedAsset: url, requestGeneration: requestGeneration) else { return }
            do {
                try await url!.ensureLocalAvailability()
                guard shouldApply(requestedAsset: url, requestGeneration: requestGeneration) else { return }
                if Self.verbose { os_log("✅ 音频文件下载完成: %{public}@", url!.lastPathComponent) }
            } catch {
                // 失败同样可能是过期请求的迟到结果：用户已经切走之后，旧资源的
                // 下载失败不得弹到新资源上，因此与成功路径共用同一判定。
                guard shouldApply(requestedAsset: url, requestGeneration: requestGeneration) else { return }
                os_log(.error, "音频文件下载失败: %{public}@", error.localizedDescription)
                toast?.error(String(localized: "Download failed: \(error.localizedDescription)", bundle: .module))
            }
        }
    }

    /// 本次下载结果是否仍应呈现给用户。
    ///
    /// 成功与失败共用这一个判定入口：只写「场景 + 代际」的话，用户在同一场景
    /// 内换资源时，旧资源的迟到结果仍会被当成当前结果。
    func shouldApply(requestedAsset: URL?, requestGeneration: Int) -> Bool {
        AudioDownloadRequestPolicy.shouldApplyDownloadResult(
            requestedAsset: requestedAsset,
            currentAsset: playback?.currentURL,
            isSceneActive: currentScene == .music,
            currentGeneration: generation,
            requestGeneration: requestGeneration
        )
    }
}
