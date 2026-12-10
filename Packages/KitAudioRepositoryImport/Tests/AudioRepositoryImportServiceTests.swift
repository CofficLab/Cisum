import Foundation
import Testing
@testable import KitAudioRepositoryImport

/// 仓库导入机械流程的行为约束：
/// - 过滤：只保留受支持、且不重复的文件；
/// - 复制：文件落到仓库目录，重名自动加后缀；
/// - 回滚：库未就绪时复制结果被清理；
/// - 结果：结构化返回，文案由调用方决定。
struct AudioRepositoryImportServiceTests {
    private func makeAudioFile(named name: String, in directory: URL) throws -> URL {
        let url = directory.appendingPathComponent(name)
        try Data("fake-audio".utf8).write(to: url)
        return url
    }

    private func importFiles(
        _ urls: [URL],
        audioDisk: URL?,
        supportedExtensions: [String],
        isLibraryAvailable: @escaping @MainActor () -> Bool = { true },
        sync: @escaping @MainActor ([URL]) async -> Void = { _ in }
    ) async -> AudioRepositoryImportOutcome {
        await AudioRepositoryImportService.importFiles(
            AudioRepositoryImportService.resolveImportSelection(from: urls, supportedExtensions: supportedExtensions),
            audioDisk: audioDisk,
            isLibraryAvailable: isLibraryAvailable,
            sync: sync
        )
    }

    @Test
    func supportedImportURLsFiltersUnsupportedFoldersAndDuplicates() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("cisum-import-filter-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let mp3 = try makeAudioFile(named: "a.mp3", in: root)
        let flac = try makeAudioFile(named: "b.flac", in: root)
        let text = try makeAudioFile(named: "c.txt", in: root)
        let folder = root.appendingPathComponent("folder.mp3")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        let urls = AudioRepositoryImportService.supportedImportURLs(
            from: [mp3, flac, text, folder, mp3],
            supportedExtensions: ["mp3", "flac"]
        )

        #expect(urls.count == 2)
        #expect(AudioRepositoryFileIdentity.representsSameFile(urls[0], mp3))
        #expect(AudioRepositoryFileIdentity.representsSameFile(urls[1], flac))
    }

    @Test
    func importFilesReportsNoImportableFilesWhenNothingSupported() async {
        let outcome = await importFiles(
            [URL(fileURLWithPath: "/tmp/does-not-matter.txt")],
            audioDisk: URL(fileURLWithPath: "/tmp"),
            supportedExtensions: ["mp3"]
        )

        #expect(outcome == .noImportableFiles)
    }

    @Test
    func importFilesReportsStorageUnavailableWhenDiskMissing() async {
        let outcome = await importFiles(
            [URL(fileURLWithPath: "/tmp/a.mp3")],
            audioDisk: nil,
            supportedExtensions: ["mp3"]
        )

        #expect(outcome == .storageUnavailable)
    }

    @Test
    func importFilesCopiesIntoRepositoryAndSyncs() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("cisum-import-ok-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let source = try makeAudioFile(named: "song.mp3", in: root)
        let repository = root.appendingPathComponent("repo", isDirectory: true)

        var synced: [URL] = []
        let outcome = await importFiles(
            [source],
            audioDisk: repository,
            supportedExtensions: ["mp3"],
            sync: { urls in synced = urls }
        )

        #expect(outcome == .imported(skippedUnsupported: 0))
        #expect(synced.count == 1)
        #expect(synced[0].lastPathComponent == "song.mp3")
        #expect(FileManager.default.fileExists(atPath: synced[0].path))
    }

    @Test
    func importFilesRollsBackCopiesWhenLibraryUnavailable() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("cisum-import-rollback-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let source = try makeAudioFile(named: "song.mp3", in: root)
        let repository = root.appendingPathComponent("repo", isDirectory: true)

        var syncCalled = false
        let outcome = await importFiles(
            [source],
            audioDisk: repository,
            supportedExtensions: ["mp3"],
            isLibraryAvailable: { false },
            sync: { _ in syncCalled = true }
        )

        #expect(outcome == .libraryUnavailable)
        #expect(!syncCalled)

        let remaining = (try? FileManager.default.contentsOfDirectory(atPath: repository.path)) ?? []
        #expect(remaining.isEmpty)
    }

    @Test
    func importFilesCountsSkippedUnsupportedFiles() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("cisum-import-skip-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let mp3 = try makeAudioFile(named: "a.mp3", in: root)
        let txt = try makeAudioFile(named: "b.txt", in: root)
        let repository = root.appendingPathComponent("repo", isDirectory: true)

        let outcome = await importFiles(
            [mp3, txt],
            audioDisk: repository,
            supportedExtensions: ["mp3"]
        )

        #expect(outcome == .imported(skippedUnsupported: 1))
    }

    /// 回归：受支持的重复别名不算「不受支持」。
    ///
    /// 旧实现用「输入数 − 导入数」倒推不受支持数，同一份文件的别名被去重后
    /// 也被计入，用户因此看到「有文件因格式不受支持被跳过」的假警告。
    @Test
    func importFilesDoesNotCountSupportedDuplicatesAsUnsupported() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("cisum-import-alias-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let song = try makeAudioFile(named: "song.mp3", in: root)
        let alias = root.appendingPathComponent("alias.mp3")
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: song)
        let repository = root.appendingPathComponent("repo", isDirectory: true)

        var synced: [URL] = []
        let outcome = await importFiles(
            [song, alias],
            audioDisk: repository,
            supportedExtensions: ["mp3"],
            sync: { urls in synced = urls }
        )

        #expect(outcome == .imported(skippedUnsupported: 0))
        #expect(synced.count == 1)
    }

    /// #127：文件夹按「其中的音频文件」导入。
    ///
    /// 音乐库是扁平列表，索引层不展开子目录：把文件夹原样复制进去等于
    /// 什么也看不到。因此选择/拖入文件夹时必须递归收集其中的音频文件。
    @Test
    func foldersAreExpandedIntoContainedSupportedAudioFiles() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("cisum-import-folder-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let album = root.appendingPathComponent("Album", isDirectory: true)
        let disc = album.appendingPathComponent("Disc 2", isDirectory: true)
        try FileManager.default.createDirectory(at: disc, withIntermediateDirectories: true)
        let first = try makeAudioFile(named: "01.mp3", in: album)
        let second = try makeAudioFile(named: "02.flac", in: album)
        let third = try makeAudioFile(named: "01.mp3", in: disc)
        _ = try makeAudioFile(named: "notes.txt", in: album)
        _ = try makeAudioFile(named: ".hidden.mp3", in: album)

        let selection = AudioRepositoryImportService.resolveImportSelection(
            from: [album],
            supportedExtensions: ["mp3", "flac"]
        )

        let expected = [first, second, third]
        #expect(selection.importableURLs.count == expected.count)
        for url in expected {
            #expect(
                selection.importableURLs.contains { AudioRepositoryFileIdentity.representsSameFile($0, url) },
                "文件夹里的音频应被收集：\(url.lastPathComponent)"
            )
        }
        #expect(selection.skippedUnsupported == 0)
    }

    /// #127：无可用音频的文件夹只算一次「不受支持」，不能静默吞掉。
    @Test
    func folderWithoutSupportedAudioCountsAsOneSkippedInput() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("cisum-import-empty-folder-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let folder = root.appendingPathComponent("Photos", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        _ = try makeAudioFile(named: "cover.jpg", in: folder)

        let selection = AudioRepositoryImportService.resolveImportSelection(
            from: [folder],
            supportedExtensions: ["mp3"]
        )

        #expect(selection.importableURLs.isEmpty)
        #expect(selection.skippedUnsupported == 1)
    }

    /// 判定结果把「重复」与「不受支持」分开统计：只有后者进 `skippedUnsupported`。
    @Test
    func resolveImportSelectionSeparatesDuplicatesFromUnsupportedInputs() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("cisum-import-selection-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let song = try makeAudioFile(named: "song.mp3", in: root)
        let alias = root.appendingPathComponent("alias.mp3")
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: song)
        let notes = try makeAudioFile(named: "notes.txt", in: root)
        let folder = root.appendingPathComponent("album.mp3", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        let selection = AudioRepositoryImportService.resolveImportSelection(
            from: [song, alias, notes, folder],
            supportedExtensions: ["mp3"]
        )

        #expect(selection.importableURLs == [song])
        #expect(selection.skippedUnsupported == 2)
    }
}
