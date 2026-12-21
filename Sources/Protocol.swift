import Foundation
import CryptoKit

enum UpdateError: Error, LocalizedError {
    case image
    case network(String)
    case timeout(String)
    case rejected(String, UInt32)
    case changed
    case incompatible

    var errorDescription: String? {
        switch self {
        case .image: return "The bundled 9.0.8 file is missing or damaged. Rebuild the app with the original release file."
        case .network(let detail): return detail
        case .timeout(let step): return "No matching reply for \(step)."
        case .rejected(let step, let status): return "The Lightning rejected \(step) (code \(status))."
        case .changed: return "The version changed since the last check. Check the selected blaster again."
        case .incompatible: return "Only older 0.9.0.x Lightning firmware is eligible. Reinstalls and downgrades are disabled."
        }
    }
}

extension Array where Element == UInt8 {
    mutating func put(_ n: UInt16) {
        append(UInt8(truncatingIfNeeded: n))
        append(UInt8(n >> 8))
    }

    mutating func put(_ n: UInt32) {
        put(UInt16(truncatingIfNeeded: n))
        put(UInt16(n >> 16))
    }

    // Internal callers check the bounds of each record before decoding.
    func u16(_ i: Int) -> UInt16 { UInt16(self[i]) | UInt16(self[i + 1]) << 8 }
    func u32(_ i: Int) -> UInt32 { UInt32(u16(i)) | UInt32(u16(i + 2)) << 16 }
}

struct Firmware: Sendable {
    static let file = "fdpb_v908.bin.enc"
    static let fingerprint = "4653b2064553932b17d2fa3a60f549330aba67ed4e66aa3a3835abc9c3ec8d33"
    let descriptor: [UInt8]
    let digest: [UInt8]
    let payload: [UInt8]
    var blocks: Int { (payload.count + 511) / 512 }

    static func bundled() throws -> Firmware {
        guard let url = Bundle.main.url(forResource: file, withExtension: nil),
              let contents = try? Data(contentsOf: url) else { throw UpdateError.image }
        return try Firmware(contents)
    }

    init(_ data: Data) throws {
        guard data.count == 135440,
              SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() == Self.fingerprint
        else { throw UpdateError.image }
        descriptor = Array(data.prefix(8))
        digest = Array(data.dropFirst(8).prefix(16))
        payload = Array(data.dropFirst(64))
        // MD5 is the vendor's payload field. Pin the full package with SHA-256 above.
        guard descriptor.u32(0) == 0x08020000,
              descriptor.u32(4) == payload.count,
              Array(Insecure.MD5.hash(data: Data(payload))) == digest else { throw UpdateError.image }
    }
}

struct DeviceVersion: Equatable, Sendable, CustomStringConvertible {
    let raw: UInt32
    static let target = DeviceVersion(raw: 0x00090008)
    var canUpdate: Bool { (0x00090000..<Self.target.raw).contains(raw) }
    var description: String {
        [24, 16, 8, 0].map { String((raw >> $0) & 255) }.joined(separator: ".")
    }
}

struct Frame {
    let flags: UInt8
    let sequence: UInt16
    let command: UInt16?
    let payload: [UInt8]

    // Both reflected CRCs use the vendor's initial value and no final XOR.
    static func crc(_ bytes: ArraySlice<UInt8>, polynomial: UInt32) -> UInt32 {
        var n: UInt32 = 0x3aa3
        for b in bytes {
            n ^= UInt32(b)
            for _ in 0..<8 { n = (n >> 1) ^ (n & 1 == 1 ? polynomial : 0) }
        }
        return n
    }

    func encode() -> [UInt8] {
        var packet: [UInt8] = [0xaa]
        packet.put(UInt16(payload.count + (command == nil ? 16 : 18)))
        packet += [flags, 0xf1, 0xf0, 0, 0]
        packet.put(sequence)
        packet.put(UInt16(Self.crc(packet[...], polynomial: 0xa001)))
        if let command { packet.put(command) }
        packet += payload
        packet.put(Self.crc(packet[...], polynomial: 0xedb88320))
        return packet
    }

    // The Wi-Fi bridge can split or coalesce frames, including unrelated device logs.
    struct Decoder {
        private var buffer: [UInt8] = []

        mutating func consume(_ bytes: [UInt8]) -> [Frame] {
            buffer += bytes
            var frames = [Frame]()
            var i = 0
            while buffer.count - i >= 12 {
                let size = Int(buffer.u16(i + 1))
                let flags = buffer[i + 3]
                let ack = flags & 0x20 != 0
                guard buffer[i] == 0xaa, size >= (ack ? 16 : 18), size <= 784,
                      buffer.u16(i + 10) == Self.headerCRC(buffer[i..<(i + 10)]) else {
                    i += 1
                    continue
                }
                let end = i + size
                guard end <= buffer.count else { break }
                guard Frame.crc(buffer[i..<(end - 4)], polynomial: 0xedb88320) == buffer.u32(end - 4) else {
                    i += 1
                    continue
                }
                if buffer[i + 4] == 0xf0, buffer[i + 5] == 0xf1, flags & 0xc0 == 0 {
                    frames.append(Frame(flags: flags, sequence: buffer.u16(i + 8),
                                        command: ack ? nil : buffer.u16(i + 12),
                                        payload: Array(buffer[(i + (ack ? 12 : 14))..<(end - 4)])))
                }
                i = end
            }
            buffer.removeFirst(i)
            return frames
        }

        private static func headerCRC(_ data: ArraySlice<UInt8>) -> UInt16 {
            UInt16(Frame.crc(data, polynomial: 0xa001))
        }
    }
}
