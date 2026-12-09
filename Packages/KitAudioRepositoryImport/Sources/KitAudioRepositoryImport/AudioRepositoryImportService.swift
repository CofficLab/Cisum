import Foundation
import MagicKit
import OSLog

/// 仓库导入的机械流程：过滤 → 复制 → 同步。
///
/// 仓库视图（拖放 / 文件选择器）与空仓库引导共用这一份实现，避免两条路径
/// 行为分叉：过滤规则、复制策略、回滚时机完全一致。
///
/// 本 Kit 不产出面向用户的文案：结果以 `AudioRepositoryImportOutcome` 返回，
/// 由调用方按自己的语言环境映射成提示。
public enum AudioRepositoryImportService {
    private static let logger = Logger(subsystem: "com.coffic.cisum", category: "audio-repository-import")

    /// 导入一批已判定的文件：复制进仓库目录 → 同步索引。
    ///
    /// 「哪些能导入」由 `resolveImportSelection(from:supportedExtensions:)` 判定，
    /// 调用方必须先解析再导入：容量准入也要用同一份结果，否则不受支持的输入
    /// 会挤掉本可放行的受支持文件。
    ///
    /// - Parameters:
    ///   - selection: 已判定的导入选择。
    ///   - audioDisk: 仓库目录；`nil` 表示存储位置尚未就绪。
    ///   - isLibraryAvailable: 音频库是否已就绪（复制后、入索引前复核）。
    ///   - sync: 把复制后的文件并入索引。
    /// - Returns: 导入结果。
    @MainActor
    public static func importFiles(
        _ selection: AudioRepositoryImportSelection,
        audioDisk: URL?,
        isLibraryAvailable: @escaping @MainActor () -> Bool,
        sync: @escaping @MainActor ([URL]) async -> Void
    ) async -> AudioRepositoryImportOutcome {
        guard !selection.importableURLs.isEmpty else { return .noImportableFiles }

        guard let storageRoot = audioDisk else { return .storageUnavailable }

        let copiedURLs: [URL]
        do {
            copiedURLs = try await copyFiles(selection.importableURLs, to: storageRoot)
        } catch AudioRepositoryImportError.permissionDenied {
            return .permissionDenied
        } catch {
            logger.error("复制文件失败：\(error.localizedDescription, privacy: .public)")
            return .failed(reason: error.localizedDescription)
        }

        guard isLibraryAvailable() else {
            // 库没就绪：复制出来的文件不进索引，直接回滚，避免仓库里留下
            // 「看得见文件、列表里没有」的死文件。
            cleanUpCopiedFiles(copiedURLs)
            return .libraryUnavailable
        }

        await sync(copiedURLs)
        return .imported(skippedUnsupported: selection.skippedUnsupported)
    }

    /// 判定一批输入里哪些可导入，并单独统计因不受支持被跳过的数量。
    ///
    /// 文件夹按「其中的音频文件」导入：音乐库是扁平列表（索引层不展开
    /// 子目录），把文件夹原样复制进仓库等于什么也看不到。因此这里递归
    /// 展开文件夹，收集受支持的音频文件；一个不含受支持音频的文件夹
    /// 计为一次「不受支持」，以免用户拖了文件夹却得不到任何解释。
    ///
    /// 去重（同一份文件的别名）与不受支持（非音频扩展名 / 空文件夹）分开计数：
    /// 前者静默去重，后者才是要提示用户的格式问题。
    public nonisolated static func resolveImportSelection(
        from urls: [URL],
        supportedExtensions: [String]
    ) -> AudioRepositoryImportSelection {
        let supportedExtensions = Set(supportedExtensions.map { $0.lowercased() })
        var seenIdentities = Set<String>()
        var importableURLs: [URL] = []
        importableURLs.reserveCapacity(urls.count)
        var skippedUnsupported = 0

        for url in urls {
            if url.isFolder {
                let contained = audioFiles(in: url, supportedExtensions: supportedExtensions)
                var appended = 0
                for file in contained {
                    let identity = AudioRepositoryFileIdentity.canonicalIdentity(for: file)
                    guard seenIdentities.insert(identity).inserted else { continue }
                    importableURLs.append(file)
                    appended += 1
                }
                if appended == 0 {
                    skippedUnsupported += 1
                }
                continue
            }

            guard supportedExtensions.contains(url.pathExtension.lowercased()) else {
                skippedUnsupported += 1
                continue
            }

            let identity = AudioRepositoryFileIdentity.canonicalIdentity(for: url)
            guard seenIdentities.insert(identity).inserted else {
                continue
            }

            importableURLs.append(url)
        }

        return AudioRepositoryImportSelection(
            importableURLs: importableURLs,
            skippedUnsupported: skippedUnsupported
        )
    }

    /// 递归收集文件夹内受支持的音频文件（按名称排序，输出稳定）。
    ///
    /// 文件夹来自文件选择器 / 拖放，受安全作用域保护：枚举前先申请访问，
    /// 否则在沙盒里读不到目录内容。
    private nonisolated static func audioFiles(
        in folder: URL,
        supportedExtensions: Set<String>
    ) -> [URL] {
        let hasAccess = folder.startAccessingSecurityScopedResource()
        defer {
            if hasAccess {
                folder.stopAccessingSecurityScopedResource()
            }
        }

        var visited = Set<String>()
        return audioFiles(in: folder, supportedExtensions: supportedExtensions, visited: &visited)
    }

    private nonisolated static func audioFiles(
        in folder: URL,
        supportedExtensions: Set<String>,
        visited: inout Set<String>
    ) -> [URL] {
        let canonicalFolder = folder.resolvingSymlinksInPath().standardizedFileURL.path
        guard visited.insert(canonicalFolder).inserted else { return [] }
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        var files: [URL] = []
        for entry in entries.sorted(by: { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }) {
            let isDirectory = (try? entry.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            if isDirectory {
                files.append(contentsOf: audioFiles(in: entry, supportedExtensions: supportedExtensions, visited: &visited))
            } else if supportedExtensions.contains(entry.pathExtension.lowercased()) {
                files.append(entry)
            }
        }
        return files
    }

    /// 过滤出可导入的文件：排除文件夹、不受支持的扩展名与重复项。
    public nonisolated static func supportedImportURLs(
        from urls: [URL],
        supportedExtensions: [String]
    ) -> [URL] {
        resolveImportSelection(from: urls, supportedExtensions: supportedExtensions).importableURLs
    }

    /// 把文件复制进仓库目录（后台执行，避免阻塞主线程）。
    public nonisolated static func copyFiles(_ urls: [URL], to storageRoot: URL) async throws -> [URL] {
        try await Task.detached(priority: .userInitiated) {
            try await copyFilesInBackground(urls, to: storageRoot)
        }.value
    }

    /// 逐个复制文件；中途失败时回滚已复制的文件。
    public nonisolated static func copyFilesInBackground(_ urls: [URL], to storageRoot: URL) async throws -> [URL] {
        try FileManager.default.createDirectory(at: storageRoot, withIntermediateDirectories: true)

        var copiedURLs: [URL] = []

        do {
            for url in urls {
                let destination = uniqueDestination(for: url, in: storageRoot)
                try await copySecurityScopedFile(url, to: destination)
                copiedURLs.append(destination)
            }
        } catch {
            cleanUpCopiedFiles(copiedURLs)
            throw error
        }

        return copiedURLs
    }

    /// 删除已复制的文件（回滚用）。
    public nonisolated static func cleanUpCopiedFiles(_ urls: [URL]) {
        for url in urls {
            try? FileManager.default.removeItem(at: url)
        }
    }

    /// 源文件是否可读（沙盒授权或本身可读）。
    public nonisolated static func hasImportSourceAccess(_ source: URL, securityScopeGranted: Bool) -> Bool {
        securityScopeGranted || FileManager.default.isReadableFile(atPath: source.path)
    }

    // MARK: - 内部

    private nonisolated static func uniqueDestination(for source: URL, in directory: URL) -> URL {
        let baseName = source.deletingPathExtension().lastPathComponent
        let fileExtension = source.pathExtension
        let normalizedBaseName = baseName.isEmpty ? "Imported Audio" : baseName

        var candidate = destination(
            named: normalizedBaseName,
            pathExtension: fileExtension,
            in: directory
        )
        var suffix = 2

        while pathExistsIncludingSymlink(candidate) {
            candidate = destination(
                named: "\(normalizedBaseName) \(suffix)",
                pathExtension: fileExtension,
                in: directory
            )
            suffix += 1
        }

        return candidate
    }

    private nonisolated static func destination(named name: String, pathExtension: String, in directory: URL) -> URL {
        let destination = directory.appendingPathComponent(name)
        guard !pathExtension.isEmpty else {
            return destination
        }

        return destination.appendingPathExtension(pathExtension)
    }

    private nonisolated static func pathExistsIncludingSymlink(_ url: URL) -> Bool {
        if FileManager.default.fileExists(atPath: url.path) {
            return true
        }

        return (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true
    }

    private nonisolated static func copySecurityScopedFile(_ source: URL, to destination: URL) async throws {
        let hasAccess = source.startAccessingSecurityScopedResource()
        guard hasImportSourceAccess(source, securityScopeGranted: hasAccess) else {
            throw AudioRepositoryImportError.permissionDenied
        }

        defer {
            if hasAccess {
                source.stopAccessingSecurityScopedResource()
            }
        }

        let sourceToCopy = copySourceURL(for: source)
        try await sourceToCopy.ensureLocalAvailability()

        try FileManager.default.copyItem(at: sourceToCopy, to: destination)
    }

    private nonisolated static func copySourceURL(for source: URL) -> URL {
        let resolvedSource = source.resolvingSymlinksInPath().standardizedFileURL
        guard FileManager.default.fileExists(atPath: resolvedSource.path) else {
            return source
        }

        return resolvedSource
    }
}
