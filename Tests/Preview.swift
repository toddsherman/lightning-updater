import AppKit
import SwiftUI

// Render static UI states without asking for network access.
@main struct Preview {
    @MainActor static func main() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.applicationIconImage = NSImage(contentsOfFile: ".build/Lightning.icns")
        let wifi = WiFiAddress(name: "en0", ip: "192.168.4.2")
        let phases: [Phase] = [
            .idle, .found(Device(wifi: wifi, version: DeviceVersion(raw: 0x00090006))),
            .installing(.writing(87, 265)), .verified,
            .uncertain("The transfer was accepted. Rejoin the same Lightning’s Wi-Fi and check the version again."),
            .blocked("Join the Lightning Wi-Fi network and wait for the Mac to get a 192.168.4.x address."),
            .badFile, .found(Device(wifi: wifi, version: DeviceVersion(raw: 0x00090009))),
            .found(Device(wifi: wifi, version: DeviceVersion(raw: 0x00090006))),
            .found(Device(wifi: wifi, version: .target))
        ]
        for (i, phase) in phases.enumerated() {
            let content = MainView(updater: Updater(preview: phase)).environment(\.colorScheme, i % 2 == 0 ? .light : .dark)
            let view = NSHostingView(rootView: content)
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: view.fittingSize), styleMask: [.borderless], backing: .buffered, defer: false)
            window.appearance = NSAppearance(named: i % 2 == 0 ? .aqua : .darkAqua)
            window.contentView = view
            view.layoutSubtreeIfNeeded()
            let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
            view.cacheDisplay(in: view.bounds, to: rep)
            let data = rep.representation(using: .png, properties: [:])!
            try data.write(to: URL(fileURLWithPath: ".build/preview-\(i).png"))
            print(i,view.bounds)
        }
    }
}
