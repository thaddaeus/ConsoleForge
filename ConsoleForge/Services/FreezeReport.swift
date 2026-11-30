import AppKit
import Foundation

/// Help ▸ Capture Freeze Report — evidence for the "every tab stopped responding" bug.
///
/// Observed 2026-11-30: the window sat behind another app, a Dock click did nothing,
/// no tab took input — yet the MENU BAR still worked and the Window menu listed NO
/// windows. A live menu bar means the main thread was not hung, so a stack sample alone
/// would not explain it; what AppKit believed about its windows is the other half.
/// macOS wrote no hang report either, so without this the next occurrence leaves nothing.
///
/// The report is: app/process facts, every NSWindow AppKit knows about (visible?
/// on this Space? occluded? key?), then a 5-second `sample` of this process.
enum FreezeReport {
    /// The fallback for when even the menu bar is dead: run it from Terminal.app.
    static let terminalCommand = "sample ConsoleForge 5 -file ~/Desktop/ConsoleForge-freeze.txt"

    static let sampleSeconds = 5

    /// What AppKit believes about one window. A value type so the rendering is testable
    /// without a window server.
    struct WindowSnapshot: Equatable {
        var number: Int
        var title: String
        var className: String
        var isVisible: Bool
        var isOnActiveSpace: Bool
        var isMiniaturized: Bool
        var isKey: Bool
        var isMain: Bool
        var occlusionVisible: Bool
        var isExcludedFromWindowsMenu: Bool
        var frame: CGRect
        var screen: String
    }

    struct AppSnapshot: Equatable {
        var version: String
        var pid: Int32
        var isActive: Bool
        var isHidden: Bool
        var activationPolicy: String
        var keyWindow: Int?
        var mainWindow: Int?
        var windows: [WindowSnapshot]
    }

    /// Must run on main — it reads NSApp.
    @MainActor
    static func snapshot() -> AppSnapshot {
        let policy: String
        switch NSApp.activationPolicy() {
        case .regular: policy = "regular"
        case .accessory: policy = "accessory"
        case .prohibited: policy = "prohibited"
        @unknown default: policy = "unknown"
        }
        return AppSnapshot(
            version: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?",
            pid: ProcessInfo.processInfo.processIdentifier,
            isActive: NSApp.isActive,
            isHidden: NSApp.isHidden,
            activationPolicy: policy,
            keyWindow: NSApp.keyWindow?.windowNumber,
            mainWindow: NSApp.mainWindow?.windowNumber,
            windows: NSApp.windows.map { w in
                WindowSnapshot(
                    number: w.windowNumber,
                    title: w.title,
                    className: String(describing: type(of: w)),
                    isVisible: w.isVisible,
                    isOnActiveSpace: w.isOnActiveSpace,
                    isMiniaturized: w.isMiniaturized,
                    isKey: w.isKeyWindow,
                    isMain: w.isMainWindow,
                    occlusionVisible: w.occlusionState.contains(.visible),
                    isExcludedFromWindowsMenu: w.isExcludedFromWindowsMenu,
                    frame: w.frame,
                    screen: w.screen?.localizedName ?? "none")
            })
    }

    static func render(_ app: AppSnapshot, capturedAt: Date, sample: String) -> String {
        var out = """
        ConsoleForge freeze report
        captured:  \(ISO8601DateFormatter().string(from: capturedAt))
        version:   \(app.version)
        pid:       \(app.pid)
        active:    \(app.isActive)   hidden: \(app.isHidden)   policy: \(app.activationPolicy)
        key/main:  \(app.keyWindow.map(String.init) ?? "none") / \(app.mainWindow.map(String.init) ?? "none")

        == Windows AppKit knows about (\(app.windows.count)) ==

        """
        if app.windows.isEmpty { out += "(none)\n" }
        for w in app.windows {
            let f = w.frame
            out += "#\(w.number) \(w.className) \"\(w.title)\"\n"
            out += "    visible=\(w.isVisible) activeSpace=\(w.isOnActiveSpace) miniaturized=\(w.isMiniaturized)"
            out += " key=\(w.isKey) main=\(w.isMain) occlusionVisible=\(w.occlusionVisible)"
            out += " inWindowsMenu=\(!w.isExcludedFromWindowsMenu)\n"
            out += "    frame=(\(Int(f.minX)), \(Int(f.minY)), \(Int(f.width))×\(Int(f.height))) screen=\(w.screen)\n"
        }
        out += "\n== sample (\(sampleSeconds)s) ==\n\n"
        out += sample
        return out
    }

    static func fileName(for date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd-HHmmss"
        return "ConsoleForge-freeze-\(f.string(from: date)).txt"
    }

    /// Snapshot the windows NOW (before anything else changes them), sample off main,
    /// write to the Desktop and reveal it in Finder.
    @MainActor
    static func capture() {
        let app = snapshot()
        let now = Date()
        let desktop = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop")
        let dest = desktop.appendingPathComponent(fileName(for: now))
        DispatchQueue.global(qos: .userInitiated).async {
            let sample = runSample(pid: app.pid)
            let text = render(app, capturedAt: now, sample: sample)
            do {
                try text.write(to: dest, atomically: true, encoding: .utf8)
                DispatchQueue.main.async {
                    NSWorkspace.shared.activateFileViewerSelecting([dest])
                }
            } catch {
                DispatchQueue.main.async {
                    let alert = NSAlert()
                    alert.messageText = "Couldn't write the freeze report"
                    alert.informativeText = "\(dest.path)\n\n\(error.localizedDescription)"
                    alert.runModal()
                }
            }
        }
    }

    /// `/usr/bin/sample` writes its report to a file; read it back. Never on main —
    /// it takes `sampleSeconds` by design.
    private static func runSample(pid: Int32) -> String {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("consoleforge-sample-\(UUID().uuidString).txt")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/sample")
        p.arguments = ["\(pid)", "\(sampleSeconds)", "-file", tmp.path]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return "sample failed to launch: \(error)" }
        p.waitUntilExit()
        return (try? String(contentsOf: tmp, encoding: .utf8))
            ?? "sample exited \(p.terminationStatus) and wrote nothing"
    }
}
