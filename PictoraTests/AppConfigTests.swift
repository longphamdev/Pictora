import AppKit
import XCTest
@testable import Pictora

final class AppConfigTests: XCTestCase {
    func testVersionTwoDecodingUsesVersionThreeAutoTypeDefaults() throws {
        let data = Data("""
        {
          "version": 2,
          "clipboardMode": "image",
          "notificationsEnabled": false,
          "localSaveDirectory": "/tmp/pictora"
        }
        """.utf8)

        let config = try JSONDecoder().decode(AppConfig.self, from: data)

        XCTAssertEqual(config.version, 3)
        XCTAssertEqual(config.clipboardMode, .image)
        XCTAssertFalse(config.notificationsEnabled)
        XCTAssertEqual(config.localSaveDirectory, "/tmp/pictora")
        XCTAssertEqual(config.autoTypeCPM, AutoTypeConfiguration.defaultCPM)
        XCTAssertEqual(config.autoTypeDelay, AutoTypeConfiguration.defaultDelay)
        XCTAssertEqual(config.autoTypeShortcut, .toggleAutoType)
    }

    func testVersionThreeRoundTripPreservesAutoTypeAndExistingFields() throws {
        let shortcut = KeyboardShortcut(
            keyCode: 42,
            modifierFlagsRawValue: NSEvent.ModifierFlags([.command, .option]).rawValue
        )
        let original = AppConfig(
            version: 3,
            clipboardMode: .image,
            launchAtLoginEnabled: true,
            startInMinimalModeWhenLaunchingAtLogin: true,
            localSaveDirectory: "/tmp/Pictora",
            rcloneExecutablePath: "/opt/homebrew/bin/rclone",
            rcloneConfigPath: "/tmp/rclone.conf",
            rcloneRemotePath: "remote:pictora",
            shouldUploadToCloud: true,
            notificationsEnabled: false,
            storeExtractedTextInHistory: true,
            regionCaptureShortcut: .captureFullScreen,
            fullScreenCaptureShortcut: .captureRegion,
            toggleClipboardModeShortcut: .toggleClipboardMode,
            aiAnswerBaseURL: "https://example.com",
            aiAnswerModel: "model",
            aiAnswerSystemPrompt: "prompt",
            aiAnswerAPIKey: "key",
            aiAnswerConnectionTestPassed: true,
            aiAnswerModeEnabled: true,
            aiAnswerShortcut: .toggleAIAnswerMode,
            autoTypeCPM: 777,
            autoTypeDelay: 2.5,
            autoTypeShortcut: shortcut,
            completedOnboarding: true
        )

        let decoded = try JSONDecoder().decode(AppConfig.self, from: JSONEncoder().encode(original))

        XCTAssertEqual(decoded.version, 3)
        XCTAssertEqual(decoded.clipboardMode, .image)
        XCTAssertTrue(decoded.launchAtLoginEnabled)
        XCTAssertTrue(decoded.startInMinimalModeWhenLaunchingAtLogin)
        XCTAssertEqual(decoded.localSaveDirectory, "/tmp/Pictora")
        XCTAssertEqual(decoded.rcloneExecutablePath, "/opt/homebrew/bin/rclone")
        XCTAssertEqual(decoded.rcloneConfigPath, "/tmp/rclone.conf")
        XCTAssertEqual(decoded.rcloneRemotePath, "remote:pictora")
        XCTAssertTrue(decoded.shouldUploadToCloud)
        XCTAssertFalse(decoded.notificationsEnabled)
        XCTAssertTrue(decoded.storeExtractedTextInHistory)
        XCTAssertEqual(decoded.regionCaptureShortcut, .captureFullScreen)
        XCTAssertEqual(decoded.fullScreenCaptureShortcut, .captureRegion)
        XCTAssertEqual(decoded.aiAnswerBaseURL, "https://example.com")
        XCTAssertEqual(decoded.aiAnswerModel, "model")
        XCTAssertEqual(decoded.aiAnswerSystemPrompt, "prompt")
        XCTAssertEqual(decoded.aiAnswerAPIKey, "key")
        XCTAssertTrue(decoded.aiAnswerConnectionTestPassed)
        XCTAssertTrue(decoded.aiAnswerModeEnabled)
        XCTAssertEqual(decoded.autoTypeCPM, 777)
        XCTAssertEqual(decoded.autoTypeDelay, 2.5)
        XCTAssertEqual(decoded.autoTypeShortcut, shortcut)
        XCTAssertTrue(decoded.completedOnboarding)
    }
}
