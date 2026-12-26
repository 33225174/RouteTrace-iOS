import Foundation
import Darwin

/// High-performance IPv4 & IPv6 address parser and CIDR prefix matcher.
enum CIDRMatcher {

    // MARK: - IPv4 Helpers

    /// Parses an IPv4 dotted-quad string into a host-order UInt32.
    static func parseIPv4(_ ip: String) -> UInt32? {
        var addr = in_addr()
        let result = ip.withCString { inet_pton(AF_INET, $0, &addr) }
        guard result == 1 else { return nil }
        return UInt32(bigEndian: addr.s_addr)
    }

    /// Parses an IPv6 string into a pair of host-order UInt64 (high, low).
    static func parseIPv6(_ ip: String) -> (high: UInt64, low: UInt64)? {
        var addr = in6_addr()
        let result = ip.withCString { inet_pton(AF_INET6, $0, &addr) }
        guard result == 1 else { return nil }

        return withUnsafeBytes(of: &addr) { raw in
            var hi: UInt64 = 0
            var lo: UInt64 = 0
            for i in 0..<8 {
                hi = (hi << 8) | UInt64(raw[i])
            }
            for i in 8..<16 {
                lo = (lo << 8) | UInt64(raw[i])
            }
            return (hi, lo)
        }
    }

    /// Checks whether an IPv4 or IPv6 address belongs to a CIDR block (e.g. "59.43.0.0/16" or "240e::/18").
    static func matches(ip: String, cidr: String) -> Bool {
        let parts = cidr.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "/")
        guard parts.count == 2, let prefixLen = Int(parts[1]) else {
            return ip.trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare(
                cidr.trimmingCharacters(in: .whitespacesAndNewlines)
            ) == .orderedSame
        }

        let networkStr = String(parts[0])

        // Try IPv4 first
        if let ipVal = parseIPv4(ip), let netVal = parseIPv4(networkStr) {
            guard (0...32).contains(prefixLen) else { return false }
            if prefixLen == 0 { return true }
            let mask: UInt32 = ~UInt32(0) << UInt32(32 - prefixLen)
            return (ipVal & mask) == (netVal & mask)
        }

        // Try IPv6
        if let ip6 = parseIPv6(ip), let net6 = parseIPv6(networkStr) {
            guard (0...128).contains(prefixLen) else { return false }
            if prefixLen == 0 { return true }
            if prefixLen <= 64 {
                let mask: UInt64 = ~UInt64(0) << UInt64(64 - prefixLen)
                return (ip6.high & mask) == (net6.high & mask)
            } else {
                let lowBits = prefixLen - 64
                let lowMask: UInt64 = ~UInt64(0) << UInt64(64 - lowBits)
                return ip6.high == net6.high && (ip6.low & lowMask) == (net6.low & lowMask)
            }
        }

        return false
    }

    // MARK: - Special / Private Address Classification

    static func isPrivateLAN(_ ip: String) -> Bool {
        let privateBlocks = [
            "10.0.0.0/8",
            "172.16.0.0/12",
            "192.168.0.0/16",
            "fc00::/7"
        ]
        return privateBlocks.contains { matches(ip: ip, cidr: $0) }
    }

    static func isCarrierGradeNAT(_ ip: String) -> Bool {
        matches(ip: ip, cidr: "100.64.0.0/10")
    }

    static func isLoopback(_ ip: String) -> Bool {
        matches(ip: ip, cidr: "127.0.0.0/8") || matches(ip: ip, cidr: "::1/128")
    }

    static func isLinkLocal(_ ip: String) -> Bool {
        matches(ip: ip, cidr: "169.254.0.0/16") || matches(ip: ip, cidr: "fe80::/10")
    }

    static func isPublicRoutable(_ ip: String) -> Bool {
        !isPrivateLAN(ip) && !isCarrierGradeNAT(ip) && !isLoopback(ip) && !isLinkLocal(ip)
    }

    static func isValidIP(_ value: String) -> Bool {
        parseIPv4(value) != nil || parseIPv6(value) != nil
    }
}
