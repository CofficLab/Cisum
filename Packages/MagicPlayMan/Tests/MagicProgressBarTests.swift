import CoreGraphics
import SwiftUI
import XCTest
@testable import MagicPlayMan

final class MagicProgressBarTests: XCTestCase {
    func testProgressPolicyNormalizesInvalidAndOutOfRangeValues() {
        XCTAssertEqual(MagicProgressBarPolicy.normalizedDuration(-1), 0)
        XCTAssertEqual(MagicProgressBarPolicy.normalizedDuration(.infinity), 0)
        XCTAssertEqual(MagicProgressBarPolicy.normalizedTime(.nan, duration: 10), 0)
        XCTAssertEqual(MagicProgressBarPolicy.normalizedTime(-5, duration: 10), 0)
        XCTAssertEqual(MagicProgressBarPolicy.normalizedTime(15, duration: 10), 10)
        XCTAssertEqual(MagicProgressBarPolicy.normalizedTime(5, duration: 0), 0)
        XCTAssertEqual(MagicProgressBarPolicy.normalizedProgress(currentTime: 2, duration: 8), 0.25)
        XCTAssertEqual(MagicProgressBarPolicy.normalizedProgress(currentTime: 2, duration: 0), 0)
    }

    func testSeekPolicyClampsCoordinatesAndRejectsInvalidGeometry() {
        XCTAssertEqual(MagicProgressBarPolicy.seekTime(locationX: 25, trackWidth: 100, duration: 80), 20)
        XCTAssertEqual(MagicProgressBarPolicy.seekTime(locationX: -1, trackWidth: 100, duration: 80), 0)
        XCTAssertEqual(MagicProgressBarPolicy.seekTime(locationX: 101, trackWidth: 100, duration: 80), 80)
        XCTAssertEqual(MagicProgressBarPolicy.seekTime(locationX: 50, trackWidth: 0, duration: 80), 0)
        XCTAssertEqual(MagicProgressBarPolicy.seekTime(locationX: .infinity, trackWidth: 100, duration: 80), 0)
        XCTAssertEqual(MagicProgressBarPolicy.seekTime(locationX: 50, trackWidth: 100, duration: 0), 0)
        XCTAssertEqual(MagicProgressBarPolicy.sliderUpperBound(forDuration: 0), 1)
        XCTAssertEqual(MagicProgressBarPolicy.sliderUpperBound(forDuration: 90), 90)
    }

    func testFormattedTimeIsNonnegativeAndUsesMinuteSecondFormat() {
        XCTAssertEqual(MagicProgressBarPolicy.formattedTime(0), "0:00")
        XCTAssertEqual(MagicProgressBarPolicy.formattedTime(65.9), "1:05")
        XCTAssertEqual(MagicProgressBarPolicy.formattedTime(-1), "0:00")
        XCTAssertEqual(MagicProgressBarPolicy.formattedTime(.nan), "0:00")
    }

    func testFormattedTimeUsesHourMinuteSecondFormatBeyondOneHour() {
        XCTAssertEqual(MagicProgressBarPolicy.formattedTime(3600), "1:00:00")
        XCTAssertEqual(MagicProgressBarPolicy.formattedTime(3661), "1:01:01")
        XCTAssertEqual(MagicProgressBarPolicy.formattedTime(7325), "2:02:05")
    }

    @MainActor
    func testProgressBarBuildsWithoutTouchingItsBinding() {
        var currentTime: TimeInterval = 150
        let source = Binding(get: { currentTime }, set: { currentTime = $0 })
        _ = MagicProgressBar(currentTime: source, duration: 100, onSeek: { _ in }).body
        XCTAssertEqual(currentTime, 150, "构建视图不得改动绑定值")
    }

    /// #94 回归：拖动期间引擎的周期时间观察者不得把滑块拉回实时播放位置。
    func testScrubbingIgnoresEngineTimeUntilRelease() {
        var scrubbing = MagicProgressBarScrubbing()

        scrubbing.begin(at: 20, duration: 100)
        scrubbing.drag(to: 70, duration: 100)
        XCTAssertEqual(scrubbing.displayedTime(engineTime: 21, duration: 100), 70)
        XCTAssertEqual(scrubbing.displayedTime(engineTime: 22, duration: 100), 70)

        XCTAssertEqual(scrubbing.end(), 70, "松手定位必须落在用户拖到的位置")
        XCTAssertEqual(scrubbing.displayedTime(engineTime: 23, duration: 100), 23)
    }

    func testScrubbingClampsDraggedValueToDuration() {
        var scrubbing = MagicProgressBarScrubbing()

        scrubbing.begin(at: -5, duration: 100)
        XCTAssertEqual(scrubbing.scrubbedTime, 0)
        scrubbing.drag(to: 400, duration: 100)
        XCTAssertEqual(scrubbing.end(), 100)
    }

    func testIdleProgressBarDisplaysNormalizedEngineTime() {
        let scrubbing = MagicProgressBarScrubbing()
        XCTAssertEqual(scrubbing.displayedTime(engineTime: 150, duration: 100), 100)
        XCTAssertEqual(scrubbing.displayedTime(engineTime: .nan, duration: 100), 0)
    }
}
