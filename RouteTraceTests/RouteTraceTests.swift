import XCTest
@testable import RouteTrace

final class RouteTraceTests: XCTestCase {

    // MARK: - CIDRMatcher Tests

    func testIPv4CIDRMatching() {
        XCTAssertTrue(CIDRMatcher.matches(ip: "59.43.130.1", cidr: "59.43.0.0/16"))
        XCTAssertFalse(CIDRMatcher.matches(ip: "59.44.0.1", cidr: "59.43.0.0/16"))
        XCTAssertTrue(CIDRMatcher.matches(ip: "202.97.33.12", cidr: "202.97.0.0/16"))
        XCTAssertTrue(CIDRMatcher.isPrivateLAN("192.168.1.1"))
        XCTAssertTrue(CIDRMatcher.isPrivateLAN("10.0.0.1"))
        XCTAssertTrue(CIDRMatcher.isPrivateLAN("172.16.5.2"))
        XCTAssertTrue(CIDRMatcher.isCarrierGradeNAT("100.64.10.5"))
        XCTAssertTrue(CIDRMatcher.isPublicRoutable("1.1.1.1"))
        XCTAssertFalse(CIDRMatcher.isPublicRoutable("192.168.0.1"))
    }

    func testIPv6CIDRMatching() {
        XCTAssertTrue(CIDRMatcher.matches(ip: "240e:1f:1::1", cidr: "240e::/18"))
        XCTAssertFalse(CIDRMatcher.matches(ip: "2408:8000::1", cidr: "240e::/18"))
        XCTAssertTrue(CIDRMatcher.isLinkLocal("fe80::1"))
        XCTAssertTrue(CIDRMatcher.isLoopback("::1"))
    }

    // MARK: - DNS Input Sanitization Tests

    func testTargetSanitization() {
        XCTAssertEqual(DNSResolver.sanitizeTargetInput("https://github.com/apple/swift"), "github.com")
        XCTAssertEqual(DNSResolver.sanitizeTargetInput("  1.1.1.1:443  "), "1.1.1.1")
        XCTAssertEqual(DNSResolver.sanitizeTargetInput("[2606:4700:4700::1111]:443"), "2606:4700:4700::1111")
        XCTAssertEqual(DNSResolver.sanitizeTargetInput("2606:4700:4700::1111"), "2606:4700:4700::1111")
    }

    // MARK: - ICMP Packet Codec Tests

    func testIPv4EchoRequestChecksumAndParsing() {
        let packet = ICMPPacketCodec.buildIPv4EchoRequest(identifier: 0x1234, sequence: 0x0007, payloadSize: 32)
        XCTAssertEqual(packet.count, 40)
        // RFC 1071 property: checksum over full valid packet equals 0
        XCTAssertEqual(ICMPPacketCodec.internetChecksum([UInt8](packet)), 0)

        // Simulate Darwin SOCK_DGRAM ICMP Time Exceeded response with outer IPv4 (20B) + ICMP (8B) + inner IPv4 (20B) + original Echo (8B)
        var frame = [UInt8](repeating: 0, count: 56)
        frame[0] = 0x45 // Outer IPv4, IHL = 20
        frame[20] = 11  // ICMP Time Exceeded
        frame[21] = 0
        frame[28] = 0x45 // Inner IPv4, IHL = 20
        frame[48] = 8    // Original Echo Request
        frame[52] = 0x12 // Orig ID high
        frame[53] = 0x34 // Orig ID low
        frame[54] = 0x00 // Orig Seq high
        frame[55] = 0x07 // Orig Seq low

        let parsed = ICMPPacketCodec.parseIPv4Response(Data(frame))
        XCTAssertEqual(parsed, .timeExceeded(originalIdentifier: 0x1234, originalSequence: 0x0007))
    }

    func testIPv6TimeExceededParsing() {
        // ICMPv6 Time Exceeded (8B) + Inner IPv6 Header (40B) + Original ICMPv6 Echo Request (8B)
        var frame = [UInt8](repeating: 0, count: 56)
        frame[0] = 3    // ICMPv6 Time Exceeded
        frame[8] = 0x60 // Inner IPv6 version 6
        frame[48] = 128 // Original ICMPv6 Echo Request
        frame[52] = 0xAB
        frame[53] = 0xCD
        frame[54] = 0x00
        frame[55] = 0x2A

        let parsed = ICMPPacketCodec.parseIPv6Response(Data(frame))
        XCTAssertEqual(parsed, .timeExceeded(originalIdentifier: 0xABCD, originalSequence: 0x002A))
    }

    // MARK: - Route Line Annotation & Path Refinement Tests

    func testEveryHopAlwaysReceivesAnnotation() {
        let lanTag = RouteLineAnnotator.annotateHop(ip: "192.168.1.1", metadata: nil)
        XCTAssertEqual(lanTag.category, .privateNetwork)

        let timeoutTag = RouteLineAnnotator.annotateHop(ip: nil, metadata: nil)
        XCTAssertEqual(timeoutTag.category, .timeout)

        let cn2Tag = RouteLineAnnotator.annotateHop(ip: "59.43.80.22", metadata: nil)
        XCTAssertEqual(cn2Tag.category, .chinaTelecomPremium)
        XCTAssertTrue(cn2Tag.isPremium)

        let hkixTag = RouteLineAnnotator.annotateHop(ip: "123.255.90.10", metadata: nil)
        XCTAssertEqual(hkixTag.category, .ixp)

        let unknownPublicTag = RouteLineAnnotator.annotateHop(ip: "198.51.100.99", metadata: nil)
        XCTAssertEqual(unknownPublicTag.category, .publicTransit)
        XCTAssertFalse(unknownPublicTag.label.isEmpty)
    }

    func testCustomRuleTakesHighestPriority() {
        let customRule = CustomLineRule(
            name: "公司香港 IPLC 专线",
            shortLabel: "香港 IPLC",
            matchType: .cidr,
            pattern: "59.43.80.0/24",
            category: .chinaTelecomPremium,
            isPremium: true
        )
        let tag = RouteLineAnnotator.annotateHop(ip: "59.43.80.22", metadata: nil, customRules: [customRule])
        XCTAssertEqual(tag.label, "公司香港 IPLC 专线")
    }

    func testCN2GIAvsCN2GTPathRefinement() {
        // Pure CN2 path (no 202.97) -> CN2 GIA
        let giaHops = [
            makeHop(ttl: 1, ip: "192.168.1.1", rtt: 1.2),
            makeHop(ttl: 2, ip: "59.43.80.10", rtt: 18.5),
            makeHop(ttl: 3, ip: "59.43.246.2", rtt: 35.1),
            makeHop(ttl: 4, ip: "1.1.1.1", rtt: 38.0, isDest: true)
        ]
        let refinedGIA = RouteLineAnnotator.refinePathAnnotations(giaHops)
        XCTAssertEqual(refinedGIA[1].lineTag.shortLabel, "CN2 GIA")
        let summaryGIA = RouteLineAnnotator.summarizePath(hops: refinedGIA, destinationReached: true)
        XCTAssertEqual(summaryGIA.headline, "电信 CN2 GIA 精品线路")
        XCTAssertEqual(summaryGIA.qualityTier, .premium)

        // Mixed 202.97 -> 59.43 path -> CN2 GT
        let gtHops = [
            makeHop(ttl: 1, ip: "192.168.1.1", rtt: 1.2),
            makeHop(ttl: 2, ip: "202.97.50.1", rtt: 15.0),
            makeHop(ttl: 3, ip: "59.43.246.2", rtt: 45.0),
            makeHop(ttl: 4, ip: "1.1.1.1", rtt: 48.0, isDest: true)
        ]
        let refinedGT = RouteLineAnnotator.refinePathAnnotations(gtHops)
        XCTAssertEqual(refinedGT[2].lineTag.shortLabel, "CN2 GT")
        let summaryGT = RouteLineAnnotator.summarizePath(hops: refinedGT, destinationReached: true)
        XCTAssertEqual(summaryGT.headline, "电信 CN2 GT 混合线路")
    }

    // MARK: - Report Export Tests

    func testPlainTextAndMarkdownReportContainAllAnnotations() {
        let hops = RouteLineAnnotator.refinePathAnnotations([
            makeHop(ttl: 1, ip: "192.168.1.1", rtt: 1.0),
            makeHop(ttl: 2, ip: "59.43.80.10", rtt: 19.2),
            makeHop(ttl: 3, ip: "1.1.1.1", rtt: 32.5, isDest: true)
        ])
        let summary = RouteLineAnnotator.summarizePath(hops: hops, destinationReached: true)
        let record = TraceRecord(
            id: UUID(),
            createdAt: Date(),
            targetInput: "1.1.1.1",
            resolvedIP: "1.1.1.1",
            ipFamily: "IPv4",
            config: .default,
            hops: hops,
            summary: summary,
            durationSeconds: 2.1
        )

        let plain = ReportExporter.formatPlainText(record)
        XCTAssertTrue(plain.contains("电信 CN2 GIA"))
        XCTAssertTrue(plain.contains("Cloudflare Anycast"))

        let md = ReportExporter.formatMarkdown(record)
        XCTAssertTrue(md.contains("| 跳数 | IP 地址 | 线路标注 |"))
        XCTAssertTrue(md.contains("电信 CN2 GIA"))
    }

    // MARK: - Helper

    private func makeHop(ttl: Int, ip: String, rtt: Double, isDest: Bool = false) -> TraceHop {
        let meta = RouteLineAnnotator.localHintMetadata(for: ip)
        let tag = RouteLineAnnotator.annotateHop(ip: ip, metadata: meta)
        return TraceHop(
            ttl: ttl,
            probes: [ProbeResult(index: 0, responderIP: ip, rttMs: rtt, status: isDest ? .destinationReached : .replied)],
            primaryIP: ip,
            alternateIPs: [],
            metadata: meta,
            lineTag: tag,
            isDestination: isDest,
            isEnriching: false
        )
    }
}
