import Foundation

protocol DatagramLink: AnyObject {
    func send(_ bytes: [UInt8]) throws
    func receive(until deadline: ContinuousClock.Instant) throws -> [UInt8]?
}

enum TransferStep: Equatable, Sendable {
    case checking, preparing, writing(Int, Int), finishing, accepted
}

final class LightningSession {
    private let link: any DatagramLink
    private var decoder = Frame.Decoder()
    private var sequence: UInt16 = 0
    private var requestNumber: UInt16 = 0
    private var sessionID: UInt8 = 0
    private let nonce: () -> UInt32

    init(_ link: any DatagramLink, nonce: @escaping () -> UInt32 = { UInt32.random(in: .min ... .max) }) {
        self.link = link
        self.nonce = nonce
    }

    private func nextSequence() -> UInt16 {
        defer { sequence &+= 1 }
        return sequence
    }

    private func waitForReply<T>(milliseconds: Int, match: (Frame) throws -> T?) throws -> T? {
        let deadline = ContinuousClock.now.advanced(by: .milliseconds(milliseconds))
        while ContinuousClock.now < deadline, let bytes = try link.receive(until: deadline) {
            var result: T?
            for frame in decoder.consume(bytes) {
                // A nonzero session on either registered incoming command requests
                // a transport ACK, independent of the update's own status reply.
                if let command = frame.command, command == 1 || command == 0x40, frame.flags & 31 != 0 {
                    let receipt = Frame(flags: frame.flags | 0x20, sequence: frame.sequence,
                                        command: nil, payload: [0,0,0,0])
                    try link.send(receipt.encode())
                }
                if result == nil { result = try match(frame) }
            }
            if let result { return result }
        }
        return nil
    }

    func readVersion() throws -> DeviceVersion {
        sessionID = sessionID % 31 + 1
        let request = Frame(flags: sessionID, sequence: nextSequence(), command: 0, payload: [0,0,0,0])
        for _ in 0..<3 {
            try link.send(request.encode())
            let reply: DeviceVersion? = try waitForReply(milliseconds: 1000) { frame in
                guard frame.command == nil, frame.flags == request.flags | 0x20,
                      frame.sequence == request.sequence, frame.payload.count == 4 else { return nil }
                return DeviceVersion(raw: frame.payload.u32(0))
            }
            if let reply { return reply }
        }
        throw UpdateError.timeout("the version check")
    }

    // Each block has its own correlation token, retained for bounded retries.
    private func exchange(_ command: UInt16, _ body: [UInt8], _ label: String,
                          attempts: Int = 3, timeout: Int = 1000) throws {
        var token = [UInt8]()
        token.put(nonce())
        token.put(requestNumber)
        token.put(command)
        requestNumber &+= 1
        for _ in 0..<attempts {
            let packet = Frame(flags: 0, sequence: nextSequence(), command: command, payload: token + body)
            try link.send(packet.encode())
            let status: UInt32? = try waitForReply(milliseconds: timeout) { frame in
                guard frame.command == 0x40, frame.payload.count >= 12,
                      frame.payload.starts(with: token) else { return nil }
                return frame.payload.u32(8)
            }
            if let status {
                guard status == 0 else { throw UpdateError.rejected(label, status) }
                return
            }
        }
        throw UpdateError.timeout(label)
    }

    func install(_ firmware: Firmware, expecting version: DeviceVersion,
                 progress: (TransferStep) -> Void) throws {
        guard version.canUpdate else { throw UpdateError.incompatible }
        progress(.checking)
        guard try readVersion() == version else { throw UpdateError.changed }
        progress(.preparing)
        try exchange(0x101, firmware.descriptor, "image verification", attempts: 10, timeout: 50)
        var begin = firmware.descriptor
        begin.put(UInt32(firmware.blocks))
        try exchange(0x102, begin, "update start", timeout: 2000)
        for index in 0..<firmware.blocks {
            let start = index * 512
            let end = min(start + 512, firmware.payload.count)
            var data = [UInt8]()
            data.put(UInt32(index))
            data.put(UInt32(end - start))
            data += firmware.payload[start..<end]
            try exchange(0x103, data, "block \(index + 1) of \(firmware.blocks)")
            progress(.writing(index + 1, firmware.blocks))
        }
        progress(.finishing)
        try exchange(0x104, firmware.digest, "final verification")
        progress(.accepted)
    }
}
