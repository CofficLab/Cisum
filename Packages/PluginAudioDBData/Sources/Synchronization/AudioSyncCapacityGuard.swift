import Foundation

/// 数据层同步的容量兜底策略。
///
/// ## 为什么需要兜底
///
/// 容量闸门（`AudioCapacityProviding`）拦的是**应用内的写入入口**：
/// 拖放、文件选择器。但仓库目录同时是用户可见的文件夹——应用本身就提供
/// 「打开仓库文件夹」入口，用户可以直接把文件拷进去。目录监控随后会把
/// 这些文件同步进索引。
///
/// 如果不兜底，用户就能通过「手动放文件」绕过上限，限制形同虚设。
///
/// ## 兜底原则：只挡新增，不动存量
///
/// 兜底**只阻止超出上限的新文件进入索引**，绝不删除或隐藏已有记录。理由：
///
/// - 存量文件是用户已经拥有的内容。删掉它们是数据损失，且不是「限额」的
///   语义——限额管的是「还能再加多少」，不是「你现在拥有多少」。
/// - 用户付费后应当立刻能听到全部已有文件。若兜底把超限文件从索引移除，
///   付费后还得等一次同步才回得来，体验上是「付了钱文件却不见了」。
///
/// 这条原则在全量同步里尤其要小心：全量同步会删除「不在本次快照里」的每一行。
/// 一旦把快照截断成前 N 个，存量记录就会被当成「不在快照里」而整批删掉——
/// 它们的排序与喜欢状态一起丢失，文件却还在磁盘上。因此**已经在索引里的
/// 文件永远放行**，额度只从新增文件里扣。
///
/// ## 稳定顺序
///
/// 保留哪几个新增文件必须**确定**：每次同步都保留同样的一批，否则文件会在
/// 索引里忽进忽出。这里按路径排序后取前 N 个，与 `AudioDB` 已有的稳定
/// 插入顺序（`sortedForStableInsertion`）一致。
enum AudioSyncCapacityGuard {
    /// 筛选出可以进入索引的文件。
    ///
    /// - Parameters:
    ///   - urls: 待同步的候选文件（已去重、已过滤不支持的格式）。
    ///   - indexedIdentities: 已经在索引里的文件身份；这些文件**永远放行**，
    ///     否则全量同步会把它们当成「超限新增」而整批删除。
    ///   - existingCount: 索引里当前的记录数（占用额度）。
    ///   - fileLimit: 生效的文件上限；`nil` 表示不限。
    ///   - identity: 文件身份函数；默认用 `AudioDB.canonicalAudioIdentity`。
    /// - Returns: 允许进入索引的文件（保持 `urls` 的输入顺序）。
    static func admittedURLs(
        urls: [URL],
        indexedIdentities: Set<String> = [],
        existingCount: Int,
        fileLimit: Int?,
        identity: (URL) -> String = AudioDB.canonicalAudioIdentity
    ) -> [URL] {
        // 不限容量：全部放行。
        guard let fileLimit else { return urls }

        // 每个 URL 的身份只算一次：筛选、排序、回填都复用这里的结果。
        let candidates = urls.map { (url: $0, identity: identity($0)) }
        return admittedURLs(
            candidates: candidates,
            indexedIdentities: indexedIdentities,
            existingCount: existingCount,
            fileLimit: fileLimit
        )
    }

    /// 使用已算好的文件身份筛选，避免重复读取文件系统。
    ///
    /// - Parameters:
    ///   - candidates: 待同步的候选文件及其身份（已去重、已过滤不支持的格式）。
    ///   - indexedIdentities: 已经在索引里的文件身份。
    ///   - existingCount: 索引里当前的记录数。
    ///   - fileLimit: 生效的文件上限；`nil` 表示不限。
    /// - Returns: 允许进入索引的文件（保持 `candidates` 的输入顺序）。
    static func admittedURLs(
        candidates: [(url: URL, identity: String)],
        indexedIdentities: Set<String>,
        existingCount: Int,
        fileLimit: Int?
    ) -> [URL] {
        guard let fileLimit else { return candidates.map { $0.url } }

        // 已有文件已用掉的额度。
        let remaining = max(0, fileLimit - max(0, existingCount))

        let newcomers = candidates.filter { !indexedIdentities.contains($0.identity) }
        guard newcomers.count > remaining else { return candidates.map { $0.url } }

        let admittedNewcomers = Set(
            newcomers
                .sorted { AudioDB.stableInsertionPrecedes($0.url, $1.url) }
                .prefix(remaining)
                .map { $0.identity }
        )

        // 超出的新增文件不进索引（文件仍留在磁盘上，额度放宽后自然回来）；
        // 存量文件无条件保留。
        return candidates
            .filter { indexedIdentities.contains($0.identity) || admittedNewcomers.contains($0.identity) }
            .map { $0.url }
    }
}
