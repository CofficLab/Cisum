import AVFoundation
import Foundation
import MagicKit
import LumiUI
import OSLog
import ProviderBook
import SwiftUI

/// Thread-safe request cache that memoizes results (including misses) and
/// coalesces concurrent loads for the same key.
///
/// `BookCoverRepo` is called from multiple unstructured tasks, so all compound
/// cache operations (lookup/create/remove) must happen under the same lock.
final class CoalescingRequestCache<Value>: @unchecked Sendable {
    private enum CachedValue {
        case value(Value)
        case missing

        var value: Value? {
            switch self {
            case let .value(value): value
            case .missing: nil
            }
        }
    }

    private struct InFlightRequest {
        let id: UUID
        let task: Task<Value?, Never>
    }

    private enum Lookup {
        case cached(Value?)
        case inFlight(Task<Value?, Never>)
    }

    private let lock = NSLock()
    private var results: [String: CachedValue] = [:]
    private var inFlightRequests: [String: InFlightRequest] = [:]

    func value(
        for key: String,
        loader: @escaping @Sendable () async -> Value?
    ) async -> Value? {
        let lookup = lock.withLock { () -> Lookup in
            if let cached = results[key] {
                return .cached(cached.value)
            }

            if let request = inFlightRequests[key] {
                return .inFlight(request.task)
            }

            let requestID = UUID()
            let task = Task { [self] in
                let result = await loader()
                finish(result, for: key, requestID: requestID)
                return result
            }
            inFlightRequests[key] = InFlightRequest(id: requestID, task: task)
            return .inFlight(task)
        }

        switch lookup {
        case let .cached(value):
            return value
        case let .inFlight(task):
            return await task.value
        }
    }

    func clear() {
        let tasks = lock.withLock {
            results.removeAll()
            let tasks = inFlightRequests.values.map(\.task)
            inFlightRequests.removeAll()
            return tasks
        }
        tasks.forEach { $0.cancel() }
    }

    func clear(forKeyPrefix prefix: String) {
        let tasks = lock.withLock {
            results = results.filter { !$0.key.hasPrefix(prefix) }
            let matchingRequests = inFlightRequests.filter { $0.key.hasPrefix(prefix) }
            for key in matchingRequests.keys {
                inFlightRequests.removeValue(forKey: key)
            }
            return matchingRequests.values.map(\.task)
        }
        tasks.forEach { $0.cancel() }
    }

    private func finish(_ result: Value?, for key: String, requestID: UUID) {
        lock.withLock {
            // A cache clear may have removed this request while its loader was
            // finishing. In that case, do not restore the stale result.
            guard inFlightRequests[key]?.id == requestID else { return }
            results[key] = result.map(CachedValue.value) ?? .missing
            inFlightRequests.removeValue(forKey: key)
        }
    }
}

/// Image cache used by the thumbnail-size cover API.
typealias BookCoverCache = CoalescingRequestCache<Image>

/// 专门负责书籍封面图获取的仓库类
public final class BookCoverRepo: ObservableObject, SuperLog, @unchecked Sendable {
    public nonisolated static let emoji = "🖼️"
    private let verbose = false
    private nonisolated static let supportedCoverExtensions: Set<String> = [
        "apng",
        "bmp",
        "gif",
        "heic",
        "heif",
        "jpeg",
        "jpg",
        "png",
        "tif",
        "tiff",
        "webp",
    ]
    private nonisolated static let preferredCoverNames = [
        "cover",
        "folder",
        "front",
        "poster",
        "thumbnail",
    ]

    // MARK: - In-flight Deduplication & Cache

    private nonisolated static let coverCache = BookCoverCache()
    private nonisolated static let coverDataCache = CoalescingRequestCache<Data>()

    /// Cache key: standardized URL path + thumbnail size
    private static func cacheKey(for url: URL, size: CGSize) -> String {
        "\(url.resolvingSymlinksInPath().standardizedFileURL.path)_\(Int(size.width))x\(Int(size.height))"
    }

    private static func dataCacheKey(for url: URL) -> String {
        "\(url.resolvingSymlinksInPath().standardizedFileURL.path)#data"
    }

    // MARK: - Public Methods

    /// 获取书籍封面图
    /// - Parameters:
    ///   - url: 书籍URL
    ///   - thumbnailSize: 缩略图尺寸
    /// - Returns: 封面图，如果未找到则返回nil
    func getCover(for url: URL, thumbnailSize: CGSize) async -> Image? {
        let key = Self.cacheKey(for: url, size: thumbnailSize)
        return await Self.coverCache.value(for: key) { [verbose] in
            do {
                let result = try await Self.findCoverRecursively(in: url, thumbnailSize: thumbnailSize, verbose: verbose)
                return result
            } catch {
                os_log(.error, "\(Self.t)Failed to find cover for \(url.lastPathComponent): \(error.localizedDescription)")
                return nil
            }
        }
    }

    /// Returns raw cover image data so a View plugin can perform
    /// platform-specific image decoding without depending on this repository
    /// type.
    ///
    /// Resolution order: a cover image file inside the book folder first,
    /// then embedded artwork (ID3/APIC, iTunes cover art) from the first
    /// playable audio file. Both outcomes are cached.
    public func getCoverData(for url: URL) async -> Data? {
        let key = Self.dataCacheKey(for: url)
        return await Self.coverDataCache.value(for: key) { [verbose] in
            await Task.detached(priority: .background) {
                await Self.loadCoverData(for: url, verbose: verbose)
            }.value
        }
    }

    /// Clears the cover cache. Call when books are refreshed or deleted.
    public static func clearCache() {
        coverCache.clear()
        coverDataCache.clear()
    }

    /// Clears cache for a specific book URL.
    static func clearCache(for url: URL) {
        let path = url.resolvingSymlinksInPath().standardizedFileURL.path
        coverCache.clear(forKeyPrefix: path + "_")
        coverDataCache.clear(forKeyPrefix: dataCacheKey(for: url))
    }

    // MARK: - Private Methods

    /// 递归查找封面图
    /// - Parameters:
    ///   - url: 目录URL
    ///   - thumbnailSize: 缩略图尺寸
    ///   - verbose: 是否输出详细日志
    /// - Returns: 封面图，如果未找到则返回nil
    private static func findCoverRecursively(in url: URL, thumbnailSize: CGSize, verbose: Bool) async throws -> Image? {
        // 确保在后台线程执行文件系统操作
        return try await withCheckedThrowingContinuation { continuation in
            Task.detached(priority: .background) {
                do {
                    if verbose {
                        os_log("\(Self.t)findCoverRecursively \(url.title)")
                    }
                    let candidates = coverCandidates(in: url)

                    // 首先检查当前层级的文件
                    for child in candidates.files {
                        // 跳过未下载的 iCloud 文件
                        if child.checkIsICloud(verbose: false) && child.isNotDownloaded {
                            continue
                        }

                        if let cover = try await child.thumbnailImage(
                            size: thumbnailSize,
                            useDefaultIcon: false,
                            verbose: verbose,
                            reason: "BookCoverRepo"
                        ) {
                            continuation.resume(returning: cover)
                            return
                        }
                    }

                    // 如果当前层级没有找到封面，递归查找子文件夹
                    for child in candidates.folders {
                        if let cover = try await findCoverRecursively(in: child, thumbnailSize: thumbnailSize, verbose: verbose) {
                            continuation.resume(returning: cover)
                            return
                        }
                    }

                    continuation.resume(returning: nil)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private static func findCoverURL(in url: URL) -> URL? {
        let candidates = coverCandidates(in: url)
        for file in candidates.files {
            guard isCoverImageCandidate(file) else { continue }
            if file.checkIsICloud(verbose: false) && file.isNotDownloaded { continue }
            if let data = try? Data(contentsOf: file), !data.isEmpty { return file }
        }
        for folder in candidates.folders {
            if let coverURL = findCoverURL(in: folder) { return coverURL }
        }
        return nil
    }

    private static func loadCoverData(for url: URL, verbose: Bool) async -> Data? {
        if let coverURL = findCoverURL(in: url),
           let data = try? Data(contentsOf: coverURL),
           !data.isEmpty {
            return data
        }

        guard let audioURL = firstPlayableAudioFile(in: url) else { return nil }

        if verbose {
            os_log("\(Self.t)No cover file for \(url.title); reading embedded artwork from \(audioURL.lastPathComponent)")
        }

        return await embeddedArtworkData(in: audioURL)
    }

    /// First playable chapter in deterministic path order. Collections may
    /// nest chapters arbitrarily deep; single-file books resolve to the file
    /// itself.
    static func firstPlayableAudioFile(in url: URL) -> URL? {
        url.flatten()
            .filter { BookPluginInfo.supportedExtensions.contains($0.pathExtension.lowercased()) }
            .filter { !($0.checkIsICloud(verbose: false) && $0.isNotDownloaded) }
            .sorted {
                $0.standardizedFileURL.path.localizedStandardCompare($1.standardizedFileURL.path) == .orderedAscending
            }
            .first
    }

    private static let metadataArtworkKeys: [AVMetadataKey] = [
        .commonKeyArtwork,
        .id3MetadataKeyAttachedPicture,
        .iTunesMetadataKeyCoverArt,
    ]

    /// Reads embedded artwork bytes from an audio file's common metadata.
    private static func embeddedArtworkData(in audioURL: URL) async -> Data? {
        let asset = AVURLAsset(url: audioURL)
        guard let commonMetadata = try? await asset.load(.commonMetadata),
              !commonMetadata.isEmpty else {
            return nil
        }

        for key in metadataArtworkKeys {
            let items = AVMetadataItem.metadataItems(
                from: commonMetadata,
                withKey: key,
                keySpace: .common
            )

            for item in items {
                if let data = try? await item.load(.dataValue), !data.isEmpty {
                    return data
                }
            }
        }

        return nil
    }

    static func coverCandidates(in url: URL) -> (files: [URL], folders: [URL]) {
        guard url.isFolder else {
            return ([url], [])
        }

        let children = url.getChildren().sorted {
            $0.standardizedFileURL.path.localizedStandardCompare($1.standardizedFileURL.path) == .orderedAscending
        }
        return (
            files: children.filter { !$0.isFolder && isCoverImageCandidate($0) }
                .sorted(by: coverFileSort),
            folders: children.filter(\.isFolder)
        )
    }

    static func isCoverImageCandidate(_ url: URL) -> Bool {
        supportedCoverExtensions.contains(url.pathExtension.lowercased())
    }

    private static func coverFileSort(_ lhs: URL, _ rhs: URL) -> Bool {
        let lhsRank = coverNameRank(lhs)
        let rhsRank = coverNameRank(rhs)
        if lhsRank != rhsRank {
            return lhsRank < rhsRank
        }

        return lhs.standardizedFileURL.path.localizedStandardCompare(rhs.standardizedFileURL.path) == .orderedAscending
    }

    private static func coverNameRank(_ url: URL) -> Int {
        let name = url.deletingPathExtension().lastPathComponent.lowercased()
        return preferredCoverNames.firstIndex(of: name) ?? preferredCoverNames.count
    }
}
