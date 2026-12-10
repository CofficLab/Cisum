import CoreGraphics
import Foundation
import ImageIO
import ProviderBook
import SwiftUI
import Testing
@testable import PluginBookScene

// MARK: - 替身

/// 可计数的书库替身：记录封面被取了几次，用来断言「同书切章不重复解码」。
@MainActor
private final class HeroLibraryStub: BookHeroLibraryCapability {
    var bookDisk: URL?
    var booksValue: [BookDTO]
    var coverDataValue: Data?
    /// 模拟 iCloud 下载封面需要时间。
    var coverDelayNanoseconds: UInt64 = 0
    private(set) var coverDataCallCount = 0

    init(bookDisk: URL?, books: [BookDTO], coverData: Data?) {
        self.bookDisk = bookDisk
        self.booksValue = books
        self.coverDataValue = coverData
    }

    func books() async -> [BookDTO] { booksValue }

    func coverData(for bookURL: URL) async -> Data? {
        coverDataCallCount += 1
        if coverDelayNanoseconds > 0 {
            try? await Task.sleep(nanoseconds: coverDelayNanoseconds)
        }
        return coverDataValue
    }

    func addObserver(
        _ callback: @escaping (BookHeroLibraryEvent) -> Void
    ) -> any BookHeroLibraryObserverHandle {
        HeroObserverHandle()
    }
}

@MainActor
private final class HeroPlaybackStub: BookHeroPlaybackCapability {
    var currentURL: URL?

    init(currentURL: URL?) {
        self.currentURL = currentURL
    }

    func addObserver(
        _ callback: @escaping (BookHeroPlaybackEvent) -> Void
    ) -> any BookHeroPlaybackObserverHandle {
        HeroObserverHandle()
    }
}

@MainActor
private final class HeroObserverHandle: BookHeroLibraryObserverHandle, BookHeroPlaybackObserverHandle {
    func cancel() {}
}

// MARK: - 封面区解码行为

/// #118：切章不得让封面区闪白，也不得重复取封面 / 重复解码。
@MainActor
struct BookHeroCoverLoadingTests {
    private func makeFixture() throws -> (
        root: URL,
        bookURL: URL,
        chapterOne: URL,
        chapterTwo: URL,
        coverData: Data
    ) {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("BookHeroVM-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let bookURL = root.appendingPathComponent("三体", isDirectory: true)
        try FileManager.default.createDirectory(at: bookURL, withIntermediateDirectories: true)
        return (
            root,
            bookURL,
            bookURL.appendingPathComponent("第一章.m4b"),
            bookURL.appendingPathComponent("第二章.m4b"),
            try Self.pngData(width: 240, height: 240)
        )
    }

    @Test("同书切章：封面不闪白、不重复取封面")
    func chapterChangeKeepsCoverAndSkipsRefetch() async throws {
        let fixture = try makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }

        let library = HeroLibraryStub(
            bookDisk: fixture.root,
            books: [
                BookDTO(
                    url: fixture.bookURL,
                    bookTitle: "三体",
                    childCount: 2,
                    isCollection: true,
                    order: 0
                )
            ],
            coverData: fixture.coverData
        )
        let viewModel = BookHeroViewModel(playback: nil, library: library)

        viewModel.applyAssetChanged(fixture.chapterOne)
        try await Self.waitUntil { viewModel.cover != nil }

        // 等书库列表加载引发的第二次解析落定，再取基线。
        try await Task.sleep(nanoseconds: 300_000_000)
        let baseline = library.coverDataCallCount
        #expect(baseline >= 1)

        viewModel.applyAssetChanged(fixture.chapterTwo)

        // 切章瞬间封面必须还在（不闪白），章节标题已更新。
        #expect(viewModel.cover != nil)
        #expect(viewModel.subject?.chapterTitle == "第二章")

        try await Task.sleep(nanoseconds: 200_000_000)

        // 同一本书封面没变，不应重新取封面解码。
        #expect(library.coverDataCallCount == baseline)
    }

    @Test("换书：旧封面保持可见直到新封面就绪")
    func bookChangeKeepsOldCoverWhileNewOneLoads() async throws {
        let fixture = try makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }

        let otherBookURL = fixture.root.appendingPathComponent("球状闪电", isDirectory: true)
        try FileManager.default.createDirectory(at: otherBookURL, withIntermediateDirectories: true)
        let otherChapter = otherBookURL.appendingPathComponent("第一章.m4b")

        let library = HeroLibraryStub(
            bookDisk: fixture.root,
            books: [
                BookDTO(
                    url: fixture.bookURL,
                    bookTitle: "三体",
                    childCount: 2,
                    isCollection: true,
                    order: 0
                ),
                BookDTO(
                    url: otherBookURL,
                    bookTitle: "球状闪电",
                    childCount: 1,
                    isCollection: true,
                    order: 1
                ),
            ],
            coverData: fixture.coverData
        )
        let viewModel = BookHeroViewModel(playback: nil, library: library)

        viewModel.applyAssetChanged(fixture.chapterOne)
        try await Self.waitUntil { viewModel.cover != nil }
        try await Task.sleep(nanoseconds: 300_000_000)
        let baseline = library.coverDataCallCount

        // 新封面的读取会变慢，期间旧封面必须继续展示。
        library.coverDelayNanoseconds = 300_000_000
        viewModel.applyAssetChanged(otherChapter)

        #expect(viewModel.cover != nil)
        #expect(viewModel.subject?.bookTitle == "球状闪电")

        try await Self.waitUntil { library.coverDataCallCount == baseline + 1 }
        try await Self.waitUntil { viewModel.cover != nil }
    }

    private static func waitUntil(
        timeout: TimeInterval = 2,
        _ condition: @escaping () -> Bool
    ) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        Issue.record("等待条件在 \(timeout)s 内未成立")
    }

    private static func pngData(width: Int, height: Int) throws -> Data {
        let context = try #require(
            CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        context.setFillColor(CGColor(red: 0.4, green: 0.3, blue: 0.7, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = try #require(context.makeImage())

        let data = NSMutableData()
        let destination = try #require(
            CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil)
        )
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }
}
