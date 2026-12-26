import Foundation
import Darwin

struct ResolvedTarget: Sendable, Equatable {
    let originalInput: String
    let ipAddress: String
    let isIPv6: Bool

    var ipFamilyLabel: String {
        isIPv6 ? "IPv6" : "IPv4"
    }
}

enum DNSResolverError: LocalizedError, Sendable {
    case emptyHost
    case resolutionFailed(host: String, detail: String)
    case noMatchingAddressFamily(host: String, preference: IPVersionPreference)

    var errorDescription: String? {
        switch self {
        case .emptyHost:
            return "请输入有效的域名或 IP 地址。"
        case .resolutionFailed(let host, let detail):
            return "无法解析目标主机 \(host)：\(detail)"
        case .noMatchingAddressFamily(let host, let pref):
            return "目标主机 \(host) 没有匹配「\(pref.displayName)」的解析记录。"
        }
    }
}

/// Non-blocking forward & reverse DNS resolver backed by POSIX getaddrinfo/getnameinfo on a background queue.
enum DNSResolver {

    private static let dnsQueue = DispatchQueue(label: "com.routetrace.dns", qos: .userInitiated, attributes: .concurrent)

    /// Cleans user input (strips scheme, paths, ports, whitespace) and resolves it to an IPv4 or IPv6 address.
    static func resolve(target rawInput: String, preference: IPVersionPreference) async throws -> ResolvedTarget {
        let host = sanitizeTargetInput(rawInput)
        guard !host.isEmpty else {
            throw DNSResolverError.emptyHost
        }

        // Fast path if input is already an IP literal
        if CIDRMatcher.parseIPv4(host) != nil {
            if preference == .ipv6Only {
                throw DNSResolverError.noMatchingAddressFamily(host: host, preference: preference)
            }
            return ResolvedTarget(originalInput: host, ipAddress: host, isIPv6: false)
        }

        if CIDRMatcher.parseIPv6(host) != nil {
            if preference == .ipv4Only {
                throw DNSResolverError.noMatchingAddressFamily(host: host, preference: preference)
            }
            return ResolvedTarget(originalInput: host, ipAddress: host, isIPv6: true)
        }

        return try await withCheckedThrowingContinuation { continuation in
            dnsQueue.async {
                var hints = addrinfo()
                hints.ai_socktype = SOCK_DGRAM
                switch preference {
                case .auto:
                    hints.ai_family = AF_UNSPEC
                case .ipv4Only:
                    hints.ai_family = AF_INET
                case .ipv6Only:
                    hints.ai_family = AF_INET6
                }

                var resultPtr: UnsafeMutablePointer<addrinfo>?
                let status = getaddrinfo(host, nil, &hints, &resultPtr)
                guard status == 0, let firstPtr = resultPtr else {
                    let message = String(cString: gai_strerror(status))
                    continuation.resume(throwing: DNSResolverError.resolutionFailed(host: host, detail: message))
                    return
                }
                defer { freeaddrinfo(firstPtr) }

                var ipv4Candidate: String?
                var ipv6Candidate: String?

                var current: UnsafeMutablePointer<addrinfo>? = firstPtr
                while let info = current {
                    let family = info.pointee.ai_family
                    if family == AF_INET, ipv4Candidate == nil, let sa = info.pointee.ai_addr {
                        var addr = sa.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr }
                        var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
                        if inet_ntop(AF_INET, &addr, &buffer, socklen_t(INET_ADDRSTRLEN)) != nil {
                            ipv4Candidate = String(cString: buffer)
                        }
                    } else if family == AF_INET6, ipv6Candidate == nil, let sa = info.pointee.ai_addr {
                        var addr6 = sa.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { $0.pointee.sin6_addr }
                        var buffer = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
                        if inet_ntop(AF_INET6, &addr6, &buffer, socklen_t(INET6_ADDRSTRLEN)) != nil {
                            ipv6Candidate = String(cString: buffer)
                        }
                    }
                    current = info.pointee.ai_next
                }

                switch preference {
                case .auto:
                    if let ip4 = ipv4Candidate {
                        continuation.resume(returning: ResolvedTarget(originalInput: host, ipAddress: ip4, isIPv6: false))
                    } else if let ip6 = ipv6Candidate {
                        continuation.resume(returning: ResolvedTarget(originalInput: host, ipAddress: ip6, isIPv6: true))
                    } else {
                        continuation.resume(throwing: DNSResolverError.noMatchingAddressFamily(host: host, preference: preference))
                    }
                case .ipv4Only:
                    if let ip4 = ipv4Candidate {
                        continuation.resume(returning: ResolvedTarget(originalInput: host, ipAddress: ip4, isIPv6: false))
                    } else {
                        continuation.resume(throwing: DNSResolverError.noMatchingAddressFamily(host: host, preference: preference))
                    }
                case .ipv6Only:
                    if let ip6 = ipv6Candidate {
                        continuation.resume(returning: ResolvedTarget(originalInput: host, ipAddress: ip6, isIPv6: true))
                    } else {
                        continuation.resume(throwing: DNSResolverError.noMatchingAddressFamily(host: host, preference: preference))
                    }
                }
            }
        }
    }

    /// Performs a reverse DNS (PTR) lookup for an IPv4 or IPv6 address. Returns nil if no PTR exists.
    static func reverseLookup(ip: String) async -> String? {
        await withCheckedContinuation { continuation in
            dnsQueue.async {
                var hostBuffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))

                if CIDRMatcher.parseIPv4(ip) != nil {
                    var addr = sockaddr_in()
                    addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
                    addr.sin_family = sa_family_t(AF_INET)
                    _ = ip.withCString { inet_pton(AF_INET, $0, &addr.sin_addr) }

                    let rc = withUnsafePointer(to: &addr) {
                        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { saPtr in
                            getnameinfo(
                                saPtr,
                                socklen_t(MemoryLayout<sockaddr_in>.size),
                                &hostBuffer,
                                socklen_t(hostBuffer.count),
                                nil,
                                0,
                                NI_NAMEREQD
                            )
                        }
                    }
                    if rc == 0 {
                        let name = String(cString: hostBuffer)
                        continuation.resume(returning: name.isEmpty || name == ip ? nil : name)
                    } else {
                        continuation.resume(returning: nil)
                    }
                    return
                }

                if CIDRMatcher.parseIPv6(ip) != nil {
                    var addr6 = sockaddr_in6()
                    addr6.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
                    addr6.sin6_family = sa_family_t(AF_INET6)
                    _ = ip.withCString { inet_pton(AF_INET6, $0, &addr6.sin6_addr) }

                    let rc = withUnsafePointer(to: &addr6) {
                        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { saPtr in
                            getnameinfo(
                                saPtr,
                                socklen_t(MemoryLayout<sockaddr_in6>.size),
                                &hostBuffer,
                                socklen_t(hostBuffer.count),
                                nil,
                                0,
                                NI_NAMEREQD
                            )
                        }
                    }
                    if rc == 0 {
                        let name = String(cString: hostBuffer)
                        continuation.resume(returning: name.isEmpty || name == ip ? nil : name)
                    } else {
                        continuation.resume(returning: nil)
                    }
                    return
                }

                continuation.resume(returning: nil)
            }
        }
    }

    /// Normalizes inputs like "https://www.google.com/search?q=1" or "1.1.1.1:443" into a bare host/IP.
    static func sanitizeTargetInput(_ raw: String) -> String {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }

        if trimmed.contains("://"), let url = URL(string: trimmed), let host = url.host {
            return host
        }

        // Remove path or query if user pasted "example.com/path"
        if let slashIdx = trimmed.firstIndex(of: "/") {
            trimmed = String(trimmed[..<slashIdx])
        }

        // Handle bracketed IPv6 "[2606:4700:4700::1111]:443"
        if trimmed.hasPrefix("["), let closeIdx = trimmed.firstIndex(of: "]") {
            let start = trimmed.index(after: trimmed.startIndex)
            return String(trimmed[start..<closeIdx])
        }

        // If single colon (host:port or ipv4:port), strip port; keep raw IPv6 intact (multiple colons)
        let colonCount = trimmed.filter { $0 == ":" }.count
        if colonCount == 1, let colonIdx = trimmed.firstIndex(of: ":") {
            return String(trimmed[..<colonIdx])
        }

        return trimmed
    }
}
