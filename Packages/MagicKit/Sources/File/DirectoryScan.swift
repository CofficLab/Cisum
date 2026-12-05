import Foundation

/// 目录快照扫描：递归枚举 + 「空快照」校验。
///
/// ## 为什么递归
///
/// 仓库 UI 把每个子目录里的文件展平成一张列表（`Artist/Album/song.mp3` 与
/// 顶层文件同级）。只枚举顶层会让按文件夹整理的仓库在应用里看起来是空的，
/// 子目录里的变化也永远看不见。
///
/// ## 为什么校验空快照
///
/// `FileManager.enumerator` 在 File Provider 权限失败时会**静默提前结束**，
/// 不抛错也不返回任何条目。调用方却会把空结果当成「仓库空了」去做破坏性的
/// 全量同步（删掉索引里所有记录）。这里把「枚举为空但目录明明有可见条目」
/// 判成错误，让调用方走失败分支而不是清空库。
enum DirectoryScan {
    enum ScanError: Error {
        case incompleteSnapshot
    }

    /// 递归枚举目录下的全部条目（含子目录本身），不读取文件内容，
    /// 因此对 iCloud 占位文件同样可用。
    static func contents(at directoryURL: URL) throws -> [URL] {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(
            atPath: directoryURL.path,
            isDirectory: &isDirectory
        ), isDirectory.boolValue else {
            throw CocoaError(.fileNoSuchFile)
        }

        var enumerationError: Error?
        guard let enumerator = FileManager.default.enumerator(
            at: directoryURL,
            includingPropertiesForKeys: [.isDirectoryKey, .isRegularFileKey],
            options: [.skipsHiddenFiles],
            errorHandler: { _, error in
                enumerationError = error
                return false
            }
        ) else {
            throw URLError(.cannotOpenFile)
        }

        let urls = enumerator.compactMap { $0 as? URL }
        if let enumerationError {
            throw enumerationError
        }

        return try validate(urls, at: directoryURL)
    }

    /// 空快照只有在目录确实没有任何可见条目时才算合法。
    static func validate(_ urls: [URL], at directoryURL: URL) throws -> [URL] {
        guard urls.isEmpty else { return urls }

        let visibleEntries = try FileManager.default.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: [.isDirectoryKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        )
        guard visibleEntries.isEmpty else {
            throw ScanError.incompleteSnapshot
        }

        return urls
    }
}
