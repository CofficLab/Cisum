import MagicKit
import LumiUI
import OSLog
import ProviderBook
import SwiftUI

enum BookGridUpdatePolicy {
    static func shouldApplyResult(currentGeneration: Int, resultGeneration: Int) -> Bool {
        currentGeneration == resultGeneration
    }

    static func nextGeneration(after generation: Int) -> Int {
        generation + 1
    }
}

enum BookGridPlaybackRequestPolicy {
    static func shouldApplyResult(
        currentGeneration: Int,
        resultGeneration: Int,
        requestedBookURL: URL,
        selectedBookURL: URL?,
        displayedBooks: [BookDTO]
    ) -> Bool {
        currentGeneration == resultGeneration
            && BookGridSelectionPolicy.representsSelectedBook(requestedBookURL, selectedURL: selectedBookURL)
            && BookGridSelectionPolicy.containsSelectedBook(requestedBookURL, in: displayedBooks)
    }

    static func shouldReportNoPlayableChapters(
        currentGeneration: Int,
        resultGeneration: Int,
        requestedBookURL: URL,
        selectedBookURL: URL?,
        displayedBooks: [BookDTO]
    ) -> Bool {
        shouldApplyResult(
            currentGeneration: currentGeneration,
            resultGeneration: resultGeneration,
            requestedBookURL: requestedBookURL,
            selectedBookURL: selectedBookURL,
            displayedBooks: displayedBooks
        )
    }

    static func generationAfterInvalidatingPendingPlayback(_ generation: Int) -> Int {
        generation + 1
    }
}

enum BookGridSelectionPolicy {
    static func representsSelectedBook(_ bookURL: URL, selectedURL: URL?) -> Bool {
        guard let selectedURL else { return false }
        return BookPlaybackOrdering.representsSameFile(bookURL, selectedURL)
    }

    static func containsSelectedBook(_ selectedURL: URL, in books: [BookDTO]) -> Bool {
        books.contains {
            representsSelectedBook($0.url, selectedURL: selectedURL)
        }
    }

    static func selectionLabel(bookTitle: String) -> String {
        String(localized: "Select \(bookTitle)", bundle: .module)
    }
}

enum BookGridPlayableChildrenLoader {
    /// In-memory cache for scanned playable children to avoid repeated directory I/O.
    /// Key: standardized book URL path, Value: sorted playable child URLs.
    nonisolated(unsafe) private static var cache: [String: [URL]] = [:]
    /// 缓存代际。每次失效递增：失效之前发起的扫描不允许再写回缓存，
    /// 否则一次在途扫描会把已删除的章节重新写进缓存。
    nonisolated(unsafe) private static var generation = 0

    static func load(for bookURL: URL) async -> [URL] {
        let key = cacheKey(for: bookURL)

        if let cached = cache[key] {
            return cached
        }

        let generation = self.generation
        let result = await Task.detached(priority: .userInitiated) {
            BookPlaybackOrdering.playableChildren(for: bookURL)
        }.value

        guard generation == self.generation else { return result }
        cache[key] = result
        return result
    }

    /// Invalidates the entire playable children cache.
    /// Called when books are refreshed, deleted, or synced.
    static func invalidateCache() {
        generation += 1
        cache.removeAll()
    }

    /// Invalidates cache for a specific book URL.
    static func invalidateCache(for bookURL: URL) {
        generation += 1
        cache.removeValue(forKey: cacheKey(for: bookURL))
    }

    private static func cacheKey(for url: URL) -> String {
        url.resolvingSymlinksInPath().standardizedFileURL.path
    }
}

struct BookGrid: View, SuperLog, SuperThread, SuperEvent {
    @LumiTheme private var appTheme
    nonisolated static let emoji = "📖"
    nonisolated static let verbose = false

    @ObservedObject var viewModel: BookGridViewModel
    let dependencies: BookDBViewDependencies
    let requestImport: @MainActor @Sendable () -> Void
    /// 是否正有文件被拖到仓库视图上方：用于高亮拖放目标。
    var isDropping: Bool = false

    /// Total book count.
    var total: Int { viewModel.books.count }

    /// Whether tips should be shown.
    var showTips: Bool {
        false
    }

    init(
        viewModel: BookGridViewModel,
        dependencies: BookDBViewDependencies,
        requestImport: @escaping @MainActor @Sendable () -> Void,
        isDropping: Bool = false
    ) {
        self._viewModel = ObservedObject(wrappedValue: viewModel)
        self.dependencies = dependencies
        self.requestImport = requestImport
        self.isDropping = isDropping
    }

    var body: some View {
        Group {
            if viewModel.isRepositoryUnavailable {
                BookDBUnavailableView(
                    errorDescription: viewModel.repositoryOpenErrorDescription
                        ?? String(localized: "Unavailable", bundle: .module),
                    onRetry: { viewModel.retryLoading() }
                )
            } else if viewModel.isLoading {
                BookDBTips(dependencies: dependencies, requestImport: requestImport, variant: .loading)
            } else if total == 0 {
                BookDBTips(
                    dependencies: dependencies,
                    requestImport: requestImport,
                    variant: .empty,
                    isDropping: isDropping
                )
            } else {
                VStack(spacing: 0) {
                    HStack {
                        Text(String(localized: String.LocalizationValue("Total \(total)"), bundle: .module))
                        Spacer()
                        if viewModel.isSyncing {
                            HStack(spacing: 6) {
                                ProgressView()
                                    .controlSize(.small)
                                Text("Reading book repository", bundle: .module)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(.horizontal)
                    .padding(.bottom, 5)

                    ScrollView {
                        VStack(spacing: 0) {
                            if let summary = viewModel.continueSummary {
                                BookContinueCard(
                                    summary: summary,
                                    accent: appTheme.primary,
                                    dependencies: dependencies,
                                    resume: { viewModel.handleContinueTap() }
                                )
                                .padding(.horizontal, 16)
                                .padding(.top, 4)
                                .padding(.bottom, 8)
                            }

                            LazyVGrid(columns: [
                                GridItem(.adaptive(minimum: 150), spacing: 12),
                            ], alignment: .center, spacing: 16, pinnedViews: [.sectionHeaders]) {
                                ForEach(viewModel.books) { item in
                                    let isSelected = BookGridSelectionPolicy.representsSelectedBook(
                                        item.url,
                                        selectedURL: viewModel.selectedBookURL
                                    )

                                    BookTile(
                                        url: item.url,
                                        title: item.bookTitle,
                                        childCount: item.childCount,
                                        isSelected: isSelected,
                                        accent: appTheme.primary,
                                        viewModel: viewModel,
                                        dependencies: dependencies
                                    )
                                        .onTapGesture {
                                            viewModel.handleBookTap(book: item)
                                        }
                                        .accessibilityElement(children: .combine)
                                        .accessibilityLabel(BookGridSelectionPolicy.selectionLabel(bookTitle: item.bookTitle))
                                        .accessibilityValue(accessibilityValue(for: item))
                                        .accessibilityIdentifier(accessibilityIdentifier(for: item))
                                        .accessibilityAddTraits(.isButton)
                                        .accessibilityAction {
                                            viewModel.handleBookTap(book: item)
                                        }
                                        .help(BookGridSelectionPolicy.selectionLabel(bookTitle: item.bookTitle))
                                }
                            }
                            .padding()
                        }
                    }
                }
            }
        }
        .onAppear {
            if Self.verbose { os_log("\(Self.t)📖 BookGrid onAppear") }
            Task { @MainActor in
                if Self.verbose { os_log("\(Self.t)📖 BookGrid provider: \(dependencies.bookLibrary == nil ? "nil" : "available")") }
                viewModel.bind(library: dependencies.bookLibrary)
                viewModel.handleOnAppear()
            }
        }
        .onDisappear {
            viewModel.handleOnDisappear()
        }
    }

    /// 载入中的书块把进度并入替代文本，避免胶囊在合并元素里丢失。
    private func accessibilityValue(for item: BookDTO) -> Text {
        guard viewModel.isLoadingBook(item.url) else { return Text(verbatim: "") }
        return Text(verbatim: BookGridLoadingPolicy.accessibilityValue(
            bookTitle: item.bookTitle,
            progress: viewModel.downloadProgress
        ))
    }

    /// 载入中的书块向 UI 测试暴露专属标识。
    private func accessibilityIdentifier(for item: BookDTO) -> String {
        viewModel.isLoadingBook(item.url) ? "cisum.book.download.badge" : ""
    }
}

// MARK: - Preview

#if os(macOS)

#endif