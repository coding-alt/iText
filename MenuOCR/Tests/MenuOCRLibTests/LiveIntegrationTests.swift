import XCTest
import AppKit
import CoreGraphics
@testable import MenuOCRLib

/// Exercises the real OCR and translation backends. Screen capture is checked only when
/// the test runner has been granted Screen Recording permission.
final class LiveIntegrationTests: XCTestCase {
    func testLiveVisionOCRRecognizesChineseAndEnglish() async throws {
        let image = try XCTUnwrap(ImageLoader.makeTextImage(
            lines: [
                ("自强不息，厚德载物。", 64),
                ("Hello World 2026", 52),
                ("How is the weather today?", 46),
            ],
            width: 1200,
            height: 520
        ))
        let provider = VisionOCRProvider(optimize: true)
        let result = try await provider.recognize(image: image, language: .auto)
        print("LIVE_VISION_TEXT:\n\(result.text)")
        XCTAssertTrue(result.text.contains("自强不息"))
        XCTAssertTrue(result.text.contains("厚德载物"))
        XCTAssertTrue(result.text.contains("Hello World 2026"))
        XCTAssertTrue(result.text.contains("How is the weather today?"))
        XCTAssertTrue(result.text.contains("\n\n"))
    }

    func testLiveVisionOCRRecognizesEnglishOnly() async throws {
        let image = try XCTUnwrap(ImageLoader.makeTextImage(
            lines: [("How is the weather today?", 54)],
            width: 1000,
            height: 240
        ))
        let provider = VisionOCRProvider(optimize: true)
        let result = try await provider.recognize(image: image, language: .english)
        XCTAssertEqual(result.text, "How is the weather today?")
    }

    func testLiveGoogleTranslation() async throws {
        let translator = GoogleFreeTranslator()
        let output = try await translator.translate("How is the weather today?", to: AppLanguage.language(for: "zh-CN"))
        print("LIVE_TRANSLATION: \(output)")
        XCTAssertTrue(output.contains("天气"))
        XCTAssertTrue(output.contains("今天"))
    }

    func testLiveVisionOCRThenTranslationEndToEnd() async throws {
        let image = try XCTUnwrap(ImageLoader.makeTextImage(
            lines: [("How is the weather today?", 54)],
            width: 1000,
            height: 240
        ))
        let ocr = try await VisionOCRProvider(optimize: true).recognize(image: image, language: .english)
        let translation = try await TranslationService.translate(
            ocr.text,
            to: AppLanguage.language(for: "zh-CN"),
            provider: GoogleFreeTranslator()
        )
        XCTAssertTrue(ocr.text.contains("weather"))
        XCTAssertTrue(translation.contains("天气"))
    }

    func testLiveScreenCaptureWhenPermissionGranted() async throws {
        guard SystemScreenCapture.hasPermission() else {
            throw XCTSkip("当前测试进程没有“屏幕录制”权限；截图选择与裁剪已通过注入图像与区域坐标测试覆盖。")
        }
        let capturer = SystemScreenCapture()
        let image = try await capturer.capture(rectInTopLeftScreenCoordinates: CGRect(x: 0, y: 0, width: 120, height: 80))
        XCTAssertEqual(image.width, 240)  // Retina 2x
        XCTAssertEqual(image.height, 160)
    }
}
