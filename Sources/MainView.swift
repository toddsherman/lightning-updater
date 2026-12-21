import AppKit
import SwiftUI

private struct Status {
    let title: String
    let detail: String
    var symbol = "cpu"
    var color = Color.accentColor
    var fraction: Double?
}

private extension Phase {
    var status: Status {
        switch self {
        case .idle:
            return Status(title: "Check the installed version",
                          detail: "Once connected, read the version from your Lightning. This step makes no changes.")
        case .checking, .installing(.checking):
            return Status(title: "Reading the firmware version…",
                          detail: "If macOS asks, allow local network access. Stay connected to the Lightning.")
        case .found(let device):
            let version = device.version
            if version == .target {
                return Status(title: "Already on 9.0.8",
                              detail: "Your Lightning reports \(version). It matches the bundled file.",
                              symbol: "checkmark.circle.fill", color: .green)
            }
            if version.canUpdate {
                return Status(title: "Ready to update to 9.0.8",
                              detail: "The device reports \(version). Make sure the display matches and the battery is fully charged.",
                              symbol: "arrow.up.circle.fill")
            }
            return Status(title: "Update unavailable",
                          detail: "Device version \(version) is outside the supported range. This app won’t downgrade or install on an unknown version.",
                          symbol: "hand.raised.fill", color: .orange)
        case .blocked(let reason):
            return Status(title: "Couldn’t confirm the device", detail: reason,
                          symbol: "exclamationmark.triangle.fill", color: .orange)
        case .installing(.preparing):
            return Status(title: "Preparing the Lightning…",
                          detail: "Keep the blaster powered on and the Mac connected to Wi-Fi.")
        case .installing(.writing(let completed, let count)):
            return Status(title: "Installing 9.0.8  ·  \(completed) of \(count) blocks",
                          detail: "Keep power and Wi-Fi connected.", fraction: Double(completed) / Double(count))
        case .installing(.finishing):
            return Status(title: "Waiting for the final checksum…",
                          detail: "All blocks were sent. Keep power and Wi-Fi connected.")
        case .installing(.accepted), .verifying:
            return Status(title: "Checking the running version…",
                          detail: "The Lightning may restart and briefly drop Wi-Fi. Keep the power on.")
        case .uncertain(let reason):
            return Status(title: "Installation unconfirmed",
                          detail: "\(reason) Keep the power on. Verify the version before another install.",
                          symbol: "exclamationmark.triangle.fill", color: .orange)
        case .verified:
            return Status(title: "9.0.8 verified", detail: "The Lightning reports 0.9.0.8. Confirm 9.0.8 on its display before moving to the next device.",
                          symbol: "checkmark.circle.fill", color: .green)
        case .badFile:
            return Status(title: "Firmware file unavailable", detail: UpdateError.image.localizedDescription,
                          symbol: "xmark.octagon.fill", color: .red)
        }
    }
}

struct MainView: View {
    @ObservedObject var updater: Updater
    @State private var copied = false
    @State private var help = false
    @State private var confirming = false
    private let password = "lightningtech"

    private var header: some View {
        HStack(spacing: 12) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable().frame(width: 62, height: 62)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text("Lightning Updater").font(.system(size: 24, weight: .semibold))
                Text("40MAX × AIT TOY").font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                Text("Firmware 9.0.8").font(.headline)
                if updater.phase != .badFile {
                    Label("File checked", systemImage: "checkmark.seal.fill")
                        .font(.callout).foregroundStyle(.secondary).symbolRenderingMode(.multicolor)
                } else {
                    Text("Check failed").foregroundStyle(.red)
                }
            }
        }
        .padding(.leading, -6)
    }

    private var releases: some View {
        HStack(spacing: 8) {
            switch updater.release {
            case .checking:
                ProgressView().controlSize(.small)
                Text("Checking AIT TOY for new firmware…")
            case .unavailable:
                Image(systemName: "wifi.slash")
                Text("Can’t check online. The 9.0.8 file is included.")
            case .current:
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                Text("Latest listed firmware is 9.0.8")
            case .newer(let version, let url):
                Image(systemName: "arrow.up.circle.fill").foregroundStyle(.blue)
                Link("AIT TOY lists \(version) ↗", destination: url)
                Text("This app installs 9.0.8.")
            }
            Spacer()
            Button {
                updater.lookForReleases(force: true)
            } label: {
                Image(systemName: "arrow.clockwise").frame(width: 20, height: 20)
            }.buttonStyle(.plain).disabled(updater.phase.busy || updater.release == .checking)
                .help("Check the AIT TOY folder again")
                .accessibilityLabel("Refresh firmware listing")
        }
        .font(.callout).foregroundStyle(.secondary)
        .padding(.horizontal, 12).frame(height: 34)
        .background(Color.accentColor.opacity(0.065), in: RoundedRectangle(cornerRadius: 9))
    }

    private var wifi: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack(spacing: 10) {
                Image(systemName: "wifi").font(.title3).foregroundStyle(Color.accentColor)
                    .frame(width: 24)
                Text(updater.phase.busy ? "Stay on the blaster’s Wi-Fi" : "Join the blaster’s Wi-Fi").font(.system(size: 16, weight: .semibold))
                Spacer()
                Button("Wi-Fi Settings…") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.wifi-settings-extension") {
                        NSWorkspace.shared.open(url)
                    }
                }.disabled(updater.phase.busy)
            }
            Text(updater.phase.busy
                 ? "Keep this Lightning unloaded and powered on. Leave the safety engaged and avoid switching networks."
                 : "Remove the magazine and all darts. Engage the safety, then power on one Lightning. Join its network on this Mac.")
                .fixedSize(horizontal: false, vertical: true)
                .lineSpacing(2)
                .foregroundStyle(.secondary)
            Divider()
            HStack(spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Network").font(.callout).foregroundStyle(.secondary)
                    Text("lightning-xxxxxx").font(.system(size: 14, weight: .medium, design: .monospaced))
                }.frame(maxWidth: .infinity, alignment: .leading)
                Divider().frame(height: 34)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Password").font(.callout).foregroundStyle(.secondary)
                    Text(password).font(.system(size: 14, weight: .medium, design: .monospaced)).textSelection(.enabled)
                }
                Spacer()
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(password, forType: .string)
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { copied = false }
                } label: {
                    Image(systemName: copied ? "checkmark" : "doc.on.doc")
                        .frame(width: 16, height: 18)
                }
                .help(copied ? "Password copied" : "Copy password")
                .accessibilityLabel("Copy Wi-Fi password")
            }
        }.padding(20).surface()
    }

    private var status: some View {
        let message = updater.phase.status
        return HStack(alignment: .top, spacing: 10) {
            Group {
                if updater.phase.busy && message.fraction == nil {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: message.symbol).font(.title2).foregroundStyle(message.color)
                }
            }.frame(width: 24, height: 21)
            VStack(alignment: .leading, spacing: 7) {
                Text(message.title).font(.system(size: 16, weight: .semibold))
                if let fraction = message.fraction { ProgressView(value: fraction) }
                Text(message.detail).lineSpacing(2).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            }
            Spacer(minLength: 0)
        }.padding(20)
         .frame(minHeight: 122, alignment: .topLeading)
         .surface()
         .accessibilityElement(children: .combine)
         .accessibilityLabel(message.title + ". " + message.detail)
    }

    @ViewBuilder private var actions: some View {
        if let device = updater.phase.candidate {
            Button("Check Again") { updater.check() }
            Button("Install 9.0.8…") { confirming = true }
                .buttonStyle(.borderedProminent)
                .alert("Install 9.0.8 on this Lightning?", isPresented: $confirming) {
                    Button("Cancel", role: .cancel) { }
                    Button("Install 9.0.8", role: .destructive) { updater.install(on: device) }
                } message: {
                    Text("Confirm this is an AIT TOY Lightning on its own lightning-… Wi-Fi, showing \(device.version.description) on the display. It must be unloaded with the safety on and the battery fully charged.\n\nAn update from 9.0.6 to 9.0.8 has been confirmed on one Lightning. An interrupted or incompatible update could leave the blaster unusable. Keep power and Wi-Fi connected.")
                }
        } else {
            switch updater.phase {
            case .uncertain:
                Button("Start Over") { updater.reset() }
                Button("Verify Version") { updater.check() }.buttonStyle(.borderedProminent)
            case .verified, .found:
                Button("Check Again") { updater.check() }
                Button("Next Blaster") { updater.reset() }.buttonStyle(.borderedProminent)
            case .badFile:
                EmptyView()
            default:
                Button("Check Version") { updater.check() }
                    .buttonStyle(.borderedProminent).disabled(updater.phase.busy)
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            releases
            wifi
            status
            HStack(spacing: 10) {
                Button { help = true } label: { Image(systemName: "questionmark.circle").font(.title3) }
                    .buttonStyle(.plain).help("Connection help and release information")
                    .accessibilityLabel("Help")
                Text("Independent Mac updater").font(.callout).foregroundStyle(.secondary)
                Spacer()
                actions.controlSize(.large)
            }.padding(.top, 3)
        }
        .padding(.horizontal, 26).padding(.bottom, 24).padding(.top, 12)
        .frame(width: 590)
        .background(Color(nsColor: .windowBackgroundColor).ignoresSafeArea())
        .sheet(isPresented: $help) { HelpView() }
    }
}

private extension View {
    func surface() -> some View {
        background(.background, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(.primary.opacity(0.1)))
    }
}

private struct HelpView: View {
    @Environment(\.dismiss) var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Using Lightning Updater").font(.title2.weight(.semibold))
            Text("This independent Mac app includes the 40MAX 9.0.8 file for the AIT TOY Lightning. It checks the public AIT TOY folder on launch. Installation works offline. The 9.0.6 to 9.0.8 update has been confirmed on one Lightning. Other hardware revisions remain unverified.")
            Text("Before installing").font(.headline)
            Text("Use one Lightning at a time. The x’s in the network name stand for your device’s suffix. Check the exact Wi-Fi name yourself. The version response cannot identify the model or board revision.")
            Text("If there’s no reply").font(.headline)
            Text("Wait a few seconds after joining Wi-Fi. Allow Lightning Updater under System Settings → Privacy & Security → Local Network if prompted. Close other updaters and check the version again.")
            Text("After a transfer").font(.headline)
            Text("Keep power on until the device finishes. Rejoin its network if needed and verify the display and version. If the result stays unclear, stop and contact 40MAX before attempting another install.")
            HStack {
                Link("40MAX instructions", destination: URL(string: "https://40max-airsoft.com/blogs/news/lightning-brushless-flywheel-foam-dart-blaster-v9-0-5-firmware-upgrade-full-auto-mode-is-here")!)
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }.padding(26).frame(width: 465).fixedSize(horizontal: false, vertical: true)
    }
}
