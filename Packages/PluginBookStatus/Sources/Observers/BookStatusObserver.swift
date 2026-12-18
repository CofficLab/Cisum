import Foundation
import MagicKit
import OSLog

/// 本插件的观察者：把场景、播放与书库事件转发给载入横幅与继续收听卡两个 ViewModel。
///
/// 安装时先同步一次当前快照，再订阅后续变化。
@MainActor
final class BookStatusObserver: SuperLog {
    nonisolated static let emoji = "📖"
    nonisolated static let verbose = false

    private weak var loadingViewModel: BookLoadingViewModel?
    private weak var continueViewModel: BookContinueViewModel?
    private var sceneHandle: (any BookLoadingSceneObserverHandle)?
    private var playbackHandle: (any BookLoadingPlaybackObserverHandle)?
    private var libraryHandle: (any BookStatusLibraryObserverHandle)?

    init(
        scene: any BookLoadingSceneCapability,
        playback: any BookLoadingPlaybackCapability,
        library: any BookLoadingLibraryCapability,
        loadingViewModel: BookLoadingViewModel,
        continueViewModel: BookContinueViewModel
    ) {
        self.loadingViewModel = loadingViewModel
        self.continueViewModel = continueViewModel

        loadingViewModel.handleSceneChanged(scene.currentScene)
        loadingViewModel.handleAssetChanged(playback.currentURL)
        loadingViewModel.handleStateChanged(playback.state)

        continueViewModel.handleSceneChanged(scene.currentScene)
        continueViewModel.handlePlaybackStateChanged(playback.state)
        continueViewModel.handleAssetChanged(playback.currentURL)

        sceneHandle = scene.addObserver { [weak self] event in
            guard case let .selectionChanged(newScene) = event else { return }
            self?.loadingViewModel?.handleSceneChanged(newScene)
            self?.continueViewModel?.handleSceneChanged(newScene)
        }

        playbackHandle = playback.addObserver { [weak self] event in
            switch event {
            case .stateChanged(let state):
                self?.loadingViewModel?.handleStateChanged(state)
                self?.continueViewModel?.handlePlaybackStateChanged(state)
            case .assetChanged(let url):
                self?.loadingViewModel?.handleAssetChanged(url)
                self?.continueViewModel?.handleAssetChanged(url)
            }
        }

        libraryHandle = library.addObserver { [weak self] event in
            self?.continueViewModel?.handleLibraryEvent(event)
        }
    }

    func cancel() {
        sceneHandle?.cancel()
        sceneHandle = nil
        playbackHandle?.cancel()
        playbackHandle = nil
        libraryHandle?.cancel()
        libraryHandle = nil
    }
}
