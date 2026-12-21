import Foundation
import Darwin
import SystemConfiguration

struct WiFiAddress: Equatable, Sendable {
    let name: String
    let ip: String

    static func current() throws -> WiFiAddress {
        let interfaces = SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] ?? []
        let names = Set(interfaces.compactMap { interface -> String? in
            guard let type = SCNetworkInterfaceGetInterfaceType(interface),
                  CFEqual(type, kSCNetworkInterfaceTypeIEEE80211) else { return nil }
            return SCNetworkInterfaceGetBSDName(interface) as String?
        })
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let head else {
            throw UpdateError.network("macOS couldn’t list the network interfaces.")
        }
        defer { freeifaddrs(head) }
        var found = [WiFiAddress]()
        for node in sequence(first: head, next: { $0.pointee.ifa_next }) {
            let adapter = node.pointee
            let name = String(cString: adapter.ifa_name)
            guard names.contains(name), adapter.ifa_flags & UInt32(IFF_UP) != 0,
                  let addr = adapter.ifa_addr, addr.pointee.sa_family == AF_INET else { continue }
            let ip = addr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
                UInt32(bigEndian: $0.pointee.sin_addr.s_addr)
            }
            if (0xc0a80402...0xc0a804fe).contains(ip) {
                found.append(WiFiAddress(name: name, ip: "192.168.4.\(ip & 255)"))
            }
        }
        guard found.count == 1 else {
            throw UpdateError.network(found.isEmpty
                ? "Join the Lightning Wi-Fi network and wait for the Mac to get a 192.168.4.x address."
                : "More than one Wi-Fi address matches. Connect to just one Lightning and check again.")
        }
        return found[0]
    }
}

private func ipv4(_ ip: String, port: UInt16) -> sockaddr_in {
    var value = sockaddr_in()
    value.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    value.sin_family = sa_family_t(AF_INET)
    value.sin_port = port.bigEndian
    value.sin_addr = in_addr(s_addr: inet_addr(ip))
    return value
}

private func socketError(_ operation: String) -> UpdateError {
    let number = errno
    if number == EADDRINUSE {
        return .network("UDP port 53000 is in use. Close other updaters and try again.")
    }
    if number == EPERM || number == EACCES || number == EHOSTUNREACH {
        return .network("Check Wi-Fi and allow Lightning Updater in System Settings → Privacy & Security → Local Network.")
    }
    return .network("\(operation) failed. \(String(cString: strerror(number)))")
}

// No user-configurable destination. Bind the source address and interface, even
// when another adapter or VPN routes the same private address range.
final class UDPSocket: DatagramLink {
    private let fd: Int32
    private let peer: sockaddr_in

    convenience init(wifi: WiFiAddress) throws {
        try self.init(interface: wifi.name, source: wifi.ip, localPort: 53000,
                      destination: "192.168.4.1", remotePort: 53400)
    }

    #if TESTING
    convenience init(loopbackPort: UInt16, peerPort: UInt16) throws {
        try self.init(interface: "lo0", source: "127.0.0.1", localPort: loopbackPort,
                      destination: "127.0.0.1", remotePort: peerPort)
    }
    #endif

    private init(interface: String, source: String, localPort: UInt16,
                 destination: String, remotePort: UInt16) throws {
        let socketFD = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard socketFD >= 0 else { throw socketError("Opening Wi-Fi") }
        do {
            var index = if_nametoindex(interface)
            guard index != 0,
                  setsockopt(socketFD, IPPROTO_IP, IP_BOUND_IF, &index,
                             socklen_t(MemoryLayout.size(ofValue: index))) == 0 else {
                throw socketError("Selecting Wi-Fi")
            }
            var local = ipv4(source, port: localPort)
            let result = withUnsafePointer(to: &local) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    Darwin.bind(socketFD, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
            guard result == 0 else { throw socketError("Opening the local port") }
        } catch {
            close(socketFD)
            throw error
        }
        fd = socketFD
        peer = ipv4(destination, port: remotePort)
    }

    deinit { close(fd) }

    func send(_ bytes: [UInt8]) throws {
        var target = peer
        let count = withUnsafePointer(to: &target) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { address in
                bytes.withUnsafeBytes { raw in
                    sendto(fd, raw.baseAddress, raw.count, MSG_DONTWAIT, address,
                           socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
        }
        guard count == bytes.count else { throw socketError("Sending to the Lightning") }
    }

    func receive(until deadline: ContinuousClock.Instant) throws -> [UInt8]? {
        var descriptor = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
        var buffer = [UInt8](repeating: 0, count: 65535)
        while true {
            let remaining = ContinuousClock.now.duration(to: deadline)
            guard remaining > .zero else { return nil }
            let (seconds, attos) = remaining.components
            let ms = seconds * 1000 + attos / 1_000_000_000_000_000 + 1
            let result = poll(&descriptor, 1, Int32(clamping: ms))
            if result == 0 { return nil }
            if result < 0 && errno == EINTR { continue }
            guard result > 0 else { throw socketError("Waiting for the Lightning") }
            var sender = sockaddr_in()
            var size = socklen_t(MemoryLayout<sockaddr_in>.size)
            let count = withUnsafeMutablePointer(to: &sender) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { address in
                    buffer.withUnsafeMutableBytes { raw in
                        recvfrom(fd, raw.baseAddress, raw.count, MSG_DONTWAIT, address, &size)
                    }
                }
            }
            if count < 0 && (errno == EWOULDBLOCK || errno == EINTR) { continue }
            guard count >= 0 else { throw socketError("Receiving from the Lightning") }
            // Some serial-to-UDP bridges reply from a different port.
            if count > 0 && sender.sin_addr.s_addr == peer.sin_addr.s_addr {
                return Array(buffer.prefix(count))
            }
        }
    }
}
