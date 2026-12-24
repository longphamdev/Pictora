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
        XCTAssertEqual(decoded.autoTypeCPM, 777)
        XCTAssertEqual(decoded.autoTypeDelay, 2.5)
        XCTAssertEqual(decoded.autoTypeShortcut, shortcut)
        XCTAssertTrue(decoded.completedOnboarding)
    }

    func testDecodingLegacyAIConfigPreservesNonAIValuesAndDropsAIKeysOnEncode() throws {
        let legacyData = Data("""
        {
          "version": 3,
          "clipboardMode": "image",
          "launchAtLoginEnabled": true,
          "localSaveDirectory": "/tmp/legacy",
          "rcloneExecutablePath": "/opt/homebrew/bin/rclone",
          "rcloneConfigPath": "/tmp/rclone.conf",
          "rcloneRemotePath": "remote:pictora",
          "shouldUploadToCloud": true,
          "notificationsEnabled": false,
          "storeExtractedTextInHistory": true,
          "aiAnswerBaseURL": "https://example.com/v1",
          "aiAnswerModel": "model",
          "aiAnswerSystemPrompt": "prompt",
          "aiAnswerAPIKey": "secret-key",
          "aiAnswerConnectionTestPassed": true,
          "aiAnswerModeEnabled": true,
          "aiAnswerShortcut": { "keyCode": 50, "modifierFlagsRawValue": 1310720 },
          "autoTypeCPM": 600,
          "autoTypeDelay": 1.5,
          "completedOnboarding": true
        }
        """.utf8)

        let decoded = try JSONDecoder().decode(AppConfig.self, from: legacyData)

        XCTAssertEqual(decoded.version, 3)
        XCTAssertEqual(decoded.clipboardMode, .image)
        XCTAssertTrue(decoded.launchAtLoginEnabled)
        XCTAssertEqual(decoded.localSaveDirectory, "/tmp/legacy")
        XCTAssertEqual(decoded.rcloneExecutablePath, "/opt/homebrew/bin/rclone")
        XCTAssertEqual(decoded.rcloneConfigPath, "/tmp/rclone.conf")
        XCTAssertEqual(decoded.rcloneRemotePath, "remote:pictora")
        XCTAssertTrue(decoded.shouldUploadToCloud)
        XCTAssertFalse(decoded.notificationsEnabled)
        XCTAssertTrue(decoded.storeExtractedTextInHistory)
        XCTAssertEqual(decoded.autoTypeCPM, 600)
        XCTAssertEqual(decoded.autoTypeDelay, 1.5)
        XCTAssertTrue(decoded.completedOnboarding)

        let encoded = try JSONEncoder().encode(decoded)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        let aiKeys = object.keys.filter { $0.lowercased().hasPrefix("aianswer") }
        XCTAssertTrue(aiKeys.isEmpty, "Expected AI keys to be dropped, found: \(aiKeys)")
        XCTAssertEqual(object["localSaveDirectory"] as? String, "/tmp/legacy")
        XCTAssertEqual(object["rcloneRemotePath"] as? String, "remote:pictora")
    }
}
