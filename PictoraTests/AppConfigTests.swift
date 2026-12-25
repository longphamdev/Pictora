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
        XCTAssertNil(config.lastUsedCameraID)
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
            lastUsedCameraID: "faceTime-camera",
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
        XCTAssertEqual(decoded.lastUsedCameraID, "faceTime-camera")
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
        XCTAssertNil(decoded.lastUsedCameraID)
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

private enum LegacyCaptureClipboardMode: String, Decodable {
    case ocrText
    case image
}

private struct LegacyV3AppConfig: Decodable {
    let version: Int
    let clipboardMode: LegacyCaptureClipboardMode
    let launchAtLoginEnabled: Bool
    let startInMinimalModeWhenLaunchingAtLogin: Bool
    let localSaveDirectory: String
    let rcloneExecutablePath: String
    let rcloneConfigPath: String
    let rcloneRemotePath: String
    let shouldUploadToCloud: Bool
    let notificationsEnabled: Bool
    let storeExtractedTextInHistory: Bool
    let regionCaptureShortcut: KeyboardShortcut
    let fullScreenCaptureShortcut: KeyboardShortcut
    let toggleClipboardModeShortcut: KeyboardShortcut
    let autoTypeCPM: Int
    let autoTypeDelay: TimeInterval
    let autoTypeShortcut: KeyboardShortcut
    let completedOnboarding: Bool
}

private final class TemporaryHomeFileManager: FileManager {
    let home: URL

    init(home: URL) {
        self.home = home
        super.init()
    }

    override var homeDirectoryForCurrentUser: URL {
        home
    }
}

final class AppConfigStoreTests: XCTestCase {
    private var home: URL!
    private var configDirectory: URL!
    private var configURL: URL!
    private var backupURL: URL!
    private var defaults: UserDefaults!
    private var suiteName: String!

    override func setUpWithError() throws {
        try super.setUpWithError()
        home = FileManager.default.temporaryDirectory
            .appendingPathComponent("pictora-config-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        configDirectory = home
            .appendingPathComponent(".config", isDirectory: true)
            .appendingPathComponent("pictora", isDirectory: true)
        configURL = configDirectory.appendingPathComponent("config.json")
        backupURL = configDirectory.appendingPathComponent("config.json.backup")
        suiteName = "pictora-config-tests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        defaults.removePersistentDomain(forName: suiteName)
    }

    override func tearDownWithError() throws {
        if let configDirectory {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: configDirectory.path)
        }
        if let configURL {
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: configURL.path)
        }
        if let defaults, let suiteName {
            defaults.removePersistentDomain(forName: suiteName)
        }
        if let home {
            try? FileManager.default.removeItem(at: home)
        }
        defaults = nil
        try super.tearDownWithError()
    }

    private func makeStore() -> AppConfigStore {
        AppConfigStore(
            fileManager: TemporaryHomeFileManager(home: home),
            defaults: defaults
        )
    }

    private func writeConfig(_ string: String) throws {
        try FileManager.default.createDirectory(at: configDirectory, withIntermediateDirectories: true)
        try Data(string.utf8).write(to: configURL)
    }

    private func permissions(at url: URL) throws -> Int {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        return (attributes[.posixPermissions] as? NSNumber)?.intValue ?? -1
    }

    func testMissingFileMigratesFromUserDefaultsWithoutBackup() throws {
        defaults.set(false, forKey: "extractModeEnabled")
        defaults.set(true, forKey: "launchAtLoginEnabled")
        defaults.set("/tmp/migrated-rclone", forKey: "rcloneExecutablePath")
        defaults.set("remote:migrated", forKey: "rcloneRemotePath")

        let store = makeStore()
        let loaded = store.load()

        XCTAssertNil(store.loadIssue)
        XCTAssertEqual(loaded.clipboardMode, .image)
        XCTAssertTrue(loaded.launchAtLoginEnabled)
        XCTAssertEqual(loaded.rcloneExecutablePath, "/tmp/migrated-rclone")
        XCTAssertEqual(loaded.rcloneRemotePath, "remote:migrated")
        XCTAssertTrue(FileManager.default.fileExists(atPath: configURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: backupURL.path))
    }

    func testValidFileLoadsUnchangedWithoutBackup() throws {
        let original = """
        {
          "version": 3,
          "clipboardMode": "image",
          "launchAtLoginEnabled": true,
          "localSaveDirectory": "/tmp/valid",
          "rcloneRemotePath": "remote:valid",
          "notificationsEnabled": false,
          "autoTypeCPM": 600,
          "autoTypeDelay": 1.5,
          "completedOnboarding": true
        }
        """
        try writeConfig(original)
        let originalData = try Data(contentsOf: configURL)

        let store = makeStore()
        let loaded = store.load()

        XCTAssertNil(store.loadIssue)
        XCTAssertEqual(loaded.clipboardMode, .image)
        XCTAssertTrue(loaded.launchAtLoginEnabled)
        XCTAssertEqual(loaded.localSaveDirectory, "/tmp/valid")
        XCTAssertEqual(loaded.rcloneRemotePath, "remote:valid")
        XCTAssertFalse(loaded.notificationsEnabled)
        XCTAssertEqual(loaded.autoTypeCPM, 600)
        XCTAssertEqual(loaded.autoTypeDelay, 1.5)
        XCTAssertTrue(loaded.completedOnboarding)
        XCTAssertEqual(try Data(contentsOf: configURL), originalData)
        XCTAssertFalse(FileManager.default.fileExists(atPath: backupURL.path))
    }

    func testOneInvalidFieldKeepsValidFieldsAndBacksUpOriginal() throws {
        let original = """
        {
          "version": 3,
          "clipboardMode": "image",
          "localSaveDirectory": "/tmp/keep-me",
          "rcloneRemotePath": "remote:keep",
          "notificationsEnabled": false,
          "autoTypeCPM": "not-a-number",
          "completedOnboarding": true
        }
        """
        try writeConfig(original)
        let originalData = try Data(contentsOf: configURL)

        let store = makeStore()
        let loaded = store.load()

        XCTAssertEqual(store.loadIssue, .partial(backupURL: backupURL))
        XCTAssertEqual(loaded.clipboardMode, .image)
        XCTAssertEqual(loaded.localSaveDirectory, "/tmp/keep-me")
        XCTAssertEqual(loaded.rcloneRemotePath, "remote:keep")
        XCTAssertFalse(loaded.notificationsEnabled)
        XCTAssertTrue(loaded.completedOnboarding)
        XCTAssertEqual(loaded.autoTypeCPM, AutoTypeConfiguration.defaultCPM)
        XCTAssertEqual(try Data(contentsOf: backupURL), originalData)
        XCTAssertEqual(try permissions(at: backupURL), 0o600)

        let saved = try JSONDecoder().decode(AppConfig.self, from: Data(contentsOf: configURL))
        XCTAssertEqual(saved.localSaveDirectory, "/tmp/keep-me")
        XCTAssertEqual(saved.rcloneRemotePath, "remote:keep")
        XCTAssertEqual(saved.autoTypeCPM, AutoTypeConfiguration.defaultCPM)
    }

    func testMalformedJSONIsBackedUpBeforeReplacement() throws {
        let original = "{ this is not json"
        try writeConfig(original)
        let originalData = Data(original.utf8)
        defaults.set(false, forKey: "extractModeEnabled")

        let store = makeStore()
        let loaded = store.load()

        XCTAssertEqual(store.loadIssue, .malformed(backupURL: backupURL))
        XCTAssertEqual(loaded.clipboardMode, .image)
        XCTAssertEqual(try Data(contentsOf: backupURL), originalData)
        XCTAssertEqual(try permissions(at: backupURL), 0o600)
        XCTAssertNoThrow(try JSONDecoder().decode(AppConfig.self, from: Data(contentsOf: configURL)))
    }

    func testFailedBackupLeavesOriginalUntouchedAndBlocksLaterSaves() throws {
        let original = """
        {
          "version": 3,
          "clipboardMode": "image",
          "autoTypeCPM": "bad"
        }
        """
        try writeConfig(original)
        let originalData = try Data(contentsOf: configURL)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: configDirectory.path)

        let store = makeStore()
        _ = store.load()
        XCTAssertEqual(store.loadIssue, .backupFailed(configURL: configURL))
        XCTAssertEqual(try Data(contentsOf: configURL), originalData)
        XCTAssertFalse(FileManager.default.fileExists(atPath: backupURL.path))

        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: configDirectory.path)
        store.save(AppConfig(localSaveDirectory: "/tmp/should-not-be-written"))

        XCTAssertEqual(try Data(contentsOf: configURL), originalData)
    }

    func testUnreadableOriginalIsLeftUntouchedAndBlocksLaterSaves() throws {
        let original = """
        {
          "version": 3,
          "localSaveDirectory": "/tmp/unreadable"
        }
        """
        try writeConfig(original)
        let originalData = try Data(contentsOf: configURL)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: configURL.path)

        let store = makeStore()
        _ = store.load()
        XCTAssertEqual(store.loadIssue, .unreadable(configURL: configURL))
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: configURL.path)
        XCTAssertEqual(try Data(contentsOf: configURL), originalData)

        store.save(AppConfig(localSaveDirectory: "/tmp/should-not-be-written"))
        XCTAssertEqual(try Data(contentsOf: configURL), originalData)
    }

    func testExistingBackupIsNeverOverwritten() throws {
        let existingBackup = "older backup contents"
        let original = "{ invalid"
        try writeConfig(original)
        try Data(existingBackup.utf8).write(to: backupURL)

        let store = makeStore()
        _ = store.load()

        let secondBackupURL = configDirectory.appendingPathComponent("config.json.backup-1")
        XCTAssertEqual(store.loadIssue, .malformed(backupURL: secondBackupURL))
        XCTAssertEqual(try String(contentsOf: backupURL, encoding: .utf8), existingBackup)
        XCTAssertEqual(try Data(contentsOf: secondBackupURL), Data(original.utf8))
        XCTAssertEqual(try permissions(at: secondBackupURL), 0o600)
    }
    func testCameraModeConfigDecodesUnderLegacyRulesAndReloadsAsCamera() throws {
        let shortcut = KeyboardShortcut(
            keyCode: 42,
            modifierFlagsRawValue: NSEvent.ModifierFlags([.command, .option]).rawValue
        )
        let original = AppConfig(
            version: 3,
            clipboardMode: .camera,
            lastUsedCameraID: "iphone-camera",
            launchAtLoginEnabled: true,
            startInMinimalModeWhenLaunchingAtLogin: true,
            localSaveDirectory: "/tmp/camera",
            rcloneExecutablePath: "/opt/homebrew/bin/rclone",
            rcloneConfigPath: "/tmp/rclone.conf",
            rcloneRemotePath: "remote:camera",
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

        let store = makeStore()
        store.save(original)
        let savedData = try Data(contentsOf: configURL)

        let legacy = try JSONDecoder().decode(LegacyV3AppConfig.self, from: savedData)
        XCTAssertEqual(legacy.clipboardMode, .image)
        XCTAssertTrue(legacy.launchAtLoginEnabled)
        XCTAssertTrue(legacy.startInMinimalModeWhenLaunchingAtLogin)
        XCTAssertEqual(legacy.localSaveDirectory, "/tmp/camera")
        XCTAssertEqual(legacy.rcloneExecutablePath, "/opt/homebrew/bin/rclone")
        XCTAssertEqual(legacy.rcloneConfigPath, "/tmp/rclone.conf")
        XCTAssertEqual(legacy.rcloneRemotePath, "remote:camera")
        XCTAssertTrue(legacy.shouldUploadToCloud)
        XCTAssertFalse(legacy.notificationsEnabled)
        XCTAssertTrue(legacy.storeExtractedTextInHistory)
        XCTAssertEqual(legacy.regionCaptureShortcut, .captureFullScreen)
        XCTAssertEqual(legacy.fullScreenCaptureShortcut, .captureRegion)
        XCTAssertEqual(legacy.toggleClipboardModeShortcut, .toggleClipboardMode)
        XCTAssertEqual(legacy.autoTypeCPM, 777)
        XCTAssertEqual(legacy.autoTypeDelay, 2.5)
        XCTAssertEqual(legacy.autoTypeShortcut, shortcut)
        XCTAssertTrue(legacy.completedOnboarding)

        let reloadedStore = makeStore()
        let loaded = reloadedStore.load()
        XCTAssertNil(reloadedStore.loadIssue)
        XCTAssertEqual(loaded.clipboardMode, .camera)
        XCTAssertEqual(loaded.lastUsedCameraID, "iphone-camera")
        XCTAssertTrue(loaded.cameraModeEnabled)
        XCTAssertTrue(loaded.launchAtLoginEnabled)
        XCTAssertTrue(loaded.startInMinimalModeWhenLaunchingAtLogin)
        XCTAssertEqual(loaded.localSaveDirectory, "/tmp/camera")
        XCTAssertEqual(loaded.rcloneExecutablePath, "/opt/homebrew/bin/rclone")
        XCTAssertEqual(loaded.rcloneConfigPath, "/tmp/rclone.conf")
        XCTAssertEqual(loaded.rcloneRemotePath, "remote:camera")
        XCTAssertTrue(loaded.shouldUploadToCloud)
        XCTAssertFalse(loaded.notificationsEnabled)
        XCTAssertTrue(loaded.storeExtractedTextInHistory)
        XCTAssertEqual(loaded.regionCaptureShortcut, .captureFullScreen)
        XCTAssertEqual(loaded.fullScreenCaptureShortcut, .captureRegion)
        XCTAssertEqual(loaded.toggleClipboardModeShortcut, .toggleClipboardMode)
        XCTAssertEqual(loaded.autoTypeCPM, 777)
        XCTAssertEqual(loaded.autoTypeDelay, 2.5)
        XCTAssertEqual(loaded.autoTypeShortcut, shortcut)
        XCTAssertTrue(loaded.completedOnboarding)

        let preferences = AppPreferences(configStore: makeStore())
        XCTAssertEqual(preferences.clipboardMode, .camera)
        XCTAssertEqual(preferences.lastUsedCameraID, "iphone-camera")
    }

}
