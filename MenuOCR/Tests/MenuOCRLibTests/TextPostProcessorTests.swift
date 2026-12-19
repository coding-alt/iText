import XCTest
@testable import MenuOCRLib

final class TextPostProcessorTests: XCTestCase {
    func testLayoutSeparatesParagraphsAndOrdersTopToBottom() {
        let lines = [
            OCRLine(text: "自强不息，厚德载物。", x: 0.058, y: 0.167, width: 0.458, height: 0.167),
            OCRLine(text: "Hello World 2026", x: 0.058, y: 0.458, width: 0.337, height: 0.125),
            OCRLine(text: "How is the weather today?", x: 0.058, y: 0.708, width: 0.446, height: 0.115),
        ]
        let text = TextPostProcessor.layout(lines: lines)
        XCTAssertEqual(text, "自强不息，厚德载物。\n\nHello World 2026\n\nHow is the weather today?")
    }

    func testLayoutJoinsWrappedEnglishLines() {
        let lines = [
            OCRLine(text: "The quick brown", x: 0.1, y: 0.100, width: 0.5, height: 0.040),
            OCRLine(text: "fox jumps over the lazy dog.", x: 0.1, y: 0.155, width: 0.7, height: 0.040),
        ]
        let text = TextPostProcessor.layout(lines: lines)
        XCTAssertEqual(text, "The quick brown fox jumps over the lazy dog.")
    }

    func testLayoutJoinsWrappedCJKWithoutSpace() {
        let lines = [
            OCRLine(text: "中文第一行", x: 0.1, y: 0.100, width: 0.4, height: 0.040),
            OCRLine(text: "第二行继续", x: 0.1, y: 0.155, width: 0.4, height: 0.040),
        ]
        let text = TextPostProcessor.layout(lines: lines)
        XCTAssertEqual(text, "中文第一行第二行继续")
    }

    func testLayoutDehyphenatesWrappedEnglishWord() {
        let lines = [
            OCRLine(text: "This is an exam-", x: 0.1, y: 0.10, width: 0.5, height: 0.04),
            OCRLine(text: "ple sentence.", x: 0.1, y: 0.15, width: 0.5, height: 0.04),
        ]
        XCTAssertEqual(TextPostProcessor.layout(lines: lines), "This is an example sentence.")
    }

    func testLayoutMergesSegmentsInSameRow() {
        let lines = [
            OCRLine(text: "Total:", x: 0.1, y: 0.10, width: 0.15, height: 0.04),
            OCRLine(text: "42", x: 0.50, y: 0.10, width: 0.08, height: 0.04),
        ]
        XCTAssertEqual(TextPostProcessor.layout(lines: lines), "Total: 42")
    }

    func testCJKLatinSpacingBothDirections() {
        XCTAssertEqual(TextPostProcessor.normalize("使用Mac电脑和iPhone16"), "使用 Mac 电脑和 iPhone16")
        XCTAssertEqual(TextPostProcessor.normalize("2026年12月"), "2026 年 12 月")
        XCTAssertEqual(TextPostProcessor.normalize("你好world"), "你好 world")
    }

    func testRemovesSpacesBetweenCJKAndAroundPunctuation() {
        XCTAssertEqual(TextPostProcessor.normalize("你 好 ， 世 界 ！"), "你好，世界！")
        XCTAssertEqual(TextPostProcessor.normalize("Hello , world !"), "Hello, world!")
    }

    func testChineseContextUsesFullWidthPunctuation() {
        XCTAssertEqual(TextPostProcessor.normalize("你好,世界! 你好吗?"), "你好，世界！你好吗？")
        XCTAssertEqual(TextPostProcessor.normalize("你好world,2026"), "你好 world，2026")
        XCTAssertEqual(TextPostProcessor.normalize("价格是3.14元。"), "价格是 3.14 元。")
    }

    func testCapitalizesEnglishSentenceStarts() {
        XCTAssertEqual(TextPostProcessor.normalize("hello world. this is fine! what?"), "Hello world. This is fine! What?")
    }

    func testDoesNotCapitalizeURLs() {
        XCTAssertEqual(TextPostProcessor.normalize("visit https://example.com/path"), "Visit https://example.com/path")
    }

    func testCollapsesExcessWhitespaceAndBlankLines() {
        XCTAssertEqual(TextPostProcessor.normalize("  Hello    world  \n\n\n\nNext   line "), "Hello world\n\nNext line")
    }

    func testOptimizeDisabledOnlyTrims() {
        let input = "你 好 , world!   "
        XCTAssertEqual(TextPostProcessor.normalize(input, optimize: false), "你 好 , world!")
    }

    func testJoinCJKSegmentsInRow() {
        let lines = [
            OCRLine(text: "你", x: 0.1, y: 0.1, width: 0.05, height: 0.04),
            OCRLine(text: "好", x: 0.17, y: 0.1, width: 0.05, height: 0.04),
        ]
        XCTAssertEqual(TextPostProcessor.layout(lines: lines), "你好")
    }
}
