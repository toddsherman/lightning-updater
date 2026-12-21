import AppKit
import SwiftUI

@MainActor final class Updater: ObservableObject {
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var release: ReleaseCheck = .unavailable
    private var lastLookup: Date?
    private let queue = DispatchQueue(label: "local.lightning.updates", qos: .userInitiated)
    private let workflow = Workflow()

    init() {
        if (try? Firmware.bundled()) == nil { phase = .badFile }
    }

    #if PREVIEW
    init(preview: Phase) { phase = preview; release = .current }
    #endif

    func lookForReleases(force: Bool = false) {
        guard !phase.busy, release != .checking else { return }
        if !force, let lastLookup {
            let interval: TimeInterval = release == .unavailable ? 15 : 3600
            guard Date().timeIntervalSince(lastLookup) >= interval else { return }
        }
        lastLookup = Date()
        release = .checking
        Task { release = await ReleaseCheck.fetch() }
    }

    func check() {
        guard !phase.busy, phase != .badFile else { return }
        let verificationOnly: Bool
        if case .uncertain = phase { verificationOnly = true } else { verificationOnly = false }
        phase = verificationOnly ? .verifying : .checking
        queue.async { [workflow] in
            let result = workflow.check(verificationOnly: verificationOnly)
            DispatchQueue.main.async { self.phase = result }
        }
    }

    func install(on device: Device) {
        guard phase.candidate == device else { return }
        guard let file = try? Firmware.bundled() else { phase = .badFile; return }
        phase = .installing(.checking)
        queue.async { [workflow] in
            let activity = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiated, .idleSystemSleepDisabled],
                reason: "Keep Wi-Fi available while installing Lightning firmware")
            defer { ProcessInfo.processInfo.endActivity(activity) }
            let result = workflow.install(file, on: device) { phase in
                DispatchQueue.main.async { self.phase = phase }
            }
            DispatchQueue.main.async { self.phase = result }
        }
    }

    func reset() {
        guard !phase.busy, phase != .badFile else { return }
        phase = .idle
    }
}

#if !PREVIEW
@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let updater = Updater()
    var window: NSWindow!

    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = NSMenu()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About Lightning Updater", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide Lightning Updater", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: "Quit Lightning Updater", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let root = NSMenuItem()
        root.submenu = appMenu
        menu.addItem(root)
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let editItem = NSMenuItem()
        editItem.submenu = edit
        menu.addItem(editItem)
        NSApp.mainMenu = menu

        let view = NSHostingView(rootView: MainView(updater: updater))
        window = NSWindow(contentRect: NSRect(origin: .zero, size: view.fittingSize),
                          styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        window.title = "Lightning Updater"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.contentView = view
        window.delegate = self
        window.isReleasedWhenClosed = false
        window.center()
        window.makeKeyAndOrderFront(nil)
        updater.lookForReleases()
        NSApp.activate()
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        updater.lookForReleases()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if updater.phase.busy { NSSound.beep(); return false }
        return true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        windowShouldClose(window) ? .terminateNow : .terminateCancel
    }
}

@main struct EntryPoint {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.setActivationPolicy(.regular)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
#endif
