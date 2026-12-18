import Foundation

/// 继续收听卡的章节扫描缓存。
///
/// 按书 URL 缓存可播放子文件列表，避免每次播放事件都重新遍历目录；
/// 书库变更时整体失效。代际号防止失效前发起的扫描把已删除章节写回缓存。
@MainActor
enum BookContinueChildrenLoader {
    private static var cache: [String: [URL]] = [:]
    private static var generation = 0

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

    static func invalidateCache() {
        generation += 1
        cache.removeAll()
    }

    private static func cacheKey(for url: URL) -> String {
        url.resolvingSymlinksInPath().standardizedFileURL.path
    }
}
