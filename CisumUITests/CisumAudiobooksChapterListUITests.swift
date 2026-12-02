import XCTest

/// 有声书章节列表的 UI 测试（含多章节种子书籍）。
///
/// 验证章节按钮能弹出当前书籍的完整章节列表，且点选某一章后弹层关闭、
/// 播放器切换到所选章节。
///
/// 不依赖「点击书卡后自动进入播放态」：部分平台点击书卡只载入不自动播放，
/// 章节跳转只要求已有当前章节，用播放器的章节标签断言切换结果更稳。
final class CisumAudiobooksChapterListUITests: CisumUITestBase {

    override var additionalLaunchArguments: [String] {
        appendingLaunchArguments([
            // iOS 上无法通过 UI 切换场景，直接以有声书场景启动。
            "--cisum-ui-testing-scene=audiobooks",
            "--cisum-ui-testing-seed-book", "ChapterBook/Chapter 01.wav,Chapter 02.wav,Chapter 03.wav",
        ])
    }

    /// 没有当前章节时，章节按钮仍打开列表并展示空提示，而不是弹出错误提示。
    func testChapterListWithoutCurrentChapterShowsEmptyHint() throws {
        #if os(visionOS)
        try skipOnVisionOS("弹出层列表行未以 button 进入可访问性树，无法定位章节")
        #endif

        try ensureAudiobooksScene()
        XCTAssertTrue(
            element(identifier: "cisum.scene.audiobooks").waitForExistence(timeout: 10),
            "有声书场景未出现"
        )
        waitForLibraryLoaded()

        let chaptersButton = element(identifier: "cisum.book.chapters.button")
        XCTAssertTrue(chaptersButton.waitForExistence(timeout: 10), "章节按钮未出现")
        chaptersButton.cisumActivate()

        let chapterList = element(identifier: "cisum.book.chapters.list")
        XCTAssertTrue(chapterList.waitForExistence(timeout: 10), "无当前章节时章节列表应展示空态")

        let emptyHint = element(containingAny: ["No chapters found", "没有找到章节"])
        XCTAssertTrue(emptyHint.waitForExistence(timeout: 5), "章节列表空态没有展示空提示")

        let errorToast = element(anyLabelOf: ["Audiobook controls unavailable", "有声书控制不可用"])
        XCTAssertFalse(errorToast.exists, "无当前章节时不应弹出错误提示")
    }

    func testChapterListShowsAllChaptersAndPlaysSelection() throws {
        #if os(visionOS)
        try skipOnVisionOS("弹出层列表行未以 button 进入可访问性树，无法定位章节")
        #endif

        try ensureAudiobooksScene()

        let audiobooksScene = element(identifier: "cisum.scene.audiobooks")
        XCTAssertTrue(audiobooksScene.waitForExistence(timeout: 10), "有声书场景未出现")
        waitForLibraryLoaded()

        let bookTile = element(containing: "ChapterBook")
        XCTAssertTrue(bookTile.waitForExistence(timeout: 10), "种子书 'ChapterBook' 未出现")
        bookTile.cisumActivate()

        // 章节列表依赖「当前播放文件」，先等播放器载入第一章
        let chapterLabel = element(identifier: "cisum.player.book.chapter")
        XCTAssertTrue(chapterLabel.waitForExistence(timeout: 15), "点击书卡后播放器没有载入章节")

        let chaptersButton = element(identifier: "cisum.book.chapters.button")
        XCTAssertTrue(chaptersButton.waitForExistence(timeout: 10), "章节按钮未出现")
        chaptersButton.cisumActivate()

        let chapterList = element(identifier: "cisum.book.chapters.list")
        XCTAssertTrue(chapterList.waitForExistence(timeout: 10), "章节列表弹层未出现")

        let firstRow = element(identifier: "cisum.book.chapters.row.0")
        let thirdRow = element(identifier: "cisum.book.chapters.row.2")
        XCTAssertTrue(thirdRow.waitForExistence(timeout: 10), "第 3 章未出现在章节列表中")
        XCTAssertTrue(firstRow.exists, "第 1 章未出现在章节列表中")

        // 点选第 3 章：弹层关闭，播放器切换到所选章节
        thirdRow.cisumActivate()
        XCTAssertTrue(waitForDisappearance(chapterList, timeout: 10), "点选章节后章节列表没有关闭")

        let deadline = Date().addingTimeInterval(10)
        while Date() < deadline && !chapterLabel.label.contains("Chapter 03") {
            Thread.sleep(forTimeInterval: 0.25)
        }
        XCTAssertTrue(
            chapterLabel.label.contains("Chapter 03"),
            "点选章节后播放器没有切换到 'Chapter 03'（当前：\(chapterLabel.label)）"
        )
    }
}
