import Foundation
import Testing

@testable import ProviderAudioLibrary

/// 容量策略与世代令牌都是数据层的**契约**：闸门、同步兜底与导入流程都靠它们
/// 判断「这一批文件还算不算数」，因此必须钉死它们的语义。
@Suite("容量策略与存储世代")
struct AudioCapacityPolicyTests {
    /// 保留上限：闸门拿到的是一个具体的数字，而不是「0 个」或「不限」。
    @Test
    func enforcedPolicyExposesTheFreeTierLimit() {
        let policy = AudioCapacityPolicy.enforced(limit: 100)

        #expect(policy.fileLimit == 100)
        #expect(policy.isEnforced)
    }

    /// 不限：`fileLimit` 必须是 `nil`——用 `0` 表示不限会让闸门把一切挡住。
    @Test
    func unlimitedPolicyHasNoFileLimit() {
        let policy = AudioCapacityPolicy.unlimited

        #expect(policy.fileLimit == nil)
        #expect(!policy.isEnforced)
    }

    /// 自构建默认解除上限：否则从源码构建的用户会看到「扫描到 100 首就停了」。
    @Test
    func buildDefaultMatchesTheBuildConfiguration() {
        #if DEBUG
            #expect(AudioCapacityPolicy.buildDefault == .unlimited)
        #else
            #expect(AudioCapacityPolicy.buildDefault == .enforced(limit: AudioPluginInfo.maxAudioCount))
        #endif
    }

    /// 世代令牌按值比较：同一次存储根对应同一个令牌，换根之后必须不同。
    @Test
    func storageGenerationComparesByValue() {
        #expect(AudioStorageGeneration(rawValue: 1) == AudioStorageGeneration(rawValue: 1))
        #expect(AudioStorageGeneration(rawValue: 1) != AudioStorageGeneration(rawValue: 2))
    }
}
