import MagicPlayMan
import ProviderPlayback
@testable import PluginPlayBack
import XCTest

/// Provider 把失败态翻译成用户可读文案：封面区的错误条依赖这段文本，
/// 不再有模态弹窗兜底，所以映射不能漏掉任何失败类型。
///
/// 断言与引擎自己的本地化取值比对，而不硬编码某种语言的文本：
/// 测试机与 CI 的系统语言不同时，硬编码会让测试变成环境依赖。
@MainActor
final class PlaybackFailureTextProviderTests: XCTestCase {
    func testEveryFailureMapsToEngineLocalizedText() {
        let playback = MagicPlayMan()
        let provider = PlaybackProvider(playback: playback)
        let localization = playback.localization

        XCTAssertEqual(provider.localizedFailureText(for: .noAsset), localization.noMediaSelected)
        XCTAssertEqual(provider.localizedFailureText(for: .invalidAsset), localization.invalidOrCorrupted)
        XCTAssertEqual(
            provider.localizedFailureText(for: .iCloudDownloadFailed("timed out")),
            localization.iCloudDownloadFailedReason
        )
        XCTAssertEqual(
            provider.localizedFailureText(for: .networkError("offline")),
            "\(localization.networkError): offline"
        )
        XCTAssertEqual(
            provider.localizedFailureText(for: .playbackError("decode failed")),
            "\(localization.playbackError): decode failed"
        )
        XCTAssertEqual(
            provider.localizedFailureText(for: .unsupportedFormat("xyz")),
            "\(localization.unsupportedFormat): xyz"
        )
        XCTAssertEqual(
            provider.localizedFailureText(for: .invalidURL("ftp")),
            "\(localization.invalidURL): ftp"
        )
    }

    /// 映射结果必须是本地化文案，而不是回落成枚举描述。
    func testFailureTextIsHumanReadableNotEnumDescription() {
        let provider = PlaybackProvider(playback: MagicPlayMan())
        let failure = PlaybackFailure.iCloudDownloadFailed("timed out")

        XCTAssertNotEqual(
            provider.localizedFailureText(for: failure),
            String(describing: failure),
            "失败文案不应回落到枚举描述，否则用户会看到 iCloudDownloadFailed(\"timed out\")"
        )
    }
}
