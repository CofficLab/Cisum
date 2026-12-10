import Foundation
import Testing
@testable import PluginAudioDBView

/// 搜索框显示策略：数据量达到阈值才显示，搜索进行中始终显示。
struct AudioListSearchPolicyTests {
    @Test func hidesSearchFieldBelowThreshold() {
        #expect(!AudioListSearchPolicy.shouldShowSearchField(totalCount: 0, displayedCount: 0, isSearching: false))
        #expect(!AudioListSearchPolicy.shouldShowSearchField(totalCount: 2, displayedCount: 2, isSearching: false))
        #expect(!AudioListSearchPolicy.shouldShowSearchField(totalCount: AudioListSearchPolicy.minimumCountForSearch - 1, displayedCount: 5, isSearching: false))
    }

    @Test func showsSearchFieldAtOrAboveThreshold() {
        let threshold = AudioListSearchPolicy.minimumCountForSearch
        #expect(AudioListSearchPolicy.shouldShowSearchField(totalCount: threshold, displayedCount: 0, isSearching: false))
        // 分页只加载了第一页时，按整库总数判断。
        #expect(AudioListSearchPolicy.shouldShowSearchField(totalCount: 200, displayedCount: 50, isSearching: false))
        // 整库总数未上报时按已加载数兜底。
        #expect(AudioListSearchPolicy.shouldShowSearchField(totalCount: 0, displayedCount: threshold, isSearching: false))
    }

    @Test func activeSearchAlwaysKeepsFieldVisible() {
        #expect(AudioListSearchPolicy.shouldShowSearchField(totalCount: 0, displayedCount: 0, isSearching: true))
        #expect(AudioListSearchPolicy.shouldShowSearchField(totalCount: 1, displayedCount: 1, isSearching: true))
    }
}
