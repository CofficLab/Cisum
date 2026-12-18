import ProviderAudioLibrary
import Combine
import Foundation
import OSLog
import SwiftUI
import MagicKit
import ProviderToast
import ProviderPlayback

/// 音频库列表的加载状态容器（迁移 Phase 2）。
///
/// 集中管理 `AudioList` 的加载、分页、选中项刷新、删除回读与数据库事件处理；
/// 由插件入口持有并注入 `AudioDatabaseObserver`，View 只展示与发意图，
/// 不再直接订阅数据库通知或读取 Repository。
///
/// 数据加载策略/删除策略/选择策略等纯函数保留在 View 文件
/// （`AudioListLoadPolicy` / `AudioListDeletionPolicy` / `AudioListSelectionPolicy`），
/// 本 ViewModel 仅调用它们，保证行为不变。
@MainActor
final class AudioListViewModel: ObservableObject, SuperLog {
    nonisolated static let verbose = false

    /// 当前选中项；由外部播放事件和用户选择共同驱动，但只有用户选择会发出播放命令。
    @Published private(set) var selection: URL?
    @Published private(set) var urls: [URL] = []
    @Published private(set) var isLoading = false
    @Published private(set) var isLoadingMore = false
    @Published private(set) var hasMore = true
    @Published private(set) var currentPage = 0
    @Published private(set) var pageSize = 50
    @Published private(set) var isSyncing = false
    @Published private(set) var totalCount = 0
    @Published private(set) var hasSuccessfullyLoadedRepository = false

    /// 当前生效的搜索词（已去除首尾空白）；空字符串表示未搜索。
    @Published private(set) var searchQuery = ""
    /// 搜索输入框的即时文本：先回显用户输入，防抖后才真正查询。
    @Published private(set) var searchText = ""

    /// 搜索防抖任务：连续输入只查询最后一次。
    private var searchTask: Task<Void, Never>?
    private static let searchDebounceNanoseconds: UInt64 = 200_000_000

    var isSearching: Bool { !searchQuery.isEmpty }

    /// 搜索框是否值得出现：仓库数据量大时才显示；搜索进行中始终显示。
    var showsSearchField: Bool {
        AudioListSearchPolicy.shouldShowSearchField(
            totalCount: totalCount,
            displayedCount: urls.count,
            isSearching: isSearching
        )
    }
    /// 数据库容器打不开：此时读取退回空结果，但不是「仓库是空的」。
    @Published private(set) var isRepositoryOpenFailed = false
    @Published private(set) var repositoryOpenErrorDescription: String?

    /// 当前骨架屏对应的真实加载阶段；没有加载时为 `nil`。
    @Published private(set) var loadingPhase: AudioLibraryLoadingPhase?

    /// 下载进度状态源。
    ///
    /// 独立于本 ViewModel 发布：进度环子视图只观察这个容器，下载进度变化
    /// 因此不会让列表本体重算，也不受 `AudioList` 上 `.equatable()` 的短路影响。
    let downloadStore = CloudDownloadProgressStore()

    /// 下载能力（Capabilities 目录收窄），`weak` 持有：Provider 可能尚未注册。
    private weak var download: (any CloudDownloadCapability)?

    /// 读取某条目的下载进度。
    ///
    /// 无事件记录时回落到能力快照，使「订阅建立前就已在下载」的条目也能正确显示。
    func downloadProgress(for url: URL) -> Double {
        downloadStore.progress(for: url) { [weak self] in
            guard let self, let download = self.download else { return 1 }
            return download.progress(for: url)
        }
    }

    /// 接收 Observer 转发的下载进度。
    func applyDownloadProgress(url: URL, progress: Double) {
        downloadStore.apply(url, progress: progress)
    }

    var isConfirmedRepositoryEmpty: Bool {
        searchQuery.isEmpty
            && hasSuccessfullyLoadedRepository && !isLoading && !isRepositoryOpenFailed
            && totalCount == 0 && urls.isEmpty
    }

    // MARK: - Search

    /// 输入框绑定：每次输入立即回显，查询本身走防抖。
    var searchTextBinding: Binding<String> {
        Binding(
            get: { [weak self] in self?.searchText ?? "" },
            set: { [weak self] in self?.setSearchText($0) }
        )
    }

    /// 用户输入搜索词。
    ///
    /// 清空（含点「×」）立即生效：恢复完整列表不该有延迟；非空输入按
    /// 防抖执行，避免每个按键都重置一次列表。
    func setSearchText(_ text: String) {
        searchText = text
        searchTask?.cancel()
        let normalized = Self.normalizedSearchQuery(text)
        guard !normalized.isEmpty else {
            applySearchQuery("")
            return
        }
        searchTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: Self.searchDebounceNanoseconds)
            guard !Task.isCancelled, let self else { return }
            self.applySearchQuery(normalized)
        }
    }

    /// 立即应用搜索词（去空白后与当前值相同则忽略）。
    func applySearchQuery(_ query: String) {
        let normalized = Self.normalizedSearchQuery(query)
        guard normalized != searchQuery else { return }
        searchQuery = normalized
        resetListState(reason: "Search", phase: .reloadingLibrary)
    }

    /// 清空搜索并恢复完整列表。
    func clearSearch() {
        searchTask?.cancel()
        searchTask = nil
        searchText = ""
        applySearchQuery("")
    }

    /// 统一搜索词规范化：只去掉首尾空白，不做大小写折叠（匹配在数据层完成）。
    nonisolated static func normalizedSearchQuery(_ query: String) -> String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 读取一页 URL：搜索中走搜索接口，否则走全量分页。
    private func fetchURLs(offset: Int, limit: Int) async -> [URL] {
        let query = searchQuery
        guard !query.isEmpty else {
            return await library.urls(offset: offset, limit: limit, reason: reasonTag)
        }
        return await library.searchURLs(matching: query, offset: offset, limit: limit, reason: reasonTag)
    }

    /// 读取当前列表规模：搜索中读取命中数。
    private func fetchCount() async -> Int {
        let query = searchQuery
        guard !query.isEmpty else { return await library.totalCount() }
        return await library.searchCount(matching: query)
    }

    private var loadGeneration = 0
    /// 标识最近一次删除任务：批量删除的身份解析在后台完成，晚到的旧任务
    /// 不允许改写已被更新删除 / 刷新覆盖的列表。
    private var deletionGeneration = 0
    /// 只标识「哪一次 loadMore 正在跑」。与 `loadGeneration` 分开：重置列表时
    /// 两者都会前进，但只有本次 loadMore 自己的 token 仍有效时才允许它复位
    /// `isLoadingMore`，否则会踩掉后一次 loadMore 的加载态。
    private var loadMoreGeneration = 0
    private var selectionGeneration = 0

    /// 音频库能力（Capabilities 目录收窄），内部惰性解析 Provider。
    private let library: any AudioLibraryCapability
    /// 播放与提示能力（Capabilities 目录收窄），`weak` 持有。
    private weak var playback: (any AudioLibraryPlaybackCapability)?
    private var currentAsset: URL?
    private let reasonTag: String
    private weak var toast: (any AudioLibraryToastCapability)?

    /// 存储配置状态（Capabilities 目录收窄）。仅用于区分「首启尚未配置存储」
    /// 与「仓库真的打不开」：前者必须静默，否则模态错误弹窗会盖住首启引导。
    private let storage: (any AudioLibraryStorageCapability)?

    init(
        library: any AudioLibraryCapability,
        playback: (any AudioLibraryPlaybackCapability)? = nil,
        download: (any CloudDownloadCapability)? = nil,
        reasonTag: String = "AudioListViewModel",
        toast: (any AudioLibraryToastCapability)? = nil,
        storage: (any AudioLibraryStorageCapability)? = nil
    ) {
        self.library = library
        self.playback = playback
        self.download = download
        self.reasonTag = reasonTag
        self.toast = toast
        self.storage = storage
    }

    // MARK: - User intent

    /// 视图出现：加载首页并恢复当前播放选中项。
    func handleOnAppear() {
        loadInitial(phase: .openingLibrary)

        if let asset = currentAsset {
            setSelection(asset)
        }
    }

    /// 将列表选中写操作转换为用户意图；外部播放同步不会经过这里。
    var selectionBinding: Binding<URL?> {
        Binding(
            get: { [weak self] in self?.selection },
            set: { [weak self] url in
                if Self.verbose {
                    os_log("\(Self.t)🖱️ List.selection setter: \(url?.lastPathComponent ?? "nil")")
                }
                // List may invoke the binding setter while SwiftUI is updating
                // the view hierarchy. Defer the published-state mutation until
                // that update has completed.
                Task { @MainActor in
                    self?.userSelected(url)
                }
            }
        )
    }

    /// 用户选中某一项：更新选中状态并请求内核播放。
    func userSelected(_ url: URL?) {
        if Self.verbose {
            os_log(
                "\(Self.t)1/5 userSelected url=\(url?.lastPathComponent ?? "nil") loading=\(self.isLoading) displayed=\(self.urls.count)"
            )
        }

        // 重载期间 `urls` 仍是上一页的完整内容，行也照常可点：此时把点击
        // 丢掉等于让用户的意图凭空消失。列表里是否真有这一项才是真正要
        // 守住的安全条件（下一处检查），是否正在重载与它无关。
        guard let url else {
            os_log(.error, "\(Self.t)2/5 Selection rejected: URL is nil")
            selectionGeneration += 1
            return
        }

        guard urls.contains(where: { AudioListSelectionPolicy.representsSameAudio($0, url) }) else {
            os_log(.error, "\(Self.t)2/5 Selection rejected: URL is not in displayed list: \(url.path)")
            return
        }

        selection = url
        if Self.verbose {
            os_log("\(Self.t)2/5 Selection accepted: \(url.lastPathComponent)")
        }
        guard !AudioListSelectionPolicy.representsSameAudio(url, currentAsset) else {
            if Self.verbose {
                os_log("\(Self.t)3/5 Same asset already loaded; playback command skipped: \(url.lastPathComponent)")
            }
            return
        }

        selectionGeneration += 1
        let generation = selectionGeneration
        if Self.verbose {
            os_log("\(Self.t)3/5 Scheduling playback request generation=\(generation): \(url.lastPathComponent)")
        }

        Task { @MainActor in
            guard AudioListSelectionPolicy.shouldApplySelection(
                currentGeneration: selectionGeneration,
                requestGeneration: generation,
                requestedURL: url,
                selection: selection,
                displayedURLs: urls
            ) else {
                os_log(
                    .error,
                    "\(Self.t)4/5 Playback request discarded generation=\(generation) currentGeneration=\(self.selectionGeneration) selected=\(self.selection?.lastPathComponent ?? "nil") displayed=\(self.urls.contains(where: { AudioListSelectionPolicy.representsSameAudio($0, url) }))"
                )
                return
            }

            guard let playback else {
                os_log(.error, "\(Self.t)4/5 播放能力缺失，无法播放：\(url.path)")
                return
            }

            if Self.verbose {
                os_log("\(Self.t)4/5 调用播放能力 play：\(url.path)")
            }
            await playback.play(url)
            if Self.verbose {
                os_log("\(Self.t)5/5 播放能力 play 已返回：\(url.lastPathComponent)")
            }
        }
    }

    /// 播放器资产变化：只同步选中项，不再次发出播放命令。
    func applyExternalPlayback(url: URL?) {
        if Self.verbose {
            os_log("\(Self.t)🔄 External playback asset changed: \(url?.path ?? "nil")")
        }
        currentAsset = url
        if let asset = url {
            if !AudioListSelectionPolicy.representsSameAudio(asset, selection) {
                setSelection(asset)
            }
        } else {
            setSelection(nil)
        }
    }

    /// 滚动接近底部时加载更多。
    func checkLoadMore(at index: Int) {
        guard AudioListLoadPolicy.shouldLoadMore(
            currentIndex: index,
            loadedCount: urls.count,
            hasMore: hasMore,
            isLoadingMore: isLoadingMore
        ) else { return }
        loadMore()
    }

    /// 用户从列表删除条目（滑动删除）。
    func deleteItems(at offsets: IndexSet) {
        guard let urlsToDelete = Self.urlsToDelete(from: offsets, in: urls) else {
            toast?.error(String(localized: "Delete failed: the audio list changed. Please try again.", bundle: .module))
            return
        }

        Task { @MainActor in
            guard library.isAvailable else {
                toast?.error(String(localized: "Delete failed: audio repository is unavailable", bundle: .module))
                return
            }
            await deleteFiles(urlsToDelete, in: library)
        }
    }

    /// 删除单个文件（列表项上下文菜单）。
    func deleteFile(_ url: URL) {
        Task { @MainActor in
            guard library.isAvailable else {
                toast?.error(String(localized: "Delete failed: audio repository is unavailable", bundle: .module))
                return
            }
            await deleteFiles([url], in: library)
        }
    }

    // MARK: - Database events (Observer → ViewModel)

    /// 数据库同步完成。
    func handleDBSynced() {
        isSyncing = false
        refreshCurrentPage(reason: "handleDBSynced", phase: .reloadingLibrary)
    }

    /// 目录同步时被免费额度挡下：文件在磁盘上但没进索引，必须说明。
    func handleCapacityLimited(dropped: Int, limit: Int) {
        guard dropped > 0 else { return }
        toast?.warning(
            String(
                localized: "\(dropped) files weren't added because the free file limit of \(limit) is full. Remove files or upgrade to add them.",
                bundle: .module
            )
        )
    }

    /// 数据库同步开始。
    func handleDBSyncing() {
        isSyncing = true
        loadingPhase = .syncingRepository
    }

    /// 数据库更新（文件新增等）。
    func handleDBUpdated() {
        isSyncing = false
        refreshCurrentPage(reason: "handleDBUpdated", phase: .reloadingLibrary)
    }

    /// 数据库删除。
    ///
    /// 批量删除（例如在 iCloud 里一次移走上千个文件）不能在主线程上逐行
    /// 解析路径身份：那是 O(行数 × 删除数) 次文件系统调用，会卡住滚动与
    /// 交互动画。身份解析、保留列表的计算全部放到后台，主线程只做一次
    /// 列表赋值。
    func handleDBDeleted(urlsToDelete: [URL]) {
        guard !urlsToDelete.isEmpty else { return }

        deletionGeneration += 1
        let deletionToken = deletionGeneration
        let generation = loadGeneration
        let displayedURLs = urls
        let selectedURL = selection

        Task.detached(priority: .userInitiated) {
            let deletedIdentities = AudioListDeletionPolicy.deletedIdentities(urlsToDelete)
            let deleteKeys = deletedIdentities
            let keptURLs = displayedURLs.filter {
                !deletedIdentities.contains(AudioListFileIdentity.canonicalIdentity(for: $0))
            }
            let selectedRemoved = selectedURL.map {
                deletedIdentities.contains(AudioListFileIdentity.canonicalIdentity(for: $0))
            } ?? false

            await MainActor.run {
                // 期间又发生了删除或整表刷新：以更晚的那次为准。
                guard deletionToken == self.deletionGeneration else { return }
                guard generation == self.loadGeneration else { return }

                withAnimation(.easeInOut(duration: 0.3)) {
                    self.loadGeneration = AudioListLoadPolicy.generationAfterDeletingDisplayedItems(self.loadGeneration)
                    self.isLoading = false
                    self.isLoadingMore = false
                    AudioItemFileSizeCache.remove(keys: deleteKeys)
                    self.downloadStore.remove(keys: deleteKeys)

                    self.urls = keptURLs
                    self.totalCount = max(0, self.totalCount - deleteKeys.count)
                    self.currentPage = AudioListLoadPolicy.currentPageAfterDeletingDisplayedItems(
                        remainingDisplayedCount: keptURLs.count,
                        pageSize: self.pageSize
                    )
                    self.hasMore = self.totalCount > keptURLs.count

                    if selectedRemoved {
                        self.selection = nil
                    }
                }
                self.endLoadingPhaseIfIdle()
            }
        }
    }

    /// 数据库排序完成：全量刷新。
    func handleDBSortDone() {
        refresh(reason: "handleDBSortDone")
    }

    /// Storage configuration changed; re-open the repository instead of leaving
    /// the first-run unavailable state cached in the list.
    ///
    /// 换存储根意味着旧路径下的文件身份全部失效，因此走
    /// `refreshWithInvalidatedFiles`，而不是普通的列表刷新。
    func handleRepositoryAvailabilityChanged() {
        refreshWithInvalidatedFiles(reason: "Repository availability changed")
    }

    // MARK: - Loading

    /// 首页加载的执行优先级。
    ///
    /// 首页内容直接挡住用户可见的列表：降到 `.background` 后，只要有更高优先级的
    /// 工作在跑，它就能被无限期饿死——列表停在骨架屏，既没有条目也不会进入空仓库态，
    /// 更不会自动选中首曲。因此首页加载不得低于 `.userInitiated`。
    nonisolated static let initialLoadPriority: TaskPriority = .userInitiated

    /// 读取一次容器打开状态；失败时清空列表，避免把「打不开」展示成空库。
    private func applyRepositoryOpenState() {
        let description = library.repositoryOpenErrorDescription
        repositoryOpenErrorDescription = description
        isRepositoryOpenFailed = description != nil
        guard isRepositoryOpenFailed else { return }
        urls = []
        totalCount = 0
        hasSuccessfullyLoadedRepository = false
    }

    /// 加载首页。
    private func loadInitial(phase: AudioLibraryLoadingPhase) {
        guard !isLoading else { return }

        loadGeneration += 1
        // 首页加载会作废在途的 loadMore：连同它的加载态一起清掉，否则被作废的
        // loadMore 提前返回后 `isLoadingMore` 会永久卡在 true。
        loadMoreGeneration += 1
        isLoadingMore = false
        let generation = loadGeneration
        isLoading = true
        loadingPhase = phase
        hasSuccessfullyLoadedRepository = false

        Task { @MainActor in
            guard library.isAvailable else {
                // During first-run onboarding there is intentionally no storage
                // root yet. The welcome gate explains the required action; a
                // generic repository error toast is a modal notice that would
                // cover the guide and swallow its taps, so stay silent until a
                // storage location actually exists.
                isLoading = false
                hasSuccessfullyLoadedRepository = false
                applyRepositoryOpenState()
                endLoadingPhaseIfIdle()
                presentLoadFailureIfNeeded()
                return
            }

            let pageSize = self.pageSize
            let preloadURLs = [self.selection, self.currentAsset].compactMap { $0 }
            Task.detached(priority: Self.initialLoadPriority) {
                // 仅 UI 测试注入：把首屏结果延后返回，让骨架屏有稳定观测窗口。
                if let delay = AudioLibraryLoadDelayControl.firstPageDelay() {
                    try? await Task.sleep(for: .seconds(delay))
                }

                let count = await self.fetchCount()
                let urls = await self.fetchURLs(
                    offset: 0,
                    limit: pageSize
                )
                // 在把这一页交给主线程之前算好身份：渲染阶段每行的进度模型、
                // 选中态与文件大小都会查这些身份，留在主线程首次查询就会对
                // 每个新路径各做一次符号链接解析与 realpath。
                AudioListFileIdentity.precomputeIdentities(for: urls)
                AudioListFileIdentity.precomputeIdentities(for: preloadURLs)

                await MainActor.run {
                    guard !AudioListLoadPolicy.shouldKeepLoadingStateWhenDiscardingStaleResult(
                        currentGeneration: self.loadGeneration,
                        resultGeneration: generation
                    ) else {
                        return
                    }
                    self.urls = urls
                    self.totalCount = count
                    self.applyRepositoryOpenState()
                    self.hasSuccessfullyLoadedRepository = !self.isRepositoryOpenFailed
                    self.currentPage = 1
                    self.hasMore = urls.count == pageSize
                    self.isLoading = false
                    self.endLoadingPhaseIfIdle()
                    self.autoSelectFirstIfNeeded()
                }
            }
        }
    }

    /// 加载更多。
    private func loadMore() {
        guard !isLoadingMore, hasMore else { return }

        isLoadingMore = true
        loadMoreGeneration += 1
        let moreGeneration = loadMoreGeneration
        let generation = loadGeneration

        Task { @MainActor in
            guard library.isAvailable else {
                isLoadingMore = false
                applyRepositoryOpenState()
                presentLoadFailureIfNeeded()
                return
            }

            let pageSize = self.pageSize
            let currentPage = self.currentPage
            let existingUrls = self.urls
            let offset = AudioListLoadPolicy.nextLoadOffset(
                loadedCount: existingUrls.count,
                currentPage: currentPage,
                pageSize: pageSize
            )

            Task.detached(priority: .background) {
                let newUrls = await self.fetchURLs(
                    offset: offset,
                    limit: pageSize
                )

                let uniqueNewUrls = AudioListLoadPolicy.uniqueAdditionalURLs(
                    existingURLs: existingUrls,
                    newURLs: newUrls
                )

                await MainActor.run {
                    guard moreGeneration == self.loadMoreGeneration else {
                        // 更晚的加载已经接管了加载态，这里什么都不碰。
                        return
                    }
                    guard !AudioListLoadPolicy.shouldKeepLoadingStateWhenDiscardingStaleResult(
                        currentGeneration: self.loadGeneration,
                        resultGeneration: generation
                    ) else {
                        // 结果已过期但加载态仍归本次所有：必须复位，
                        // 否则分页会永久卡死。
                        self.isLoadingMore = false
                        return
                    }
                    if !uniqueNewUrls.isEmpty {
                        self.urls.append(contentsOf: uniqueNewUrls)
                    }
                    self.hasMore = AudioListLoadPolicy.hasMoreAfterLoading(
                        fetchedCount: newUrls.count,
                        pageSize: self.pageSize
                    )
                    self.currentPage = AudioListLoadPolicy.pageAfterLoading(
                        currentPage: self.currentPage,
                        fetchedCount: newUrls.count
                    )
                    self.applyRepositoryOpenState()
                    self.isLoadingMore = false
                }
            }
        }
    }

    /// 刷新当前页，保留分页状态。
    private func refreshCurrentPage(reason: String, phase: AudioLibraryLoadingPhase) {
        loadCurrentPageData(reason: reason, phase: phase)
    }

    /// 全量重置并刷新，且**文件身份已失效**（存储位置切换）。
    ///
    /// 这是唯一会连带清空文件级旁路状态的场景：换了存储根之后，旧路径下的进度
    /// 与文件大小记录指向的是别处的、甚至不存在的对象，继续保留才是错的。
    private func refreshWithInvalidatedFiles(reason: String) {
        AudioItemFileSizeCache.removeAll()
        downloadStore.removeAll()

        resetListState(reason: reason, phase: .openingLibrary)
    }

    /// 全量重置并刷新，**文件级状态继续有效**（排序完成、库内文件数量变化）。
    ///
    /// 刻意**不**清空 `downloadStore`：下载进度是文件的事实，与列表排布无关。
    /// 在此清空会让每次数据库刷新都丢掉已知进度，迫使上游重新播报，
    /// 表现为进度环闪一下又退回未下载图标。
    private func refresh(reason: String) {
        AudioItemFileSizeCache.removeAll()

        resetListState(reason: reason, phase: .reloadingLibrary)
    }

    /// 只重置列表自身的分页与加载状态。
    private func resetListState(reason: String, phase: AudioLibraryLoadingPhase) {
        loadGeneration += 1
        currentPage = 0
        hasMore = true
        urls = []
        isLoading = false
        isLoadingMore = false

        loadInitial(phase: phase)
    }

    /// 重载当前页数据以刷新已加载内容。
    ///
    /// 同 `refresh(reason:)`：数据库 `synced` / `updated` 在 iCloud 下载期间会随
    /// 百分比变化高频触发（`NSMetadataQuery` 把每次进度更新都算作目录变更），
    /// 在此清空进度即等于让进度环以刷新频率反复闪烁。
    private func loadCurrentPageData(reason: String, phase: AudioLibraryLoadingPhase) {
        AudioItemFileSizeCache.removeAll()

        loadGeneration += 1
        loadMoreGeneration += 1
        let generation = loadGeneration
        let loadingState = AudioListLoadPolicy.loadingStateWhenStartingCurrentPageRefresh(displayedCount: urls.count)
        isLoading = loadingState.isLoading
        isLoadingMore = loadingState.isLoadingMore
        // 列表已有内容时不显示骨架屏，阶段提示也就没有承载物；清掉阶段，
        // 只保留表头的同步指示器。
        loadingPhase = loadingState.isLoading ? phase : nil
        if urls.isEmpty {
            hasSuccessfullyLoadedRepository = false
        }

        Task { @MainActor in
            guard library.isAvailable else {
                isLoading = false
                isLoadingMore = false
                hasSuccessfullyLoadedRepository = false
                applyRepositoryOpenState()
                endLoadingPhaseIfIdle()
                presentRefreshFailureIfNeeded()
                return
            }

            Task.detached(priority: .background) {
                // 搜索中的列表规模来自命中数，与整库总数的比较没有意义；
                // 数据库一旦变化就重跑一次搜索首页即可。
                if await self.searchQuery.isEmpty == false {
                    await MainActor.run {
                        guard AudioListLoadPolicy.shouldApplyResult(
                            currentGeneration: self.loadGeneration,
                            resultGeneration: generation
                        ) else { return }
                        self.resetListState(reason: "Search refresh - \(reason)", phase: phase)
                    }
                    return
                }

                let currentCount = await self.urls.count
                let currentTotalCount = await self.totalCount
                let newTotalCount = await self.library.totalCount()

                await MainActor.run {
                    guard AudioListLoadPolicy.shouldApplyResult(
                        currentGeneration: self.loadGeneration,
                        resultGeneration: generation
                    ) else { return }

                    self.applyRepositoryOpenState()
                    if self.isRepositoryOpenFailed {
                        self.isLoading = false
                        self.isLoadingMore = false
                        self.endLoadingPhaseIfIdle()
                        return
                    }

                    if newTotalCount > currentTotalCount {
                        self.refresh(reason: "New files - \(reason)")
                        return
                    }

                    if newTotalCount < currentTotalCount {
                        self.refresh(reason: "Deleted files - \(reason)")
                        return
                    }

                    if currentCount > 0 {
                        let currentCount = currentCount
                        let newTotalCount = newTotalCount
                        Task.detached(priority: .background) {
                            let refreshedUrls = await self.fetchURLs(
                                offset: 0,
                                limit: currentCount
                            )
                            AudioListFileIdentity.precomputeIdentities(for: refreshedUrls)

                            await MainActor.run {
                                guard AudioListLoadPolicy.shouldApplyResult(
                                    currentGeneration: self.loadGeneration,
                                    resultGeneration: generation
                                ) else { return }
                                self.urls = refreshedUrls
                                self.totalCount = newTotalCount
                                self.hasSuccessfullyLoadedRepository = true
                                self.isLoading = false
                                self.isLoadingMore = false
                                self.endLoadingPhaseIfIdle()
                            }
                        }
                    } else {
                        self.totalCount = newTotalCount
                        self.hasSuccessfullyLoadedRepository = true
                        self.isLoading = false
                        self.isLoadingMore = false
                        self.endLoadingPhaseIfIdle()
                    }
                }
            }
        }
    }

    // MARK: - Helpers

    /// 用户从骨架屏点击「重新加载」：重新读取当前曲库列表。
    ///
    /// 只重建列表侧的状态并重新读取；不触碰文件级缓存与下载进度——
    /// 重试的是「读取列表」，不是「丢弃已有事实」。
    func retryLoading() {
        refresh(reason: "Manual retry")
    }

    /// 所有加载 / 同步都结束后清空阶段，避免骨架屏消失后仍残留提示状态。
    private func endLoadingPhaseIfIdle() {
        guard !isLoading, !isLoadingMore, !isSyncing else { return }
        loadingPhase = nil
    }

    /// 首次加载失败时按需提示。
    ///
    /// 首启引导尚未配置存储位置时静默处理：欢迎层已经在解释原因，而错误弹窗
    /// 是模态遮罩，会盖住引导并吞掉「继续」按钮的点击。
    private func presentLoadFailureIfNeeded() {
        guard AudioRepositoryUnavailablePolicy.shouldPresentErrorNotice(
            hasUsableStorageLocation: storage?.hasUsableStorageLocation ?? false,
            isRepositoryAvailable: false
        ) else { return }
        toast?.error(String(localized: "Load failed: audio repository is unavailable", bundle: .module))
    }

    /// 刷新失败时按需提示，规则同 `presentLoadFailureIfNeeded`。
    private func presentRefreshFailureIfNeeded() {
        guard AudioRepositoryUnavailablePolicy.shouldPresentErrorNotice(
            hasUsableStorageLocation: storage?.hasUsableStorageLocation ?? false,
            isRepositoryAvailable: false
        ) else { return }
        toast?.error(String(localized: "Refresh failed: audio repository is unavailable", bundle: .module))
    }

    private func setSelection(_ newValue: URL?) {
        selection = newValue
    }

    /// 仓库有文件但用户尚未选择任何文件时，自动选中第一项。
    ///
    /// 判定放在 `AudioListAutoSelectionPolicy`：
    /// - 已有选中项（用户选过，或正在播放）时不动，避免覆盖用户意图；
    /// - 列表为空时不选，避免把空仓库标成「已选中」。
    ///
    /// 选中之外还要让播放器**加载**该文件（只加载、不自动播放）：播放器的
    /// `currentURL` 才是封面与标题的数据源，只改列表的 `selection` 的话，
    /// 播放区会因「无当前曲目」而收起（封面区高度归零），用户看到的是一片空白。
    private func autoSelectFirstIfNeeded() {
        guard AudioListAutoSelectionPolicy.shouldAutoSelectFirst(
            selection: selection,
            currentAsset: currentAsset,
            displayedURLs: urls
        ) else { return }

        guard let first = AudioListAutoSelectionPolicy.firstAutoSelectableURL(displayedURLs: urls) else { return }
        setSelection(first)

        // 播放能力缺席时仅更新选中态：封面区是否为空是播放器的既有状态，
        // 不应因为兜底逻辑而引入副作用。
        guard let playback else { return }
        Task { @MainActor in
            await playback.load(first)
        }
    }

    private func deleteFiles(
        _ urlsToDelete: [URL],
        in library: any AudioLibraryCapability
    ) async {
        do {
            try await library.delete(urls: urlsToDelete, verbose: false)
            if AudioDeletePlaybackPolicy.shouldResetDirectlyAfterDelete(
                currentURL: currentAsset,
                deletedURLs: urlsToDelete,
                isPlaybackControllerHandlingDeletion: true
            ) {
                await playback?.reset()
            }
            for url in urlsToDelete {
                toast?.info(String(localized: "Deleted \(url.title)", bundle: .module))
            }
        } catch {
            toast?.error(String(localized: "Delete failed: \(error.localizedDescription)", bundle: .module))
        }
    }

    nonisolated static func urlsToDelete(from offsets: IndexSet, in urls: [URL]) -> [URL]? {
        var urlsToDelete: [URL] = []
        urlsToDelete.reserveCapacity(offsets.count)

        for offset in offsets {
            guard urls.indices.contains(offset) else {
                return nil
            }
            urlsToDelete.append(urls[offset])
        }

        return urlsToDelete
    }
}
