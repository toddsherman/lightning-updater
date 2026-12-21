import CryptoKit
import Foundation

private func check(_ condition: Bool, _ message: String = #function, line: Int = #line) {
    if !condition { fatalError("Check failed on line \(line) — \(message)") }
}

private func mustFail(_ verify: (UpdateError) -> Bool, _ body: () throws -> Void, line: Int = #line) {
    do {
        try body()
        fatalError("Unexpected success on line \(line)")
    } catch let error as UpdateError {
        check(verify(error), "Unexpected error on line \(line) — \(error.localizedDescription)")
    } catch {
        fatalError(error.localizedDescription)
    }
}

private func reply(_ flags: UInt8, _ seq: UInt16, _ cmd: UInt16?, _ body: [UInt8]) -> [UInt8] {
    var packet = Frame(flags: flags, sequence: seq, command: cmd, payload: body).encode()
    packet[4] = 0xf0
    packet[5] = 0xf1
    let header = Array(packet.prefix(10))
    var result = header
    result.put(UInt16(Frame.crc(header[...], polynomial: 0xa001)))
    result += packet[12..<(packet.count - 4)]
    result.put(Frame.crc(result[...], polynomial: 0xedb88320))
    return result
}

private final class Peer: DatagramLink {
    enum Scenario { case normal, silent, stale, malformed, rejected, lost, wrongToken, wrongCommand, finalLost, busy, restarted, restartOffline }
    let scenario: Scenario
    var version: UInt32 = 0x00090006
    var packets: [[UInt8]] = []
    var queue: [[UInt8]] = []
    var dropFirst = true

    init(_ scenario: Scenario) { self.scenario = scenario }

    func send(_ bytes: [UInt8]) throws {
        packets.append(bytes)
        let cmd = bytes.u16(12)
        let seq = bytes.u16(8)
        if scenario == .silent { return }
        if cmd == 0 {
            if scenario == .restartOffline && seq != 0 { return }
            if scenario == .restarted && seq != 0 { version = DeviceVersion.target.raw }
            var v = [UInt8]()
            v.put(version)
            if scenario == .malformed { v.removeLast() }
            queue.append(reply(0x20 | bytes[3], scenario == .stale ? seq &+ 1 : seq, nil, v))
            return
        }
        if cmd == 0x104 && scenario == .finalLost { return }
        if cmd == 0x103 && scenario == .lost && dropFirst {
            dropFirst = false
            return
        }
        var body = Array(bytes[14..<22])
        if scenario == .wrongToken { body[0] ^= 1 }
        if scenario == .busy { return }
        body.put(UInt32(cmd == 0x102 && scenario == .rejected ? 9 : 0))
        queue.append(reply(0, seq, scenario == .wrongCommand ? 0x41 : 0x40, body))
    }

    func receive(until: ContinuousClock.Instant) throws -> [UInt8]? {
        queue.isEmpty ? nil : queue.removeFirst()
    }
}

@main
struct Checks {
    static func main() throws {
        let file = try Data(contentsOf: URL(fileURLWithPath: "Resources/" + Firmware.file))
        let firmware = try Firmware(file)
        check(firmware.blocks == 265 && firmware.payload.count == 135376)
        let old = DeviceVersion(raw: 0x00090006)
        if CommandLine.arguments.count == 2, let port = UInt16(CommandLine.arguments[1]) {
            let client = LightningSession(try UDPSocket(loopbackPort: 0, peerPort: port))
            var states: [TransferStep] = []
            try client.install(firmware, expecting: old) { states.append($0) }
            check(states.last == .accepted)
            check(try client.readVersion() == .target)
            print("PASS  UDP loopback transfer and post-install check")
            return
        }
        var bad = file
        bad[500] ^= 1
        for sample in [bad, file.dropLast(), Data(), file + Data([0])] {
            mustFail({ if case .image = $0 { return true }; return false }) { _ = try Firmware(sample) }
        }
        check(!DeviceVersion.target.canUpdate && old.canUpdate)
        check(DeviceVersion.target.description == "0.9.0.8")
        for value: UInt32 in 0x00090000...0x00090007 { check(DeviceVersion(raw: value).canUpdate) }
        print("PASS  Release file, integrity checks and version policy")

        func listing(_ code: Int, _ id: String, parent: String = ReleaseCheck.rootID) -> String {
            """
            ["\(id)",["\(parent)"],"fdpb_v\(code).bin.enc-2026-03-16","application/vnd.google-apps.folder"]
            """
        }
        let currentID = "currentfolderID"
        let listingHTML = listing(908, currentID) + listing(907, "previousFolder") + listing(999, "unrelatedFolder", parent: "unrelated")
        let current = ReleaseCheck.latest(in: listingHTML)!
        check(current.code == 908 && current.id == currentID)
        let fileEntry = """
        ["\(ReleaseCheck.bundledID)",["\(currentID)"],"fdpb_v908.bin.enc","application/octet-stream"]
        """
        check(ReleaseCheck.evaluate(current, page: fileEntry) == .current)
        check(ReleaseCheck.evaluate(current, page: fileEntry.replacingOccurrences(of: "908", with: "907")) == .unavailable)
        check(ReleaseCheck.evaluate(current, page: fileEntry.replacingOccurrences(of: ReleaseCheck.bundledID, with: "differentFileID")) == .unavailable)
        let futureHTML = (listing(909, "futureFolderID") + listingHTML)
            .replacingOccurrences(of: "[", with: #"\x5b"#)
            .replacingOccurrences(of: "]", with: #"\x5d"#)
            .replacingOccurrences(of: "\"", with: #"\x22"#)
            .replacingOccurrences(of: "/", with: #"\/"#)
        let future = ReleaseCheck.latest(in: futureHTML)!
        let futureFile = fileEntry.replacingOccurrences(of: currentID, with: "futureFolderID")
            .replacingOccurrences(of: "908.bin", with: "909_1.bin")
        check(ReleaseCheck.evaluate(future, page: futureFile) == .newer("9.0.9", future.url))
        check(ReleaseCheck.evaluate(future, page: fileEntry) == .unavailable)
        check(ReleaseCheck.latest(in: "Sign in") == nil)
        check(ReleaseCheck.latest(in: listing(1000, "versionTenFolder") + listingHTML)?.version == "10.0.0")
        print("PASS  Public release discovery, numeric ordering, missing files and newer releases")

        let versionReply = reply(0x21, 0, nil, [4,0,9,0])
        for i in 0...versionReply.count {
            var parser = Frame.Decoder()
            let a = parser.consume([8, 7, 0xaa, 0xff] + versionReply.prefix(i))
            let b = parser.consume(Array(versionReply.dropFirst(i)) + versionReply)
            check((a + b).count == 2)
        }
        for i in versionReply.indices {
            var broken = versionReply
            broken[i] ^= 1
            var parser = Frame.Decoder()
            check(parser.consume(broken + versionReply).count == 1)
        }
        var parser = Frame.Decoder()
        let outgoing = Frame(flags: 1, sequence: 0, command: 0, payload: [0,0,0,0]).encode()
        check(parser.consume(outgoing).isEmpty)
        check(parser.consume([UInt8](repeating: 0xaa, count: 65535) + versionReply).count == 1)
        print("PASS  Corruption, splits, coalescing, noise and direction")

        let reference = Peer(.normal)
        var progress: [TransferStep] = []
        try LightningSession(reference, nonce: { 0x12345678 }).install(firmware, expecting: old) {
            progress.append($0)
        }
        let expected = [TransferStep.checking, .preparing] + (1...265).map { TransferStep.writing($0, 265) } + [.finishing, .accepted]
        check(progress == expected)
        check(reference.packets.count == 269)
        let stream = Data(reference.packets.joined())
        let hash = SHA256.hash(data: stream).map { String(format: "%02x", $0) }.joined()
        // Generated by Tests/reference.py from the manufacturer's Windows tool.
        check(hash == "83413619351d95832ac1b00eeb551502dec22d3c51cd6902754c94f258d68381", hash)
        print("PASS  All 269 outgoing frames match the Windows reference")

        for scenario in [Peer.Scenario.silent, .stale, .malformed, .wrongToken, .wrongCommand, .busy, .finalLost] {
            let peer = Peer(scenario)
            var accepted = false
            mustFail({ if case .timeout = $0 { return true }; return false }) {
                try LightningSession(peer).install(firmware, expecting: old) { if $0 == .accepted { accepted = true } }
            }
            check(!accepted)
            switch scenario {
            case .silent, .stale, .malformed: check(peer.packets.count == 3)
            case .finalLost: check(peer.packets.count == 271)
            default: check(peer.packets.count == 11)
            }
        }
        let rejected = Peer(.rejected)
        mustFail({ if case .rejected(_, 9) = $0 { return true }; return false }) {
            try LightningSession(rejected).install(firmware, expecting: old) { _ in }
        }
        check(rejected.packets.count == 3)
        let retry = Peer(.lost)
        try LightningSession(retry).install(firmware, expecting: old) { _ in }
        check(retry.packets.count == 270)
        check(retry.packets[3].dropFirst(12).dropLast(4) == retry.packets[4].dropFirst(12).dropLast(4))
        print("PASS  Bounded retries, lost responses, mismatched replies and device errors")

        for raw: UInt32 in [0, 0x00090008, 0x00090009, 0x00090100, 0x10090004, .max] {
            let peer = Peer(.normal)
            mustFail({ if case .incompatible = $0 { return true }; return false }) {
                try LightningSession(peer).install(firmware, expecting: DeviceVersion(raw: raw)) { _ in }
            }
            check(peer.packets.isEmpty)
        }
        let changed = Peer(.normal)
        changed.version = 0x00090005
        mustFail({ if case .changed = $0 { return true }; return false }) {
            try LightningSession(changed).install(firmware, expecting: old) { _ in }
        }
        check(changed.packets.count == 1)
        print("PASS  No transfer to newer, current, unknown or changed versions")

        let wifi = WiFiAddress(name: "en0", ip: "192.168.4.2")
        let device = Device(wifi: wifi, version: old)
        for scenario in [Peer.Scenario.normal, .restarted, .restartOffline, .rejected, .silent, .finalLost] {
            let workflow = Workflow(address: { wifi },
                                    connect: { _ in LightningSession(Peer(scenario)) },
                                    waitForRestart: {})
            let phase = workflow.check(verificationOnly: false)
            if scenario == .silent {
                check(phase.candidate == nil)
            } else {
                check(phase.candidate == device)
            }
            check(workflow.check(verificationOnly: true).candidate == nil)
            var states = [Phase]()
            let outcome = workflow.install(firmware, on: device) { states.append($0) }
            check(states.allSatisfy { $0.busy && $0.candidate == nil })
            switch (scenario, outcome) {
            case (.normal, .uncertain), (.restartOffline, .uncertain), (.restarted, .verified):
                check(states.last == .verifying)
            case (.rejected, .uncertain), (.finalLost, .uncertain), (.silent, .blocked):
                check(!states.contains(.verifying))
            default: fatalError("Unexpected workflow state for \(scenario) — \(outcome)")
            }
        }
        let different = WiFiAddress(name: "en1", ip: "192.168.4.3")
        let moved = Workflow(address: { different }, connect: { _ in fatalError("Connected after interface change") })
        if case .blocked = moved.install(firmware, on: device, report: { _ in }) {} else { fatalError("Expected a block") }
        print("PASS  Reboot verification, interrupted transfers and interface change guards")
    }
}
