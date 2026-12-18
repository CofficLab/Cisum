import MagicKit
import LumiUI
import KitAudioRepositoryImport
import OSLog
import SwiftData
import SwiftUI
import ProviderAudioLibrary

enum AudioListFileIdentity {
    /// 精确身份：解析符号链接后的路径，带进程内记忆化。
    ///
    /// 行内视图滚动时会反复查询进度 / 大小 / 重载标记，每次都 `realpath`
    /// 在 iCloud 目录上可能慢到毫秒级。同一路径的身份在一段时间内不会变，
    /// 记忆化后只有每个新路径的首次查询付出文件系统开销。
    static func canonicalIdentity(for url: URL) -> String {
        let key = url.standardizedFileURL.path

        if let cached = memo.value(for: key) {
            return cached
        }

        let identity = AudioRepositoryFileIdentity.canonicalIdentity(for: url)
        memo.store(identity, for: key)
        return identity
    }

    /// 在后台预计算一批 URL 的身份并写入共享记忆化。
    ///
    /// 列表页在把结果交给主线程之前于后台任务里调用；行视图渲染时对进度模型、
    /// 选中态与文件大小的身份查询便都命中缓存，不会在主线程对每个新路径做
    /// 符号链接解析与 `realpath`。
    static func precomputeIdentities(for urls: [URL]) {
        for url in urls {
            _ = canonicalIdentity(for: url)
        }
    }

    private static let memo = CanonicalIdentityMemo()

    private final class CanonicalIdentityMemo: @unchecked Sendable {
        private let lock = NSLock()
        private var map: [String: String] = [:]

        func value(for key: String) -> String? {
            lock.lock()
            defer { lock.unlock() }
            return map[key]
        }

        func store(_ value: String, for key: String) {
            lock.lock()
            defer { lock.unlock() }
            if map.count >= 10_000 {
                map.removeAll(keepingCapacity: true)
            }
            map[key] = value
        }
    }
}

enum AudioListLoadPolicy {
    static func shouldApplyResult(currentGeneration: Int, resultGeneration: Int) -> Bool {
        currentGeneration == resultGeneration
    }

    static func uniqueAdditionalURLs(existingURLs: [URL], newURLs: [URL]) -> [URL] {
        var seenIdentities = Set(existingURLs.map(canonicalIdentity(for:)))
        var uniqueURLs: [URL] = []
        uniqueURLs.reserveCapacity(newURLs.count)

        for url in newURLs {
            let identity = canonicalIdentity(for: url)
            guard seenIdentities.insert(identity).inserted else { continue }
            uniqueURLs.append(url)
        }

        return uniqueURLs
    }

    static func hasMoreAfterLoading(fetchedCount: Int, pageSize: Int) -> Bool {
        fetchedCount == pageSize
    }

    static func shouldKeepLoadingStateWhenDiscardingStaleResult(
        currentGeneration: Int,
        resultGeneration: Int
    ) -> Bool {
        currentGeneration != resultGeneration
    }

    static func loadingStateWhenStartingCurrentPageRefresh(displayedCount: Int) -> (isLoading: Bool, isLoadingMore: Bool) {
        (isLoading: displayedCount == 0, isLoadingMore: false)
    }

    static func shouldLoadMore(
        currentIndex: Int,
        loadedCount: Int,
        hasMore: Bool,
        isLoadingMore: Bool
    ) -> Bool {
        guard loadedCount > 0, currentIndex >= 0, hasMore, !isLoadingMore else {
            return false
        }

        let threshold = max(loadedCount - 10, Int(Double(loadedCount) * 0.8))
        return currentIndex >= threshold
    }

    /// Quick pre-check to see if an index is near the load-more threshold.
    /// Used to avoid calling the full `shouldLoadMore` check for every cell.
    static func isNearThreshold(currentIndex: Int, loadedCount: Int) -> Bool {
        guard loadedCount > 0 else { return false }
        let threshold = max(loadedCount - 15, Int(Double(loadedCount) * 0.75))
        return currentIndex >= threshold
    }

    static func generationAfterDeletingDisplayedItems(_ generation: Int) -> Int {
        generation + 1
    }

    static func currentPageAfterDeletingDisplayedItems(remainingDisplayedCount: Int, pageSize: Int) -> Int {
        guard remainingDisplayedCount > 0, pageSize > 0 else {
            return 0
        }

        return remainingDisplayedCount / pageSize
    }

    static func nextLoadOffset(loadedCount: Int, currentPage: Int, pageSize: Int) -> Int {
        max(0, max(loadedCount, currentPage * pageSize))
    }

    static func pageAfterLoading(currentPage: Int, fetchedCount: Int) -> Int {
        fetchedCount > 0 ? currentPage + 1 : currentPage
    }

    private static func canonicalIdentity(for url: URL) -> String {
        AudioListFileIdentity.canonicalIdentity(for: url)
    }
}

enum AudioListDeletionPolicy {
    /// 一次性构建删除集合的身份索引。
    ///
    /// 批量删除（iCloud 里一次移走上千个文件）如果对每个显示行重新解析整批
    /// URL 的路径身份，就是 O(行数 × 删除数) 次文件系统调用；在删除循环开始
    /// 前先把这批 URL 的身份解析成集合，逐行判断退化为集合查询。
    static func deletedIdentities(_ urls: [URL]) -> Set<String> {
        Set(urls.map(canonicalIdentity(for:)))
    }

    static func shouldRemove(_ url: URL, deletedIdentities: Set<String>) -> Bool {
        deletedIdentities.contains(canonicalIdentity(for: url))
    }

    static func shouldRemove(_ url: URL, deletedURLs: [URL]) -> Bool {
        shouldRemove(url, deletedIdentities: deletedIdentities(deletedURLs))
    }

    static func removedDisplayedCount(from displayedURLs: [URL], deletedURLs: [URL]) -> Int {
        let identities = deletedIdentities(deletedURLs)
        return displayedURLs.filter { identities.contains(canonicalIdentity(for: $0)) }.count
    }

    static func totalCountAfterDeletion(currentTotal: Int, deletedURLs: [URL]) -> Int {
        max(0, currentTotal - uniqueDeletedCount(deletedURLs))
    }

    private static func uniqueDeletedCount(_ deletedURLs: [URL]) -> Int {
        Set(deletedURLs.map(canonicalIdentity(for:))).count
    }

    private static func canonicalIdentity(for url: URL) -> String {
        AudioListFileIdentity.canonicalIdentity(for: url)
    }
}

/// 统计表头（「共 N」所在行）的展示策略。
enum AudioListHeaderPolicy {
    /// 表头最右侧是否展示「添加」按钮（导入入口）。
    ///
    /// - Parameter hasContent: 仓库列表是否已有内容。
    ///
    /// 说明：非空仓库在桌面端过去只能靠拖放入库，表头没有任何可点击的
    /// 导入入口，用户必须把文件拖进窗口才能补充音频。只要列表有内容，
    /// 表头最右侧就常驻「添加」按钮，且与平台无关（iOS / macOS 一致）。
    static func shouldShowAddButton(hasContent: Bool) -> Bool {
        hasContent
    }

    /// 表头是否展示「打开仓库目录」按钮。
    ///
    /// - Parameters:
    ///   - hasContent: 仓库列表是否已有内容。
    ///   - supportsFileManager: 平台是否支持「用系统文件管理器打开本地目录」。
    ///
    /// 说明：与「添加」按钮同节奏——仓库有内容时常驻表头右侧，方便直接跳到
    /// 访达里的仓库目录；空仓库时改由空状态视图自带的入口承担，表头不重复。
    ///
    /// **iOS 上不展示**：应用容器目录没有暴露给「文件」App，打开必然失败
    /// 且毫无反馈。判定真源见 `URLOpenActionPolicy.shouldOfferFileManagerEntry`。
    static func shouldShowOpenRepositoryButton(
        hasContent: Bool,
        supportsFileManager: Bool = URLOpenActionPolicy.shouldOfferFileManagerEntry
    ) -> Bool {
        hasContent && supportsFileManager
    }
}

/// 列表选中项的自动兜底策略。
///
/// 仓库有文件、但用户还没有选择任何文件时，自动选中第一项：
/// 否则列表看上去「有内容却没有任何选中态」，用户无从判断当前播放的是哪一首。
enum AudioListAutoSelectionPolicy {
    /// 是否需要自动选中第一项。
    ///
    /// - Parameters:
    ///   - selection: 当前选中项；已选中时不得覆盖用户的既有选择。
    ///   - currentAsset: 当前播放资源；正在播放时选中态由播放事件驱动。
    ///   - displayedURLs: 已加载到列表中的文件。
    static func shouldAutoSelectFirst(
        selection: URL?,
        currentAsset: URL?,
        displayedURLs: [URL]
    ) -> Bool {
        guard selection == nil, currentAsset == nil else { return false }
        return !displayedURLs.isEmpty
    }

    /// 自动选中的目标：列表第一项。
    static func firstAutoSelectableURL(displayedURLs: [URL]) -> URL? {
        displayedURLs.first
    }
}

/// 搜索框显示策略：数据量大时才值得出现。
///
/// 列表只有寥寥几条时滚动一眼即尽，搜索框只是噪音；超过阈值后才显示。
/// 搜索进行中必须始终显示——命中结果可能把列表变得很短，
/// 藏掉输入框会让用户无法清除搜索。
enum AudioListSearchPolicy {
    /// 显示搜索框的最低条目数。
    static let minimumCountForSearch = 20

    /// - Parameters:
    ///   - totalCount: 整库总数（搜索时是命中数）。
    ///   - displayedCount: 已加载到列表中的行数（分页下可能小于总数）。
    ///   - isSearching: 是否有生效中的搜索词。
    static func shouldShowSearchField(
        totalCount: Int,
        displayedCount: Int,
        isSearching: Bool
    ) -> Bool {
        if isSearching { return true }
        return max(totalCount, displayedCount) >= minimumCountForSearch
    }
}

enum AudioListSelectionPolicy {
    static func shouldApplySelection(
        currentGeneration: Int,
        requestGeneration: Int,
        requestedURL: URL,
        selection: URL?,
        displayedURLs: [URL]
    ) -> Bool {
        currentGeneration == requestGeneration
            && representsSameAudio(requestedURL, selection)
            && displayedURLs.contains { representsSameAudio($0, requestedURL) }
    }

    /// 行展示的选中态：该行是否与当前选中项代表同一音频。
    static func isDisplayedItemSelected(_ url: URL, selection: URL?) -> Bool {
        representsSameAudio(url, selection)
    }

    static func representsSameAudio(_ lhs: URL?, _ rhs: URL?) -> Bool {
        switch (lhs, rhs) {
        case (.none, .none):
            return true
        case let (.some(lhs), .some(rhs)):
            return resolvedStandardizedPath(for: lhs) == resolvedStandardizedPath(for: rhs)
        default:
            return false
        }
    }

    private static func resolvedStandardizedPath(for url: URL) -> String {
        AudioListFileIdentity.canonicalIdentity(for: url)
    }
}

/*
 Display strategy (flat list + paged loading):
 - Only audio files in the repository are shown; folders are not displayed as groups.
 - Files in every subdirectory are flattened and displayed with one unified sort order.
 - Paged loading is used, and the next page is loaded when scrolling reaches 80%.

 Example:
   Root
   ├─ A/
   │  ├─ A1
   │  └─ A2
   └─ B/
      ├─ B1
      └─ B2

   Flattened display: A1, A2, B1, B2 (the A and B directories are hidden)

 Paged loading:
   - Initial load: 50 rows (or calculated dynamically from screen height)
   - Trigger: scroll to the last 10 rows or the 80% position
   - Automatic deduplication: prevents loading the same data twice
 */
struct AudioList: View, SuperLog {
    nonisolated static let emoji = "📬"
    nonisolated static let verbose = false

    @ObservedObject var viewModel: AudioListViewModel
    let dependencies: AudioDBDependencies
    /// 是否正有文件被拖到仓库视图上方：用于高亮拖放目标。
    var isDropping: Bool = false
    @LumiTheme private var appTheme

    init(viewModel: AudioListViewModel, dependencies: AudioDBDependencies, isDropping: Bool = false) {
        self._viewModel = ObservedObject(wrappedValue: viewModel)
        self.dependencies = dependencies
        self.isDropping = isDropping
    }

    var body: some View {
        ZStack {
            if viewModel.isRepositoryOpenFailed {
                AudioDBTips(
                    dependencies: dependencies,
                    variant: .unavailable(detail: viewModel.repositoryOpenErrorDescription ?? ""),
                    isDropping: isDropping,
                    onRetry: { viewModel.retryLoading() }
                )
            } else if viewModel.isConfirmedRepositoryEmpty {
                AudioDBTips(dependencies: dependencies, variant: .empty, isDropping: isDropping)
            } else {
                audioListView

                if viewModel.isLoading && viewModel.urls.isEmpty {
                    AudioLibrarySkeletonView(
                        phase: viewModel.loadingPhase ?? .openingLibrary,
                        onRetry: { viewModel.retryLoading() }
                    )
                } else if viewModel.urls.isEmpty && !viewModel.isLoading {
                    if viewModel.isSearching {
                        // 搜索无命中不是「空仓库」：不能引导用户去导入文件。
                        Text("No results", bundle: .module)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .accessibilityIdentifier("cisum.audio-library.no-results")
                    } else {
                        AudioDBTips(dependencies: dependencies, variant: .empty, isDropping: isDropping)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .audioDBWindowBackground(appTheme.background)
        .onAppear {
            viewModel.handleOnAppear()
        }
    }

    /// Audio list view.
    private var audioListView: some View {
        List {
            if viewModel.showsSearchField {
                AudioListSearchBar(viewModel: viewModel)
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }

            Section(header: AudioListHeader(viewModel: viewModel, dependencies: dependencies), content: {
                ForEach(Array(viewModel.urls.enumerated()), id: \.element) { index, url in
                    AudioItemView(
                        url,
                        listViewModel: viewModel,
                        isSelected: AudioListSelectionPolicy.isDisplayedItemSelected(url, selection: viewModel.selection)
                    )
                        .equatable() // Use Equatable to reduce unnecessary redraws.
                        .listRowInsets(EdgeInsets(top: 3, leading: 0, bottom: 3, trailing: 0))
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                        .onAppear {
                            // Only check for more data when approaching the threshold.
                            // This avoids calling checkLoadMore for every cell.
                            if AudioListLoadPolicy.isNearThreshold(
                                currentIndex: index,
                                loadedCount: viewModel.urls.count
                            ) {
                                viewModel.checkLoadMore(at: index)
                            }
                        }
                }
                .onDelete(perform: viewModel.deleteItems(at:))

                // Load-more indicator.
                if viewModel.isLoadingMore && !viewModel.urls.isEmpty {
                    HStack {
                        Spacer()
                        ProgressView()
                            .controlSize(.small)
                        Text("Loading more...", bundle: .module)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                    .frame(height: 44)
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                }
            })
        }
        .listStyle(.plain)
        .contentMargins(.horizontal, 0, for: .scrollContent)
        .scrollContentBackground(.hidden)
        .background(alignment: .top) {
            // 主题色环境光：列表顶部的淡染与封面卡片同源，让整库更有专辑氛围。
            AudioLibraryAmbientTint(primary: appTheme.primary, secondary: appTheme.primarySecondary)
        }
        .audioDBWindowBackground(appTheme.background)
    }
}

/// 列表表头：场景标题 + 数量说明 + 同步状态 + 仓库/导入入口。
///
/// 从「共 N」一行的功能表头升级为「标题在上、数量在下」的大标题结构；
/// 各入口与无障碍标识保持原位。
private struct AudioListHeader: View {
    @ObservedObject var viewModel: AudioListViewModel
    let dependencies: AudioDBDependencies

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Music Repository", bundle: .module)
                    .font(.title2.weight(.semibold))

                if viewModel.totalCount > 0 {
                    Text(String(localized: String.LocalizationValue("Total \(viewModel.totalCount.description)"), bundle: .module))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("cisum.audio-library.count")
                }
            }

            Spacer()

            if viewModel.isSyncing {
                HStack(spacing: 6) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Reading audiobook repository", bundle: .module)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            // 仓库目录入口：与「添加」按钮并排在表头最右侧，
            // 用户可以直接跳到访达里的音频仓库目录。
            if AudioListHeaderPolicy.shouldShowOpenRepositoryButton(
                hasContent: viewModel.totalCount > 0 || !viewModel.urls.isEmpty
            ) {
                BtnOpenRepository(dependencies: dependencies)
                    .font(.title2)
                    .labelStyle(.iconOnly)
                    .accessibilityIdentifier("cisum.audio-library.open-repository")
                    .accessibilityLabel(Text("Open repository folder", bundle: .module))
                    .help(Text("Open repository folder", bundle: .module))
            }

            // 导入入口：仓库已有内容时，表头最右侧常驻「添加」按钮，
            // 用户点开系统文件选择器即可把文件加入仓库。
            // 桌面端过去只提供拖放，非空仓库没有任何可点击的导入入口。
            if AudioListHeaderPolicy.shouldShowAddButton(
                hasContent: viewModel.totalCount > 0 || !viewModel.urls.isEmpty
            ) {
                BtnAdd(dependencies: dependencies)
                    .font(.title2)
                    .labelStyle(.iconOnly)
                    .accessibilityIdentifier("cisum.audio-library.add")
                    .accessibilityLabel(Text("Add", bundle: .module))
                    .help(Text("Add", bundle: .module))
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 6)
        .padding(.bottom, 8)
    }
}

/// 列表顶部的主题色环境光：静态淡染，不参与滚动，不拦截点击。
private struct AudioLibraryAmbientTint: View {
    let primary: Color
    let secondary: Color

    var body: some View {
        LinearGradient(
            colors: [primary.opacity(0.10), secondary.opacity(0.05), .clear],
            startPoint: .top,
            endPoint: .bottom
        )
        .frame(height: 260)
        .frame(maxHeight: .infinity, alignment: .top)
        .allowsHitTesting(false)
    }
}

/// 音乐库搜索栏。
///
/// 音乐库是扁平列表，超过一两屏后只能靠滚动找歌；搜索按标题匹配
/// （大小写与变音符号不敏感），输入防抖，清空立即恢复完整列表。
private struct AudioListSearchBar: View {
    @ObservedObject var viewModel: AudioListViewModel

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)

            TextField(String(localized: "Search", bundle: .module), text: viewModel.searchTextBinding)
                .textFieldStyle(.plain)
                .autocorrectionDisabled()
                .accessibilityIdentifier("cisum.audio-library.search")

            if viewModel.isSearching {
                Button {
                    viewModel.clearSearch()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Cancel", bundle: .module))
                .accessibilityIdentifier("cisum.audio-library.search-clear")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(0.06))
        )
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }
}
