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

    static func background(for title: String, colorScheme: ColorScheme) -> Color {
        Color(
            hue: hue(for: title),
            saturation: colorScheme == .dark ? 0.55 : 0.6,
            brightness: colorScheme == .dark ? 0.42 : 0.72
        )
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
 * Purpose: display book data read from the database as a tile with cover art and basic information.
 * Properties:
 *   - url: book URL path
 *   - title: book title
 *   - childCount: number of audio files contained in the book
 *   - cover: book cover image loaded asynchronously
 *   - state: playback state that records the last playback position
 * Usage: shown in the book list with cover art, title, file count, and playback history.
 */
struct BookTile: View, SuperThread, SuperLog, Equatable {
    nonisolated static func == (lhs: BookTile, rhs: BookTile) -> Bool {
        lhs.url == rhs.url
    }

    @ObservedObject var viewModel: BookGridViewModel
    let dependencies: BookDBViewDependencies
    @Environment(\.colorScheme) private var colorScheme

    @State private var lastPlayedTitle: String? = nil
    @State private var cover: Image? = nil
    @State private var tileSize: CGSize = .init(width: 150, height: 200)
    @State private var stateRevision: Int = 0
    /// 当前 `cover` 属于哪个（书, 库根目录）组合。
    ///
    /// 只有这个组合变了才清空封面；播放状态变化（`stateRevision`）不能
    /// 动已解码的封面，否则每次播放进度刷新都会闪一下并重新解码。
    @State private var coverIdentity: BookTileCoverIdentity? = nil

    nonisolated static let emoji = "🖥️"
    private let verbose = false
    
    private var noCover: Bool { cover == nil }

    private var isDownloading: Bool { viewModel.isLoadingBook(url) }

    var url: URL
    var title: String
    var childCount: Int

    init(
        url: URL,
        title: String,
        childCount: Int,
        viewModel: BookGridViewModel,
        dependencies: BookDBViewDependencies
    ) {
        self.url = url
        self.title = title
        self.childCount = childCount
        self._viewModel = ObservedObject(wrappedValue: viewModel)
        self.dependencies = dependencies
    }

    var body: some View {
        ZStack {
            if let cover = cover {
                cover
                    .resizable()
                    .scaledToFill()
                    .frame(width: tileSize.width, height: tileSize.height)
                    .clipped()
            } else {
                BookTileColorPolicy.background(for: title, colorScheme: colorScheme)
            }

            HStack {
                Spacer()
                VStack {
                    Spacer()

                    if noCover {
                        Text(title)
                            .font(.title3)
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.center)
                            .lineLimit(3)
                            .minimumScaleFactor(0.7)
                            .shadow(color: .black.opacity(0.24), radius: 2, y: 1)
                            .padding(.horizontal, 10)
                    }

                    Spacer()

                    if childCount > 0, noCover {
                        Text(String(localized: String.LocalizationValue("Total \(childCount)"), bundle: .module))
                    }

                    Spacer()
                    if let lastPlayedTitle, noCover {
                        VStack(spacing: 0) {
                            HStack {
                                Image(systemName: "info")
                                Text("Last played", bundle: .module)
                            }
                            Text(lastPlayedTitle)
                                .multilineTextAlignment(.center)
                                .lineLimit(2)
                                .minimumScaleFactor(0.75)
                        }
                        .font(.footnote)
                        .padding()
                    }
                }
                Spacer()
            }
            .foregroundStyle(noCover ? Color.white : Color.primary)
        }
        .frame(width: tileSize.width)
        .frame(height: tileSize.height)
        .overlay(alignment: .topTrailing) {
            if isDownloading {
                BookTileLoadingBadge(progress: viewModel.downloadProgress)
                    .padding(8)
                    .allowsHitTesting(false)
            }
        }
        .overlay(alignment: .bottomLeading) {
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
}

// MARK: - Action

extension BookTile {
    /// 书块封面长边像素上限：150×200pt 在 3x 屏上约 450px，留一点余量。
    private nonisolated static let coverMaxPixelSize = 600

    @MainActor
    func loadTileData() async {
        let bookURL = url
        let identity = BookTileCoverIdentity(bookURL: bookURL, dbRoot: dependencies.dbRoot)
        if identity != coverIdentity {
            cover = nil
            coverIdentity = identity
        }
        lastPlayedTitle = nil

        guard let bookLibrary = dependencies.bookLibrary else { return }

        let bookTitle = title
        let logPrefix = t

        if verbose {
            os_log("\(logPrefix)Loading cover art for \(bookTitle)")
        }

        let coverData = await bookLibrary.coverData(for: bookURL)
        let playbackState = await bookLibrary.playbackState(for: bookURL)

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
        lastPlayedTitle = playbackState?.currentURL?.lastPathComponent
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

// MARK: - Preview

#if os(macOS)

#endif