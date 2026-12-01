import Foundation
import Network

/// Watches whether this iPhone is on the tailnet. The app never holds Tailscale keys: it rides on the
/// Tailscale app's VPN and only checks for a 100.64.0.0/10 address on a tunnel interface.
@MainActor
final class Tailnet: ObservableObject {
    @Published private(set) var address: String?
    @Published private(set) var online = true

    private let monitor = NWPathMonitor()

    init() {
        address = Tailnet.currentAddress()
        monitor.pathUpdateHandler = { [weak self] path in
            let up = path.status == .satisfied
            Task { @MainActor in
                self?.online = up
                self?.address = Tailnet.currentAddress()
            }
        }
        monitor.start(queue: DispatchQueue(label: "omb.tailnet"))
    }

    deinit { monitor.cancel() }

    var connected: Bool { address != nil }

    func recheck() { address = Tailnet.currentAddress() }

    nonisolated static func currentAddress() -> String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }
        for ptr in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let entry = ptr.pointee
            guard (entry.ifa_flags & UInt32(IFF_UP)) != 0,
                  let sa = entry.ifa_addr, sa.pointee.sa_family == UInt8(AF_INET) else { continue }
            var addr = sa.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr }
            let host = UInt32(bigEndian: addr.s_addr)
            guard host & 0xFFC0_0000 == 0x6440_0000 else { continue }   // 100.64.0.0/10 (CGNAT, Tailscale)
            var buf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            inet_ntop(AF_INET, &addr, &buf, socklen_t(INET_ADDRSTRLEN))
            return String(cString: buf)
        }
        return nil
    }

    /// True for hosts that only resolve/route inside the tailnet.
    nonisolated static func isTailnetHost(_ host: String) -> Bool {
        let h = host.lowercased()
        if h.hasSuffix(".ts.net") { return true }
        let parts = h.split(separator: ".").compactMap { UInt32($0) }
        guard parts.count == 4, parts.allSatisfy({ $0 < 256 }) else { return false }
        let v = (parts[0] << 24) | (parts[1] << 16) | (parts[2] << 8) | parts[3]
        return v & 0xFFC0_0000 == 0x6440_0000
    }
}
