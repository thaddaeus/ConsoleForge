import XCTest
@testable import ConsoleForge

final class FreezeReportTests: XCTestCase {
    private func app(windows: [FreezeReport.WindowSnapshot]) -> FreezeReport.AppSnapshot {
        .init(version: "0.10.1", pid: 42, isActive: false, isHidden: false,
              activationPolicy: "regular", keyWindow: nil, mainWindow: nil, windows: windows)
    }

    /// The observed failure: AppKit listed NO windows. The report must say so plainly.
    func testReportStatesWhenAppKitKnowsNoWindows() {
        let text = FreezeReport.render(app(windows: []), capturedAt: Date(), sample: "S")
        XCTAssertTrue(text.contains("Windows AppKit knows about (0)"))
        XCTAssertTrue(text.contains("(none)"))
    }

    func testReportListsEachWindowsVisibilityAndSpace() {
        let w = FreezeReport.WindowSnapshot(
            number: 7, title: "ConsoleForge", className: "SwiftUI.AppKitWindow",
            isVisible: false, isOnActiveSpace: false, isMiniaturized: false,
            isKey: false, isMain: false, occlusionVisible: false,
            isExcludedFromWindowsMenu: true, frame: CGRect(x: 0, y: 0, width: 1200, height: 800),
            screen: "Built-in")
        let text = FreezeReport.render(app(windows: [w]), capturedAt: Date(), sample: "")
        XCTAssertTrue(text.contains("#7 SwiftUI.AppKitWindow \"ConsoleForge\""))
        XCTAssertTrue(text.contains("visible=false activeSpace=false"))
        XCTAssertTrue(text.contains("inWindowsMenu=false"))
        XCTAssertTrue(text.contains("1200×800"))
    }

    func testReportIncludesTheSample() {
        let text = FreezeReport.render(app(windows: []), capturedAt: Date(), sample: "Thread_1 main")
        XCTAssertTrue(text.hasSuffix("Thread_1 main"))
    }

    func testFileNameIsTimestampedSoReportsNeverOverwrite() {
        let d = Date(timeIntervalSince1970: 0)
        XCTAssertTrue(FreezeReport.fileName(for: d).hasPrefix("ConsoleForge-freeze-"))
        XCTAssertTrue(FreezeReport.fileName(for: d).hasSuffix(".txt"))
        XCTAssertNotEqual(FreezeReport.fileName(for: d),
                          FreezeReport.fileName(for: d.addingTimeInterval(1)))
    }

    func testTerminalCommandTargetsTheAppByName() {
        XCTAssertTrue(FreezeReport.terminalCommand.hasPrefix("sample ConsoleForge "))
    }
}
