import MagicKit
import LumiUI
import OSLog
import ProviderBook
import SwiftUI

struct BookTileLoadIdentity: Equatable {
    let bookURL: URL
    let dbRoot: URL
    let stateRevision: Int
}

/// 书块封面所代表的（书, 库根目录）组合；决定何时才该丢弃当前封面。
struct BookTileCoverIdentity: Equatable {
    let bookURL: URL
    let dbRoot: URL
}

enum BookTileColorPolicy {
    private static let offsetBasis: UInt64 = 14_695_981_039_346_656_037
    private static let prime: UInt64 = 1_099_511_628_211

    static func hue(for title: String) -> Double {
        let hash = title.unicodeScalars.reduce(offsetBasis) { partialResult, scalar in
            (partialResult ^ UInt64(scalar.value)) &* prime
        }
        return Double(hash % 360) / 360
    }
}

enum BookTileStateRefreshPolicy {
    static func shouldReloadTile(bookURL: URL, updatedBookURL: URL?) -> Bool {
        guard let updatedBookURL else { return false }
        return BookPlaybackOrdering.representsSameFile(bookURL, updatedBookURL)
    }

    static func nextRevision(after revision: Int) -> Int {
        revision + 1
    }
}

/**
 * Purpose: display a book as an artwork tile with generated cover, title, episode progress and playback states.
 * Properties:
 *   - url: book URL path
 *   - title: book title
 *   - childCount: number of audio files contained in the book
 *   - isSelected: whether this book is the currently playing selection (accent ring on the cover)
 *   - accent: app theme accent color for the ring and progress bar
 *   - cover: book cover image loaded asynchronously; falls back to `BookGeneratedCover`
 *   - playback / playableChildren: drive the "Episode X of N" subtitle and progress bar
 * Usage: shown in the book grid with cover art above and meta information below.
 */
struct BookTile: View, SuperThread, SuperLog, Equatable {
    nonisolated static func == (lhs: BookTile, rhs: BookTile) -> Bool {
        lhs.url == rhs.url && lhs.isSelected == rhs.isSelected
    }

    @ObservedObject var viewModel: BookGridViewModel
    let dependencies: BookDBViewDependencies
    let accent: Color
    var isSelected: Bool = false

    @State private var playback: BookPlaybackStateDTO? = nil
    @State private var playableChildren: [URL] = []
    @State private var cover: Image? = nil
    /// 当前 `cover` 属于哪个（书, 库根目录）组合。
    ///
    /// 只有这个组合变了才清空封面；播放状态变化（`stateRevision`）不能
    /// 动已解码的封面，否则每次播放进度刷新都会闪一下并重新解码。
    @State private var coverIdentity: BookTileCoverIdentity? = nil
    @State private var stateRevision: Int = 0

    nonisolated static let emoji = "🖥️"
    private let verbose = false

    private var isDownloading: Bool { viewModel.isLoadingBook(url) }

    var url: URL
    var title: String
    var childCount: Int

    init(
        url: URL,
        title: String,
        childCount: Int,
        isSelected: Bool = false,
        accent: Color,
        viewModel: BookGridViewModel,
        dependencies: BookDBViewDependencies
    ) {
        self.url = url
        self.title = title
        self.childCount = childCount
        self.isSelected = isSelected
        self.accent = accent
        self._viewModel = ObservedObject(wrappedValue: viewModel)
        self.dependencies = dependencies
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            coverArea
            textArea
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: BookTileLoadIdentity(bookURL: url, dbRoot: dependencies.dbRoot, stateRevision: stateRevision)) {
            await loadTileData()
        }
        .onChange(of: viewModel.lastStateUpdatedURL) { _, updatedURL in
            guard BookTileStateRefreshPolicy.shouldReloadTile(bookURL: url, updatedBookURL: updatedURL) else {
                return
            }
            stateRevision = BookTileStateRefreshPolicy.nextRevision(after: stateRevision)
        }
    }

    // MARK: - Cover

    private var coverArea: some View {
        ZStack {
            Color.clear
            if let cover = cover {
                cover
                    .resizable()
                    .scaledToFill()
            } else {
                BookGeneratedCover(title: title)
            }
        }
        .aspectRatio(4 / 5, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .shadow(color: .black.opacity(0.26), radius: 10, y: 4)
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(isSelected ? accent : .clear, lineWidth: 2)
                .animation(.easeInOut(duration: 0.2), value: isSelected)
        )
        .overlay(alignment: .topTrailing) {
            if isDownloading {
                BookTileLoadingBadge(progress: viewModel.downloadProgress)
                    .padding(8)
                    .allowsHitTesting(false)
            }
        }
        .overlay(alignment: .bottom) {
            if isDownloading, let progress = viewModel.downloadProgress {
                GeometryReader { proxy in
                    Rectangle()
                        .fill(Color.white)
                        .frame(width: proxy.size.width * progress, height: 3)
                }
                .frame(height: 3)
                .allowsHitTesting(false)
            }
        }
    }

    // MARK: - Text below cover

    private var textArea: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)
                .truncationMode(.tail)

            if let fraction {
                ProgressView(value: fraction)
                    .tint(accent)
                    .scaleEffect(y: 0.65)
            }

            if let subtitle {
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .padding(.horizontal, 2)
    }

    /// 1 基集数：当前章节在排序后的可播放章节列表中的位置；未知返回 `nil`。
    private var episodeIndex: Int? {
        guard let current = playback?.currentURL else { return nil }
        return playableChildren
            .firstIndex { BookPlaybackOrdering.representsSameFile($0, current) }
            .map { $0 + 1 }
    }

    private var episodeCount: Int? {
        playableChildren.count > 1 ? playableChildren.count : nil
    }

    private var fraction: Double? {
        BookTrackDisplayPolicy.progressFraction(
            episodeIndex: episodeIndex,
            episodeCount: episodeCount
        )
    }

    private var subtitle: String? {
        BookTrackDisplayPolicy.tileSubtitle(
            episodeIndex: episodeIndex,
            episodeCount: episodeCount,
            fallbackCount: childCount,
            hasPlaybackState: playback != nil
        )
    }
}

// MARK: - Action

extension BookTile {
    /// 书块封面长边像素上限：150pt 宽的 4:5 封面在 3x 屏约 450px，留一点余量。
    private nonisolated static let coverMaxPixelSize = 600

    @MainActor
    func loadTileData() async {
        let bookURL = url
        let identity = BookTileCoverIdentity(bookURL: bookURL, dbRoot: dependencies.dbRoot)
        if identity != coverIdentity {
            cover = nil
            coverIdentity = identity
        }
        playback = nil
        playableChildren = []

        guard let bookLibrary = dependencies.bookLibrary else { return }

        let coverData = await bookLibrary.coverData(for: bookURL)
        let playbackState = await bookLibrary.playbackState(for: bookURL)
        let children = await viewModel.playableChildrenLoader(bookURL)

        guard !Task.isCancelled else {
            return
        }

        // 解码在后台线程按格子尺寸降采样完成，主 actor 只接收结果。
        let image = await CoverImageDecoder.image(
            from: coverData,
            maxPixelSize: Self.coverMaxPixelSize
        )

        guard !Task.isCancelled else {
            return
        }

        cover = image
        playback = playbackState
        playableChildren = children
    }
}

// MARK: - Loading badge

/// 书块右上角的载入胶囊：来源（iCloud）+ 真实百分比；
/// 0% 时改用不确定指示器，避免冻结的 0% 被读作卡死。
private struct BookTileLoadingBadge: View {
    let progress: Double?

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "icloud.and.arrow.down")
                .font(.caption2)

            if let progress {
                Text(verbatim: BookGridLoadingPolicy.progressLabel(progress))
                    .font(.caption2)
                    .monospacedDigit()
            } else {
                ProgressView()
                    .controlSize(.mini)
                    .tint(.white)
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Capsule().fill(Color.black.opacity(0.55)))
        .accessibilityHidden(true)
    }
}
