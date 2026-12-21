import Foundation

struct Device: Equatable, Sendable {
    let wifi: WiFiAddress
    let version: DeviceVersion
}

enum Phase: Equatable, Sendable {
    case idle
    case checking
    case found(Device)
    case blocked(String)
    case installing(TransferStep)
    case verifying
    case uncertain(String)
    case verified
    case badFile

    var busy: Bool {
        switch self {
        case .checking, .installing, .verifying: true
        default: false
        }
    }

    var candidate: Device? {
        if case .found(let device) = self, device.version.canUpdate { return device }
        return nil
    }
}

// These functions run on a worker queue. The UI only receives immutable states.
struct Workflow: Sendable {
    var address: @Sendable () throws -> WiFiAddress = WiFiAddress.current
    var connect: @Sendable (WiFiAddress) throws -> LightningSession = {
        LightningSession(try UDPSocket(wifi: $0))
    }
    var waitForRestart: @Sendable () -> Void = { Thread.sleep(forTimeInterval: 4) }

    func check(verificationOnly: Bool) -> Phase {
        do {
            let wifi = try address()
            let version = try connect(wifi).readVersion()
            if verificationOnly {
                return version == .target ? .verified :
                    .uncertain("The device reported \(version). Wait for it to restart, then check the display and Wi-Fi again.")
            }
            return .found(Device(wifi: wifi, version: version))
        } catch {
            if verificationOnly { return .uncertain(error.localizedDescription) }
            return .blocked(error.localizedDescription)
        }
    }

    func install(_ firmware: Firmware, on device: Device, report: (Phase) -> Void) -> Phase {
        var attempted = false
        do {
            let wifi = try address()
            guard device.wifi == wifi else { return .blocked("The Wi-Fi connection changed. Check the blaster again.") }
            let session = try connect(wifi)
            try session.install(firmware, expecting: device.version) { step in
                if step == .preparing { attempted = true }
                report(.installing(step))
            }
            report(.verifying)
            waitForRestart()
            guard try address() == wifi else {
                return .uncertain("The transfer was accepted. Rejoin the same Lightning’s Wi-Fi and check the version again.")
            }
            // Use a new session ID on the existing socket, so late replies from
            // preflight cannot complete the post-install version check.
            let running = try session.readVersion()
            if running == .target { return .verified }
            return .uncertain("Transfer accepted. The device still reported \(running). Wait for restart and check again.")
        } catch {
            return attempted ? .uncertain(error.localizedDescription) : .blocked(error.localizedDescription)
        }
    }
}
