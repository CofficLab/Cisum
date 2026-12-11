import Foundation
import Testing
@testable import PluginAudioDBView

/// 标题哈希色相：生成式歌曲封面所依赖的确定性散列。
///
/// 同一标题必须永远得到同一色相（跨启动的封面稳定性），
/// 值域必须落在 0–1，不同标题的色相分布要拉开。
struct AudioTileColorPolicyTests {
    @Test func hueIsDeterministic() {
        for title in ["Demo", "Track 01", "晴天", "Струны строк", ""] {
            #expect(AudioTileColorPolicy.hue(for: title) == AudioTileColorPolicy.hue(for: title))
        }
    }

    @Test func hueStaysInRange() {
        for title in ["Demo", "Track 01", "晴天", "a", "b", "abc", "好好学习天天向上"] {
            let hue = AudioTileColorPolicy.hue(for: title)
            #expect(hue >= 0)
            #expect(hue < 1)
        }
    }

    @Test func distinctTitlesSpreadAcrossHues() {
        let titles = ["A", "B", "C", "Demo", "Track 01", "晴天", "夜曲"]
        let hues = titles.map(AudioTileColorPolicy.hue(for:))

        for i in titles.indices {
            for j in titles.indices where i < j {
                #expect(hues[i] != hues[j])
            }
        }
    }
}
