import XCTest
@testable import ClipboardHistory

@MainActor
final class PreferenceTests: XCTestCase {
    func testNewSettingsHavePrivateDefaultsAndPersist() throws {
        let name = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let prefs = AppPreferences(defaults: defaults)
        XCTAssertNil(prefs.screenshotFolder)
        XCTAssertFalse(prefs.useSystemScrollbars)
        prefs.useSystemScrollbars = true
        XCTAssertFalse(prefs.keepFileCopies)
        XCTAssertTrue(prefs.useAppGrid && prefs.useGlass && prefs.animatePanel)
        XCTAssertTrue(prefs.inferPanelScreenshots && prefs.showImagePaths)
        XCTAssertEqual(prefs.previewMode, .automatic)
        prefs.useAppGrid = false
        prefs.previewMode = .never
        prefs.useGlass = false
        prefs.animatePanel = false
        prefs.keepFileCopies = true
        prefs.showImagePaths = false
        prefs.inferPanelScreenshots = false
        prefs.screenshotFolder = FileManager.default.temporaryDirectory
        let restored = AppPreferences(defaults: defaults)
        XCTAssertEqual(restored.previewMode, .never)
        XCTAssertFalse(restored.useAppGrid || restored.useGlass || restored.animatePanel)
        XCTAssertTrue(restored.useSystemScrollbars)
        XCTAssertTrue(restored.keepFileCopies)
        XCTAssertFalse(restored.inferPanelScreenshots || restored.showImagePaths)
        XCTAssertEqual(restored.screenshotFolder?.path, prefs.screenshotFolder?.path)
        restored.screenshotFolder = nil
        XCTAssertNil(AppPreferences(defaults: defaults).screenshotFolder)
    }
}
