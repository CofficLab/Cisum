import AVFoundation
import Foundation
import Testing
@testable import ProviderBookData

/// 封面回退：目录里没有图片文件时，从第一个可播放章节的内嵌封面读取。
///
/// 夹具在运行时用 `AVAssetWriter` 合成真实的 m4a（AAC + `covr` 封面元数据），
/// 不往仓库里塞二进制文件；读回路径与线上一致，走 AVFoundation 的
/// `commonMetadata`。
struct BookCoverArtworkTests {
    @Test
    func coverDataFallsBackToEmbeddedArtworkFromFirstChapter() async throws {
        let root = Self.makeTemporaryRoot()
        let book = root.appendingPathComponent("Novel", isDirectory: true)
        try FileManager.default.createDirectory(at: book, withIntermediateDirectories: true)
        defer { Self.cleanUp(root, urls: [book]) }

        let artwork = Self.tinyPNG
        try await Self.makeM4AWithArtwork(at: book.appendingPathComponent("002 Chapter.m4a"), artwork: artwork)
        try await Self.makeM4AWithArtwork(at: book.appendingPathComponent("001 Chapter.m4a"), artwork: artwork)

        let data = await BookCoverRepo().getCoverData(for: book)
        #expect(data == artwork)
    }

    @Test
    func coverDataUsesEmbeddedArtworkForSingleFileBook() async throws {
        let root = Self.makeTemporaryRoot()
        defer { Self.cleanUp(root, urls: [root]) }

        let book = root.appendingPathComponent("Single Book.m4a")
        try await Self.makeM4AWithArtwork(at: book, artwork: Self.tinyPNG)

        let data = await BookCoverRepo().getCoverData(for: book)
        #expect(data == Self.tinyPNG)
    }

    @Test
    func coverImageFileWinsOverEmbeddedArtwork() async throws {
        let root = Self.makeTemporaryRoot()
        let book = root.appendingPathComponent("Novel", isDirectory: true)
        try FileManager.default.createDirectory(at: book, withIntermediateDirectories: true)
        defer { Self.cleanUp(root, urls: [book]) }

        let coverBytes = Data([0xFF, 0xD8, 0xFF, 0xE0])
        try coverBytes.write(to: book.appendingPathComponent("cover.jpg"))
        try await Self.makeM4AWithArtwork(at: book.appendingPathComponent("001 Chapter.m4a"), artwork: Self.tinyPNG)

        let data = await BookCoverRepo().getCoverData(for: book)
        #expect(data == coverBytes)
    }

    @Test
    func coverDataCachesMissesUntilInvalidated() async throws {
        let root = Self.makeTemporaryRoot()
        let book = root.appendingPathComponent("Novel", isDirectory: true)
        try FileManager.default.createDirectory(at: book, withIntermediateDirectories: true)
        defer { Self.cleanUp(root, urls: [book]) }
        try Data("audio".utf8).write(to: book.appendingPathComponent("001.mp3"))

        let repository = BookCoverRepo()
        #expect(await repository.getCoverData(for: book) == nil)

        let coverBytes = Data([0xFF, 0xD8, 0xFF, 0xE0])
        try coverBytes.write(to: book.appendingPathComponent("cover.jpg"))
        #expect(await repository.getCoverData(for: book) == nil)

        BookCoverRepo.clearCache(for: book)
        #expect(await repository.getCoverData(for: book) == coverBytes)
    }

    @Test
    func firstPlayableAudioFilePrefersEarliestChapterAndSkipsImages() throws {
        let root = Self.makeTemporaryRoot()
        let book = root.appendingPathComponent("Novel", isDirectory: true)
        let nested = book.appendingPathComponent("Nested", isDirectory: true)
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        defer { Self.cleanUp(root, urls: [book]) }

        try Data([0x01]).write(to: book.appendingPathComponent("002.mp3"))
        try Data([0x02]).write(to: book.appendingPathComponent("001.m4b"))
        try Data([0x03]).write(to: book.appendingPathComponent("cover.jpg"))
        try Data([0x04]).write(to: nested.appendingPathComponent("000.flac"))

        #expect(BookCoverRepo.firstPlayableAudioFile(in: book)?.lastPathComponent == "001.m4b")
        #expect(BookCoverRepo.firstPlayableAudioFile(in: book.appendingPathComponent("cover.jpg")) == nil)
    }
}

// MARK: - Fixtures

private extension BookCoverArtworkTests {
    /// 1x1 透明 PNG。
    static let tinyPNG = Data(base64Encoded:
        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=="
    )!

    static func makeTemporaryRoot() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("BookCoverArtwork-\(UUID().uuidString)", isDirectory: true)
    }

    static func cleanUp(_ root: URL, urls: [URL]) {
        urls.forEach { BookCoverRepo.clearCache(for: $0) }
        try? FileManager.default.removeItem(at: root)
    }

    /// 合成一个真实的 m4a：单声道 AAC + iTunes `covr` 封面元数据。
    static func makeM4AWithArtwork(
        at url: URL,
        artwork: Data,
        duration: TimeInterval = 0.2
    ) async throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try? FileManager.default.removeItem(at: url)

        let sampleRate = 44_100.0
        let writer = try AVAssetWriter(outputURL: url, fileType: .m4a)

        let artworkItem = AVMutableMetadataItem()
        artworkItem.keySpace = .iTunes
        artworkItem.key = AVMetadataKey.iTunesMetadataKeyCoverArt.rawValue as NSString
        artworkItem.value = artwork as NSData
        writer.metadata = [artworkItem]

        let input = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: 64_000,
        ])
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? FixtureError.writerStartFailed }
        writer.startSession(atSourceTime: .zero)

        var asbd = AudioStreamBasicDescription(
            mSampleRate: sampleRate,
            mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked,
            mBytesPerPacket: 2,
            mFramesPerPacket: 1,
            mBytesPerFrame: 2,
            mChannelsPerFrame: 1,
            mBitsPerChannel: 16,
            mReserved: 0
        )
        var formatDescription: CMAudioFormatDescription?
        let formatStatus = CMAudioFormatDescriptionCreate(
            allocator: kCFAllocatorDefault,
            asbd: &asbd,
            layoutSize: 0,
            layout: nil,
            magicCookieSize: 0,
            magicCookie: nil,
            extensions: nil,
            formatDescriptionOut: &formatDescription
        )
        guard formatStatus == noErr, let formatDescription else {
            throw FixtureError.formatDescriptionFailed(formatStatus)
        }

        let totalFrames = max(1, Int(sampleRate * duration))
        let chunkSize = 1024
        var frameOffset = 0

        while frameOffset < totalFrames {
            while !input.isReadyForMoreMediaData {
                try await Task.sleep(for: .milliseconds(5))
            }

            let frames = min(chunkSize, totalFrames - frameOffset)
            var samples = [Int16](repeating: 0, count: frames)
            for frame in 0..<frames {
                samples[frame] = Int16(sin(2 * .pi * 440 * Double(frameOffset + frame) / sampleRate) * 8_000)
            }
            let sampleData = samples.withUnsafeBufferPointer { Data(buffer: $0) }

            var blockBuffer: CMBlockBuffer?
            let blockStatus = CMBlockBufferCreateWithMemoryBlock(
                allocator: kCFAllocatorDefault,
                memoryBlock: nil,
                blockLength: sampleData.count,
                blockAllocator: kCFAllocatorDefault,
                customBlockSource: nil,
                offsetToData: 0,
                dataLength: sampleData.count,
                flags: 0,
                blockBufferOut: &blockBuffer
            )
            guard blockStatus == noErr, let blockBuffer else {
                throw FixtureError.blockBufferFailed(blockStatus)
            }

            let copyStatus = sampleData.withUnsafeBytes { raw -> OSStatus in
                CMBlockBufferReplaceDataBytes(
                    with: raw.baseAddress!,
                    blockBuffer: blockBuffer,
                    offsetIntoDestination: 0,
                    dataLength: sampleData.count
                )
            }
            guard copyStatus == noErr else { throw FixtureError.blockBufferFailed(copyStatus) }

            var timing = CMSampleTimingInfo(
                duration: CMTime(value: 1, timescale: CMTimeScale(sampleRate)),
                presentationTimeStamp: CMTime(value: CMTimeValue(frameOffset), timescale: CMTimeScale(sampleRate)),
                decodeTimeStamp: .invalid
            )
            var sampleBuffer: CMSampleBuffer?
            let sampleStatus = CMSampleBufferCreate(
                allocator: kCFAllocatorDefault,
                dataBuffer: blockBuffer,
                dataReady: true,
                makeDataReadyCallback: nil,
                refcon: nil,
                formatDescription: formatDescription,
                sampleCount: frames,
                sampleTimingEntryCount: 1,
                sampleTimingArray: &timing,
                sampleSizeEntryCount: 0,
                sampleSizeArray: nil,
                sampleBufferOut: &sampleBuffer
            )
            guard sampleStatus == noErr, let sampleBuffer else {
                throw FixtureError.sampleBufferFailed(sampleStatus)
            }

            guard input.append(sampleBuffer) else {
                throw writer.error ?? FixtureError.appendFailed
            }
            frameOffset += frames
        }

        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? FixtureError.finishFailed }
    }
}

private enum FixtureError: Error {
    case writerStartFailed
    case formatDescriptionFailed(OSStatus)
    case blockBufferFailed(OSStatus)
    case sampleBufferFailed(OSStatus)
    case appendFailed
    case finishFailed
}
