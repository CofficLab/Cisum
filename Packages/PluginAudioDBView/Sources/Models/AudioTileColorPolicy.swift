import Foundation

/// 标题哈希色相：与有声书 `BookTileColorPolicy` 同族的确定性散列。
///
/// 无内嵌封面的音频按文件名取得 0–1 之间稳定的色相，供生成式封面使用：
/// 同一文件每次启动颜色一致，不同文件的色彩分布尽量拉开。
enum AudioTileColorPolicy {
    private static let offsetBasis: UInt64 = 14_695_981_039_346_656_037
    private static let prime: UInt64 = 1_099_511_628_211

    static func hue(for title: String) -> Double {
        let hash = title.unicodeScalars.reduce(offsetBasis) { partialResult, scalar in
            (partialResult ^ UInt64(scalar.value)) &* prime
        }
        return Double(hash % 360) / 360
    }
}
