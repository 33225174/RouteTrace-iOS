import Foundation
import Darwin

enum TracerouteEvent: Sendable {
    case resolved(ResolvedTarget)
    case hopStarted(ttl: Int)
    case probeCompleted(ttl: Int, probe: ProbeResult)
    case hopCompleted(ttl: Int, probes: [ProbeResult], destinationReached: Bool)
    case finished(destinationReached: Bool, elapsedSeconds: Double)
}

enum TracerouteError: LocalizedError, Sendable {
    case socketCreationFailed(code: Int32, detail: String)
    case setTTLFailed(ttl: Int, code: Int32, detail: String)
    case invalidAddress(String)

    var errorDescription: String? {
        switch self {
        case .socketCreationFailed(let code, let detail):
            return "创建 ICMP 套接字失败 (errno \(code): \(detail))。请检查网络连接权限。"
        case .setTTLFailed(let ttl, let code, let detail):
            return "设置 TTL=\(ttl) 失败 (errno \(code): \(detail))。"
        case .invalidAddress(let ip):
            return "无效的目标 IP 地址：\(ip)"
        }
    }
}

/// Thread-safe cancellation flag used to interrupt blocking poll/socket loops immediately.
private final class CancellationFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }

    var isCancelled: Bool {
        lock.lock()
        let value = cancelled
        lock.unlock()
        return value
    }
}

/// Real non-privileged iOS ICMP Traceroute engine using Darwin SOCK_DGRAM + IPPROTO_ICMP / IPPROTO_ICMPV6.
/// Works on standard non-jailbroken iOS devices over Wi-Fi and Cellular without root privileges.
final class ICMPTracerouteEngine: Sendable {

    private let workerQueue = DispatchQueue(label: "com.routetrace.icmp.engine", qos: .userInitiated)

    func trace(target rawTarget: String, config: TraceConfig) -> AsyncThrowingStream<TracerouteEvent, Error> {
        AsyncThrowingStream { continuation in
            let flag = CancellationFlag()
            continuation.onTermination = { _ in
                flag.cancel()
            }

            Task {
                let startWallTime = DispatchTime.now().uptimeNanoseconds
                do {
                    let resolved = try await DNSResolver.resolve(target: rawTarget, preference: config.ipVersion)
                    guard !flag.isCancelled else {
                        continuation.finish()
                        return
                    }
                    continuation.yield(.resolved(resolved))

                    workerQueue.async {
                        do {
                            let reached = try self.runSocketTrace(
                                target: resolved,
                                config: config,
                                flag: flag,
                                continuation: continuation
                            )
                            let elapsedSec = Double(DispatchTime.now().uptimeNanoseconds - startWallTime) / 1_000_000_000.0
                            if !flag.isCancelled {
                                continuation.yield(.finished(destinationReached: reached, elapsedSeconds: elapsedSec))
                            }
                            continuation.finish()
                        } catch {
                            if !flag.isCancelled {
                                continuation.finish(throwing: error)
                            } else {
                                continuation.finish()
                            }
                        }
                    }
                } catch {
                    continuation.finish(throwing: error)
                }
            }
        }
    }

    // MARK: - Core Socket Probing Loop

    private func runSocketTrace(
        target: ResolvedTarget,
        config: TraceConfig,
        flag: CancellationFlag,
        continuation: AsyncThrowingStream<TracerouteEvent, Error>.Continuation
    ) throws -> Bool {
        let family = target.isIPv6 ? AF_INET6 : AF_INET
        let proto = target.isIPv6 ? IPPROTO_ICMPV6 : IPPROTO_ICMP

        let fd = socket(family, SOCK_DGRAM, proto)
        guard fd >= 0 else {
            let err = errno
            throw TracerouteError.socketCreationFailed(code: err, detail: String(cString: strerror(err)))
        }
        defer { close(fd) }

        // Prepare destination sockaddr
        var destV4 = sockaddr_in()
        var destV6 = sockaddr_in6()
        if target.isIPv6 {
            destV6.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
            destV6.sin6_family = sa_family_t(AF_INET6)
            destV6.sin6_port = 0
            guard target.ipAddress.withCString({ inet_pton(AF_INET6, $0, &destV6.sin6_addr) }) == 1 else {
                throw TracerouteError.invalidAddress(target.ipAddress)
            }
        } else {
            destV4.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            destV4.sin_family = sa_family_t(AF_INET)
            destV4.sin_port = 0
            guard target.ipAddress.withCString({ inet_pton(AF_INET, $0, &destV4.sin_addr) }) == 1 else {
                throw TracerouteError.invalidAddress(target.ipAddress)
            }
        }

        let sessionID = UInt16.random(in: 1000...60000)
        let sequenceBase = UInt16.random(in: 100...40000)
        var sequenceCounter: UInt16 = 0
        var destinationReached = false
        let maxHops = max(1, min(config.maxHops, 64))
        let probesPerHop = max(1, min(config.probesPerHop, 5))
        let timeoutMs = max(250, Int(config.timeoutSeconds * 1000.0))

        for ttl in 1...maxHops {
            if flag.isCancelled { break }

            // Configure TTL / Hop Limit for this hop
            var hopLimit = Int32(ttl)
            let optResult: Int32
            if target.isIPv6 {
                optResult = setsockopt(fd, IPPROTO_IPV6, IPV6_UNICAST_HOPS, &hopLimit, socklen_t(MemoryLayout<Int32>.size))
            } else {
                optResult = setsockopt(fd, IPPROTO_IP, IP_TTL, &hopLimit, socklen_t(MemoryLayout<Int32>.size))
            }
            guard optResult == 0 else {
                let err = errno
                throw TracerouteError.setTTLFailed(ttl: ttl, code: err, detail: String(cString: strerror(err)))
            }

            continuation.yield(.hopStarted(ttl: ttl))

            var hopProbes: [ProbeResult] = []
            var reachedAtThisTTL = false

            for probeIdx in 0..<probesPerHop {
                if flag.isCancelled { break }

                sequenceCounter &+= 1
                let expectedSeq = sequenceBase &+ sequenceCounter

                let packet: Data = target.isIPv6
                    ? ICMPPacketCodec.buildIPv6EchoRequest(identifier: sessionID, sequence: expectedSeq)
                    : ICMPPacketCodec.buildIPv4EchoRequest(identifier: sessionID, sequence: expectedSeq)

                // Drain any stale queued packets before sending this probe
                drainSocket(fd: fd)

                let sendTimeNs = DispatchTime.now().uptimeNanoseconds
                let sentBytes = sendPacket(
                    fd: fd,
                    packet: packet,
                    isIPv6: target.isIPv6,
                    destV4: &destV4,
                    destV6: &destV6
                )

                let result: ProbeResult
                if sentBytes < 0 {
                    result = ProbeResult(index: probeIdx, responderIP: nil, rttMs: nil, status: .timeout)
                } else {
                    result = waitForReply(
                        fd: fd,
                        isIPv6: target.isIPv6,
                        targetIP: target.ipAddress,
                        expectedSequence: expectedSeq,
                        probeIndex: probeIdx,
                        sendTimeNs: sendTimeNs,
                        timeoutMs: timeoutMs,
                        flag: flag
                    )
                }

                if result.status == .destinationReached {
                    reachedAtThisTTL = true
                }

                hopProbes.append(result)
                continuation.yield(.probeCompleted(ttl: ttl, probe: result))
            }

            if !flag.isCancelled {
                continuation.yield(.hopCompleted(ttl: ttl, probes: hopProbes, destinationReached: reachedAtThisTTL))
            }

            if reachedAtThisTTL {
                destinationReached = true
                break
            }
        }

        return destinationReached
    }

    // MARK: - Low-Level Socket Helpers

    private func sendPacket(
        fd: Int32,
        packet: Data,
        isIPv6: Bool,
        destV4: inout sockaddr_in,
        destV6: inout sockaddr_in6
    ) -> Int {
        packet.withUnsafeBytes { rawBuf in
            guard let baseAddress = rawBuf.baseAddress else { return -1 }
            if isIPv6 {
                return withUnsafePointer(to: &destV6) {
                    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { saPtr in
                        sendto(fd, baseAddress, packet.count, 0, saPtr, socklen_t(MemoryLayout<sockaddr_in6>.size))
                    }
                }
            } else {
                return withUnsafePointer(to: &destV4) {
                    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { saPtr in
                        sendto(fd, baseAddress, packet.count, 0, saPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
                    }
                }
            }
        }
    }

    private func waitForReply(
        fd: Int32,
        isIPv6: Bool,
        targetIP: String,
        expectedSequence: UInt16,
        probeIndex: Int,
        sendTimeNs: UInt64,
        timeoutMs: Int,
        flag: CancellationFlag
    ) -> ProbeResult {
        let deadlineNs = sendTimeNs + UInt64(timeoutMs) * 1_000_000
        var recvBuffer = [UInt8](repeating: 0, count: 1500)

        while !flag.isCancelled {
            let nowNs = DispatchTime.now().uptimeNanoseconds
            if nowNs >= deadlineNs {
                break
            }

            let remainingMs = min(150, max(1, Int((deadlineNs - nowNs) / 1_000_000)))
            var pfd = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            let pollRc = Darwin.poll(&pfd, nfds_t(1), Int32(remainingMs))

            if pollRc < 0 {
                if errno == EINTR { continue }
                break
            }
            if pollRc == 0 {
                continue
            }

            if (pfd.revents & Int16(POLLIN)) != 0 {
                var fromStorage = sockaddr_storage()
                var fromLen = socklen_t(MemoryLayout<sockaddr_storage>.size)

                let bufferCount = recvBuffer.count
                let bytesRead = recvBuffer.withUnsafeMutableBytes { rawBuf in
                    guard let base = rawBuf.baseAddress else { return -1 }
                    return withUnsafeMutablePointer(to: &fromStorage) {
                        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { saPtr in
                            recvfrom(fd, base, bufferCount, MSG_DONTWAIT, saPtr, &fromLen)
                        }
                    }
                }

                if bytesRead <= 0 {
                    if errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR {
                        continue
                    }
                    break
                }

                let recvTimeNs = DispatchTime.now().uptimeNanoseconds
                let rttMs = Double(recvTimeNs - sendTimeNs) / 1_000_000.0
                let responderIP = extractIPAddress(from: fromStorage)
                let frame = Data(recvBuffer[0..<bytesRead])

                let parsed = isIPv6
                    ? ICMPPacketCodec.parseIPv6Response(frame)
                    : ICMPPacketCodec.parseIPv4Response(frame)

                switch parsed {
                case .echoReply(_, let seq):
                    if seq == expectedSequence {
                        return ProbeResult(
                            index: probeIndex,
                            responderIP: responderIP ?? targetIP,
                            rttMs: rttMs,
                            status: .destinationReached
                        )
                    }

                case .timeExceeded(_, let origSeq):
                    if origSeq == expectedSequence {
                        let reachedTarget = responderIP == targetIP
                        return ProbeResult(
                            index: probeIndex,
                            responderIP: responderIP,
                            rttMs: rttMs,
                            status: reachedTarget ? .destinationReached : .replied
                        )
                    }

                case .destinationUnreachable(let code, _, let origSeq):
                    if origSeq == expectedSequence {
                        return ProbeResult(
                            index: probeIndex,
                            responderIP: responderIP,
                            rttMs: rttMs,
                            status: responderIP == targetIP ? .destinationReached : .unreachable(code: code)
                        )
                    }

                case .unrelated:
                    continue
                }
            }
        }

        return ProbeResult(index: probeIndex, responderIP: nil, rttMs: nil, status: .timeout)
    }

    private func drainSocket(fd: Int32) {
        var scratch = [UInt8](repeating: 0, count: 512)
        while true {
            let n = recv(fd, &scratch, scratch.count, MSG_DONTWAIT)
            if n <= 0 { break }
        }
    }

    private func extractIPAddress(from storage: sockaddr_storage) -> String? {
        var mutableStorage = storage
        let family = Int32(mutableStorage.ss_family)

        if family == AF_INET {
            var addr = withUnsafePointer(to: &mutableStorage) {
                $0.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr }
            }
            var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            guard inet_ntop(AF_INET, &addr, &buffer, socklen_t(INET_ADDRSTRLEN)) != nil else { return nil }
            return String(cString: buffer)
        }

        if family == AF_INET6 {
            var addr6 = withUnsafePointer(to: &mutableStorage) {
                $0.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { $0.pointee.sin6_addr }
            }
            var buffer = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
            guard inet_ntop(AF_INET6, &addr6, &buffer, socklen_t(INET6_ADDRSTRLEN)) != nil else { return nil }
            return String(cString: buffer)
        }

        return nil
    }
}
