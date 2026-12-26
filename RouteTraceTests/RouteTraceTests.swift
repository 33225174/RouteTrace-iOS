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

    func testAS58807OverridesSharedCMICIDRAndMatchesIPv6CMIN2() {
        let liveCMIN2Meta = IPMetadata(
            ip: "223.120.161.6",
            asn: 58807,
            asOrg: "China Mobile International Limited",
            isp: "China Mobile",
            country: "United States",
            countryCode: "US",
            region: "District of Columbia",
            city: "Washington",
            rdns: nil,
            source: .ipWhoIs,
            fetchedAt: Date()
        )
        let tagLive = RouteLineAnnotator.annotateHop(ip: "223.120.161.6", metadata: liveCMIN2Meta)
        XCTAssertEqual(tagLive.shortLabel, "移动 CMIN2")
        XCTAssertTrue(tagLive.isPremium)

        let offlineTag = RouteLineAnnotator.annotateHop(ip: "223.120.161.6", metadata: nil)
        XCTAssertEqual(offlineTag.shortLabel, "移动 CMI")

        let v6Tag = RouteLineAnnotator.annotateHop(ip: "2402:4f00:f002:2::1", metadata: nil)
        XCTAssertEqual(v6Tag.shortLabel, "移动 CMIN2")
    }

    func testMidPathULANotLabeledAsLocalLANAndFullIPv6ExportNotTruncated() {
        let publicOrigin = makeHop(ttl: 1, ip: "2409:8a00:1234:5::1", rtt: 2.1)
        let hiddenHop = TraceHop(
            ttl: 4,
            probes: [
                ProbeResult(index: 0, responderIP: nil, rttMs: nil, status: .timeout),
                ProbeResult(index: 1, responderIP: nil, rttMs: nil, status: .timeout),
                ProbeResult(index: 2, responderIP: nil, rttMs: nil, status: .timeout)
            ],
            primaryIP: nil,
            alternateIPs: [],
            metadata: nil,
            lineTag: .timeout,
            isDestination: false,
            isEnriching: false
        )
        let cmin2Meta = IPMetadata(
            ip: "2402:4f00:f002:2::1",
            asn: 58807,
            asOrg: "China Mobile CMIN2",
            isp: "China Mobile",
            country: "United States",
            countryCode: "US",
            region: "District of Columbia",
            city: "Washington",
            rdns: nil,
            source: .ipWhoIs,
            fetchedAt: Date()
        )
        let cmin2Hop = TraceHop(
            ttl: 11,
            probes: [
                ProbeResult(index: 0, responderIP: "2402:4f00:f002:2::1", rttMs: 150.1, status: .replied),
                ProbeResult(index: 1, responderIP: "2402:4f00:f002:2::1", rttMs: 149.9, status: .replied),
                ProbeResult(index: 2, responderIP: "2402:4f00:f002:2::1", rttMs: 149.9, status: .replied)
            ],
            primaryIP: "2402:4f00:f002:2::1",
            alternateIPs: [],
            metadata: cmin2Meta,
            lineTag: RouteLineAnnotator.annotateHop(ip: "2402:4f00:f002:2::1", metadata: cmin2Meta),
            isDestination: false,
            isEnriching: false
        )
        let ulaMeta = IPMetadata(
            ip: "fd00:db8:91c6::3",
            asn: nil,
            asOrg: nil,
            isp: "本地局域网",
            country: "本地网络",
            countryCode: nil,
            region: nil,
            city: nil,
            rdns: nil,
            source: .localRule,
            fetchedAt: Date()
        )
        let ulaHop = TraceHop(
            ttl: 14,
            probes: [
                ProbeResult(index: 0, responderIP: "fd00:db8:91c6::3", rttMs: 193.3, status: .replied)
            ],
            primaryIP: "fd00:db8:91c6::3",
            alternateIPs: [],
            metadata: ulaMeta,
            lineTag: RouteLineAnnotator.annotateHop(ip: "fd00:db8:91c6::3", metadata: ulaMeta),
            isDestination: false,
            isEnriching: false
        )
        let destMeta = IPMetadata(
            ip: "2001:db8:fc:2a3::2",
            asn: 64500,
            asOrg: "Example LA Transit",
            isp: "Example LA Transit",
            country: "United States",
            countryCode: "US",
            region: "California",
            city: "Los Angeles",
            rdns: nil,
            source: .ipWhoIs,
            fetchedAt: Date()
        )
        let destHop = TraceHop(
            ttl: 16,
            probes: [
                ProbeResult(index: 0, responderIP: "2001:db8:fc:2a3::2", rttMs: 148.5, status: .destinationReached),
                ProbeResult(index: 1, responderIP: "2001:db8:fc:2a3::2", rttMs: 148.0, status: .destinationReached),
                ProbeResult(index: 2, responderIP: "2001:db8:fc:2a3::2", rttMs: 147.9, status: .destinationReached)
            ],
            primaryIP: "2001:db8:fc:2a3::2",
            alternateIPs: [],
            metadata: destMeta,
            lineTag: RouteLineAnnotator.annotateHop(ip: "2001:db8:fc:2a3::2", metadata: destMeta),
            isDestination: true,
            isEnriching: false
        )

        let refined = RouteLineAnnotator.refinePathAnnotations([publicOrigin, hiddenHop, cmin2Hop, ulaHop, destHop])
        XCTAssertEqual(refined[3].lineTag.shortLabel, "内网互联")
        XCTAssertEqual(refined[3].formattedLocation, "骨干/机房内网")
        XCTAssertTrue(refined[2].formattedLocation.contains("美国西岸"))

        let summary = RouteLineAnnotator.summarizePath(hops: refined, destinationReached: true)
        XCTAssertEqual(summary.headline, "移动 CMIN2 精品线路")
        XCTAssertFalse(summary.carrierChain.contains("局域网"))
        XCTAssertEqual(summary.destinationLossPercent, 0)
        XCTAssertEqual(summary.effectiveLossPercent, 0)
        XCTAssertEqual(summary.hiddenHopCount, 1)

        let record = TraceRecord(
            id: UUID(),
            createdAt: Date(),
            targetInput: "2001:db8:fc:2a3::2",
            resolvedIP: "2001:db8:fc:2a3::2",
            ipFamily: "IPv6",
            config: .default,
            hops: refined,
            summary: summary,
            durationSeconds: 3.2
        )
        let plain = ReportExporter.formatPlainText(record)
        XCTAssertTrue(plain.contains("2001:db8:fc:2a3::2"))
        XCTAssertTrue(plain.contains("终点丢包: 0%"))
        XCTAssertFalse(plain.contains("平均丢包:"))
    }

    func testTerminalLatencyJumpAndRateLimitingDiagnostics() {
        let rateLimitedHop = TraceHop(
            ttl: 3,
            probes: [
                ProbeResult(index: 0, responderIP: "198.51.100.157", rttMs: 5.2, status: .replied),
                ProbeResult(index: 1, responderIP: nil, rttMs: nil, status: .timeout),
                ProbeResult(index: 2, responderIP: "198.51.100.157", rttMs: 24.6, status: .replied)
            ],
            primaryIP: "198.51.100.157",
            alternateIPs: [],
            metadata: IPMetadata(
                ip: "198.51.100.157", asn: 56045, asOrg: "China Mobile", isp: "China Mobile",
                country: "China", countryCode: "CN", region: "Jiangxi", city: "Nanchang",
                rdns: nil, source: .ipWhoIs, fetchedAt: Date()
            ),
            lineTag: RouteLineAnnotator.annotateHop(ip: "198.51.100.157", metadata: nil),
            isDestination: false,
            isEnriching: false
        )
        let cmin2Meta = IPMetadata(
            ip: "223.120.200.46", asn: 58807, asOrg: "CMI", isp: "CMI",
            country: "United States", countryCode: "US", region: "District of Columbia", city: "Washington",
            rdns: nil, source: .ipWhoIs, fetchedAt: Date()
        )
        let cmin2Hop = TraceHop(
            ttl: 12,
            probes: [ProbeResult(index: 0, responderIP: "223.120.200.46", rttMs: 150.3, status: .replied)],
            primaryIP: "223.120.200.46",
            alternateIPs: [],
            metadata: cmin2Meta,
            lineTag: RouteLineAnnotator.annotateHop(ip: "223.120.200.46", metadata: cmin2Meta),
            isDestination: false,
            isEnriching: false
        )
        let destMeta = IPMetadata(
            ip: "203.0.113.223", asn: 64500, asOrg: "Example LA Transit", isp: "Example LA Transit",
            country: "United States", countryCode: "US", region: "California", city: "Los Angeles",
            rdns: nil, source: .ipWhoIs, fetchedAt: Date()
        )
        let destHop = TraceHop(
            ttl: 15,
            probes: [
                ProbeResult(index: 0, responderIP: "203.0.113.223", rttMs: 205.7, status: .destinationReached),
                ProbeResult(index: 1, responderIP: "203.0.113.223", rttMs: 203.6, status: .destinationReached),
                ProbeResult(index: 2, responderIP: "203.0.113.223", rttMs: 205.1, status: .destinationReached)
            ],
            primaryIP: "203.0.113.223",
            alternateIPs: [],
            metadata: destMeta,
            lineTag: RouteLineAnnotator.annotateHop(ip: "203.0.113.223", metadata: destMeta),
            isDestination: true,
            isEnriching: false
        )

        let refined = RouteLineAnnotator.refinePathAnnotations([rateLimitedHop, cmin2Hop, destHop])
        XCTAssertEqual(refined[0].isRateLimitedHint, true)

        let summary = RouteLineAnnotator.summarizePath(hops: refined, destinationReached: true)
        XCTAssertEqual(summary.effectiveLossPercent, 0)
        XCTAssertTrue(summary.diagnosticNotes.contains { $0.contains("末端交接延迟突增") })
        XCTAssertTrue(summary.diagnosticNotes.contains { $0.contains("ICMP 限速") })
    }

    func testBackwardCompatibleSummaryDecoding() throws {
        let legacyJSON = """
        {
          "headline": "移动 CMI 国际优化线路",
          "subtitle": "legacy",
          "carrierChain": ["移动"],
          "qualityTier": "premium",
          "totalHops": 15,
          "respondedHops": 13,
          "destinationReached": true,
          "finalRTTMs": 148.1,
          "averageLossPercent": 15.0
        }
        """.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(RoutePathSummary.self, from: legacyJSON)
        XCTAssertEqual(decoded.headline, "移动 CMI 国际优化线路")
        XCTAssertNil(decoded.destinationLossPercent)
        XCTAssertEqual(decoded.hiddenHopCount, 0)
        XCTAssertTrue(decoded.diagnosticNotes.isEmpty)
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
