import Foundation

/// Multi-layered route line annotation & whole-path summary engine.
/// Guarantees that every hop receives a clear, color-coded line label.
enum RouteLineAnnotator {

    // MARK: - Per-Hop Annotation

    static func annotateHop(
        ip: String?,
        metadata: IPMetadata?,
        customRules: [CustomLineRule] = []
    ) -> RouteLineTag {
        guard let ip, !ip.isEmpty else {
            return .timeout
        }

        // 1. User-defined custom rules take highest priority
        if let customTag = matchCustomRules(ip: ip, metadata: metadata, rules: customRules) {
            return customTag
        }

        // 2. Non-routable / Special address ranges
        if CIDRMatcher.isLoopback(ip) {
            return RouteLineTag(
                label: "本机回环地址",
                shortLabel: "Loopback",
                category: .privateNetwork,
                detail: "设备本地回环接口 (127.0.0.0/8 或 ::1)",
                matchReason: "RFC 1122 回环段",
                isPremium: false
            )
        }
        if CIDRMatcher.isLinkLocal(ip) {
            return RouteLineTag(
                label: "本地链路地址",
                shortLabel: "Link-Local",
                category: .privateNetwork,
                detail: "链路本地自动配置地址 (169.254.0.0/16 或 fe80::/10)",
                matchReason: "RFC 3927 / RFC 4291 本地链路",
                isPremium: false
            )
        }
        if CIDRMatcher.isPrivateLAN(ip) {
            return RouteLineTag(
                label: "局域网 / 内网网关",
                shortLabel: "局域网",
                category: .privateNetwork,
                detail: "私有局域网路由器、光猫或企业内网跳点 (RFC 1918 / ULA)",
                matchReason: "RFC 1918 私有内网段",
                isPremium: false
            )
        }
        if CIDRMatcher.isCarrierGradeNAT(ip) {
            return RouteLineTag(
                label: "运营商 CGNAT 内网",
                shortLabel: "CGNAT",
                category: .privateNetwork,
                detail: "运营商级 NAT 共享接入地址空间 (100.64.0.0/10)，常见于家宽与 4G/5G 蜂窝网",
                matchReason: "RFC 6598 CGNAT 网段",
                isPremium: false
            )
        }

        // 3. Built-in high-precision CIDR backbone / IXP rules
        //    Note: When online BGP lookup provides an authoritative carrier ASN that differs from
        //    a shared CIDR's impliedASN (e.g., 223.120.0.0/15 shared by AS58453 CMI and AS58807 CMIN2,
        //    or 2409:8000::/20 shared by AS9808 and provincial AS56045), prefer the authoritative ASN rule.
        for rule in BuiltInLineRules.cidrRules {
            if case .cidr(let prefix) = rule.matcher, CIDRMatcher.matches(ip: ip, cidr: prefix) {
                if let liveASN = metadata?.asn,
                   metadata?.source != .localRule,
                   let impliedASN = rule.impliedASN,
                   liveASN != impliedASN,
                   let asnRule = BuiltInLineRules.asnLookup[liveASN] {
                    return RouteLineTag(
                        label: asnRule.label,
                        shortLabel: asnRule.shortLabel,
                        category: asnRule.category,
                        detail: asnRule.detail,
                        matchReason: "命中实时 BGP ASN (AS\(liveASN) · 覆盖共享网段 \(prefix))",
                        isPremium: asnRule.isPremium
                    )
                }

                let asnNote = metadata?.formattedASN ?? rule.impliedASN.map { "AS\($0)" }
                let reason = asnNote != nil
                    ? "命中骨干网 CIDR \(prefix) · \(asnNote!)"
                    : "命中骨干网 CIDR \(prefix)"
                return RouteLineTag(
                    label: rule.label,
                    shortLabel: rule.shortLabel,
                    category: rule.category,
                    detail: rule.detail,
                    matchReason: reason,
                    isPremium: rule.isPremium
                )
            }
        }

        // 4. Built-in ASN carrier / Tier-1 / Cloud rules
        if let asn = metadata?.asn, let rule = BuiltInLineRules.asnLookup[asn] {
            return RouteLineTag(
                label: rule.label,
                shortLabel: rule.shortLabel,
                category: rule.category,
                detail: rule.detail,
                matchReason: "命中运营商 ASN 规则 (AS\(asn))",
                isPremium: rule.isPremium
            )
        }

        // 5. Built-in rDNS hostname heuristic rules
        if let rdns = metadata?.rdns?.lowercased(), !rdns.isEmpty {
            for rule in BuiltInLineRules.rdnsRules {
                if case .rdnsContains(let keyword) = rule.matcher, rdns.contains(keyword) {
                    return RouteLineTag(
                        label: rule.label,
                        shortLabel: rule.shortLabel,
                        category: rule.category,
                        detail: rule.detail,
                        matchReason: "命中 rDNS 域名特征 (\(keyword))",
                        isPremium: rule.isPremium
                    )
                }
            }
        }

        // 6. Online ISP / AS Org semantic keyword matching + dynamic labeling
        if let orgTag = synthesizeFromMetadata(metadata) {
            return orgTag
        }

        // 7. Guaranteed fallback: extract rDNS domain suffix or assign generic public transit label
        if let rdns = metadata?.rdns, let domain = extractRootDomain(from: rdns) {
            return RouteLineTag(
                label: "公网节点 · \(domain)",
                shortLabel: domain,
                category: .publicTransit,
                detail: "通过反向解析域名标注的公网路由节点",
                matchReason: "rDNS 域名提取 (\(rdns))",
                isPremium: false
            )
        }

        return RouteLineTag(
            label: "公网路由节点",
            shortLabel: "公网路由",
            category: .publicTransit,
            detail: "未命中特定骨干网规则的公网路由器（可开启在线查询或在规则库中添加自定义规则）",
            matchReason: "公网 IPv4/IPv6 默认兜底标注",
            isPremium: false
        )
    }

    // MARK: - Local Immediate Metadata Hint (Before Online Lookup Completes)

    static func localHintMetadata(for ip: String, rdns: String? = nil) -> IPMetadata? {
        for rule in BuiltInLineRules.cidrRules {
            if case .cidr(let prefix) = rule.matcher, CIDRMatcher.matches(ip: ip, cidr: prefix) {
                return IPMetadata(
                    ip: ip,
                    asn: rule.impliedASN,
                    asOrg: rule.impliedOrg,
                    isp: rule.impliedOrg,
                    country: nil,
                    countryCode: nil,
                    region: nil,
                    city: nil,
                    rdns: rdns,
                    source: .localRule,
                    fetchedAt: Date()
                )
            }
        }
        if let rdns, !rdns.isEmpty {
            return IPMetadata(
                ip: ip,
                asn: nil,
                asOrg: nil,
                isp: nil,
                country: nil,
                countryCode: nil,
                region: nil,
                city: nil,
                rdns: rdns,
                source: .localRule,
                fetchedAt: Date()
            )
        }
        return nil
    }

    // MARK: - Cross-Hop Path Refinement (Private/ULA, CN2 GIA vs GT, ICMP Rate-Limit, GeoIP Calibration)

    private static let internationalBackboneASNs: Set<Int> = [58807, 58453, 4809, 9929, 10099, 23764]

    /// Refines per-hop labels using full-path context:
    /// 1. Reclassifies mid-path / high-latency RFC1918 & IPv6 ULA hops as backbone/DC internal interconnects instead of local LAN.
    /// 2. Distinguishes China Telecom CN2 GIA vs CN2 GT.
    /// 3. Marks intermediate partial-* hops as ICMP rate-limiting when subsequent hops have 0% loss.
    /// 4. Applies RTT-physics GeoIP sanity calibration for notoriously mislocated international carrier backbone IPs.
    static func refinePathAnnotations(_ hops: [TraceHop]) -> [TraceHop] {
        guard !hops.isEmpty else { return hops }

        let hasCN2 = hops.contains { hop in
            if let ip = hop.primaryIP, CIDRMatcher.matches(ip: ip, cidr: "59.43.0.0/16") { return true }
            return hop.metadata?.asn == 4809
        }
        let has163Backbone = hops.contains { hop in
            if let ip = hop.primaryIP, CIDRMatcher.matches(ip: ip, cidr: "202.97.0.0/16") { return true }
            return false
        }

        let hasChinaOrigin = hops.contains { hop in
            guard hop.ttl <= 9, let rtt = hop.avgRTTMs, rtt < 55.0 else { return false }
            if hop.metadata?.countryCode?.uppercased() == "CN" { return true }
            if hop.metadata?.country?.lowercased() == "china" { return true }
            switch hop.lineTag.category {
            case .chinaTelecomBackbone, .chinaTelecomPremium,
                 .chinaUnicomBackbone, .chinaUnicomPremium,
                 .chinaMobileBackbone, .chinaMobilePremium, .eduAndGov:
                return true
            default:
                return false
            }
        }

        let hasUSWestTarget = hops.contains { hop in
            guard let rtt = hop.avgRTTMs, rtt <= 235.0 else { return false }
            let loc = [hop.metadata?.region, hop.metadata?.city]
                .compactMap { $0?.lowercased() }
                .joined(separator: " ")
            return loc.contains("california") || loc.contains("los angeles")
                || loc.contains("san jose") || loc.contains("seattle")
                || loc.contains("oregon") || loc.contains("fremont")
        }

        var result = hops
        var seenPublicHop = false

        for idx in result.indices {
            var updated = result[idx]

            // Pass 1: Reclassify mid-path / high-latency private or ULA hops
            if let ip = updated.primaryIP {
                if CIDRMatcher.isPublicRoutable(ip) {
                    seenPublicHop = true
                } else if (CIDRMatcher.isPrivateLAN(ip) || CIDRMatcher.isCarrierGradeNAT(ip))
                            && (seenPublicHop || (updated.ttl > 3 && (updated.avgRTTMs ?? 0) >= 20.0)) {
                    updated.lineTag = RouteLineTag(
                        label: "骨干 / 机房内网互联",
                        shortLabel: "内网互联",
                        category: .publicTransit,
                        detail: "位于公网路径中后段的私有或 IPv6 ULA 地址（如运营商 MPLS 或机房内部互联接口），并非本地局域网",
                        matchReason: "路径上下文判定 (第 \(updated.ttl) 跳 · 跨公网后内网互联)",
                        isPremium: false
                    )
                    if updated.metadata != nil {
                        updated.metadata?.country = "骨干/机房内网"
                        updated.metadata?.region = nil
                        updated.metadata?.city = nil
                        updated.metadata?.isp = "骨干/机房内网互联"
                    }
                }
            }

            // Pass 2: CN2 GIA vs CN2 GT refinement
            if hasCN2 {
                let isCN2Hop = (updated.primaryIP.map { CIDRMatcher.matches(ip: $0, cidr: "59.43.0.0/16") } ?? false)
                    || updated.metadata?.asn == 4809
                if isCN2Hop {
                    if has163Backbone {
                        updated.lineTag = RouteLineTag(
                            label: "电信 CN2 GT",
                            shortLabel: "CN2 GT",
                            category: .chinaTelecomPremium,
                            detail: "省级出口经 163 (202.97) 后接入 CN2 (59.43) 国际骨干，属半程 CN2 GT 线路",
                            matchReason: "路径上下文综合判定 (202.97 → 59.43)",
                            isPremium: true
                        )
                    } else {
                        updated.lineTag = RouteLineTag(
                            label: "电信 CN2 GIA",
                            shortLabel: "CN2 GIA",
                            category: .chinaTelecomPremium,
                            detail: "全程直入 59.43 / AS4809 骨干网且未经过 202.97 拥堵出口，属高端 CN2 GIA 精品线路",
                            matchReason: "路径上下文综合判定 (全程 59.43 / AS4809)",
                            isPremium: true
                        )
                    }
                }
            }

            // Pass 3: Detect intermediate ICMP rate-limiting vs real packet loss
            if !updated.isDestination && !updated.isAllTimeout && updated.packetLossPercent > 0 {
                let laterHasZeroLoss = result[(idx + 1)...].contains { later in
                    !later.isAllTimeout && later.packetLossPercent == 0
                }
                updated.isRateLimitedHint = laterHasZeroLoss
            } else {
                updated.isRateLimitedHint = false
            }

            // Pass 4: RTT-physics GeoIP sanity calibration for international carrier backbones
            if var meta = updated.metadata {
                meta.calibratedLocation = nil
                if hasChinaOrigin,
                   let asn = meta.asn,
                   internationalBackboneASNs.contains(asn),
                   let avgRTT = updated.avgRTTMs {
                    let rawLoc = [meta.country, meta.region, meta.city]
                        .compactMap { $0?.lowercased() }
                        .joined(separator: " ")
                    let isUSEastPlaceholder = rawLoc.contains("washington")
                        || rawLoc.contains("district of columbia")
                    let isHKLabel = rawLoc.contains("hong kong") || meta.countryCode?.uppercased() == "HK"

                    if isUSEastPlaceholder && avgRTT >= 105.0 && avgRTT <= 178.0 {
                        meta.calibratedLocation = hasUSWestTarget
                            ? "美国西岸 · 跨境骨干 (按延迟校准)"
                            : "美西 / 太平洋跨境骨干 (按延迟校准)"
                    } else if isHKLabel && avgRTT >= 125.0 && hasUSWestTarget {
                        meta.calibratedLocation = "美西跨境骨干 (原库标香港，按延迟校准)"
                    }
                }
                updated.metadata = meta
            }

            result[idx] = updated
        }

        return result
    }

    // MARK: - Whole-Path Route Summary

    static func summarizePath(hops: [TraceHop], destinationReached: Bool) -> RoutePathSummary {
        guard !hops.isEmpty else { return .empty }

        let hiddenHopCount = hops.filter(\.isAllTimeout).count
        let respondedHops = hops.filter { !$0.isAllTimeout }
        let finalHop = hops.last(where: { $0.isDestination }) ?? respondedHops.last
        let finalRTT = finalHop?.avgRTTMs
        let destLoss = destinationReached ? finalHop?.packetLossPercent : nil

        // Real forwarding loss: exclude silent/no-ping (* * *) routers and intermediate ICMP rate-limited hops
        let lossCandidates = respondedHops.filter { $0.isRateLimitedHint != true }
        let avgLoss: Double
        if let destLoss, destinationReached, destLoss == 0 {
            avgLoss = 0
        } else if !lossCandidates.isEmpty {
            avgLoss = lossCandidates.map(\.packetLossPercent).reduce(0, +) / Double(lossCandidates.count)
        } else if !respondedHops.isEmpty {
            avgLoss = respondedHops.map(\.packetLossPercent).reduce(0, +) / Double(respondedHops.count)
        } else {
            avgLoss = 100
        }

        // Build deduplicated ordered carrier chain (excluding timeout noise and mid-path internal interconnects)
        var chain: [String] = []
        for hop in respondedHops {
            let token = hop.lineTag.shortLabel
            if token == "内网互联" { continue }
            if chain.last != token {
                chain.append(token)
            }
        }
        if chain.isEmpty {
            for hop in respondedHops {
                let token = hop.lineTag.shortLabel
                if chain.last != token {
                    chain.append(token)
                }
            }
        }

        let hasCN2GIA = respondedHops.contains { $0.lineTag.shortLabel == "CN2 GIA" }
        let hasCN2GT = respondedHops.contains { $0.lineTag.shortLabel == "CN2 GT" }
        let has163 = respondedHops.contains { $0.lineTag.shortLabel == "电信 163" }
        let has9929 = respondedHops.contains { $0.lineTag.shortLabel == "联通 9929" }
        let has4837 = respondedHops.contains { $0.lineTag.shortLabel == "联通 4837" }
        let hasCMIN2 = respondedHops.contains { $0.lineTag.shortLabel == "移动 CMIN2" }
        let hasCMI = respondedHops.contains { $0.lineTag.shortLabel == "移动 CMI" }
        let allPrivate = !respondedHops.isEmpty && respondedHops.allSatisfy { $0.lineTag.category == .privateNetwork }

        let headline: String
        let subtitle: String
        let tier: RouteQualityTier

        if allPrivate {
            headline = "局域网 / 内网直达路径"
            subtitle = "所有有效跳点均位于本地私有网络或运营商内网"
            tier = .localOnly
        } else if hasCN2GIA {
            headline = "电信 CN2 GIA 精品线路"
            subtitle = "全程走 AS4809 / 59.43 精品骨干，国际段无 202.97 拥堵节点"
            tier = .premium
        } else if hasCN2GT {
            headline = "电信 CN2 GT 混合线路"
            subtitle = "省际出口经 202.97 (163) 后切入 59.43 (CN2) 国际骨干"
            tier = .premium
        } else if has9929 {
            headline = "联通 AS9929 精品线路"
            subtitle = "经由中国联通工业互联网 A 网 (AS9929) 低负载骨干传输"
            tier = .premium
        } else if hasCMIN2 {
            headline = "移动 CMIN2 精品线路"
            subtitle = "经由中国移动新一代高端国际专网 (AS58807) 传输"
            tier = .premium
        } else if hasCMI {
            headline = "移动 CMI 国际优化线路"
            subtitle = "经由中国移动国际骨干网 (AS58453) 接入海外对等互联"
            tier = .premium
        } else if has163 {
            headline = "电信 163 常规骨干线路"
            subtitle = "经由中国电信 AS4134 (202.97) 普通骨干出口传输"
            tier = destinationReached ? .standard : .incomplete
        } else if has4837 {
            headline = "联通 4837 常规骨干线路"
            subtitle = "经由中国联通 China169 (219.158) 普通骨干出口传输"
            tier = destinationReached ? .standard : .incomplete
        } else if let lastPublic = respondedHops.last(where: { $0.lineTag.category != .privateNetwork }) {
            headline = "\(lastPublic.lineTag.label) 路由路径"
            subtitle = destinationReached
                ? "共经过 \(respondedHops.count) 个有效跳点，成功抵达目标主机"
                : "共探测 \(hops.count) 跳，目标主机未返回最终 ICMP 应答"
            tier = destinationReached ? .standard : .incomplete
        } else {
            headline = "路径响应不足"
            subtitle = "沿途节点普遍禁 Ping 或存在网络丢包"
            tier = .incomplete
        }

        // Build actionable diagnostic notes
        var diagnostics: [String] = []

        // 1. Terminal handoff latency jump detection (e.g., CMIN2 150ms -> LA DC 205ms)
        if destinationReached, let endHop = finalHop, let endRTT = finalRTT {
            let preTerminal = respondedHops.last { hop in
                hop.ttl < endHop.ttl
                    && (endHop.ttl - hop.ttl) <= 5
                    && (hop.lineTag.isPremium || hop.lineTag.category == .internationalTier1 || hop.lineTag.category == .ixp)
                    && hop.avgRTTMs != nil
            }
            if let baseRTT = preTerminal?.avgRTTMs {
                let jump = endRTT - baseRTT
                if jump >= 35.0 {
                    diagnostics.append(
                        String(format: "末端交接延迟突增 (+%.1f ms)，疑似回程路由偏移或跨城中转", jump)
                    )
                }
            }
        }

        // 2. Real destination packet loss vs silent/rate-limited intermediate hops
        let rateLimitedCount = respondedHops.filter { $0.isRateLimitedHint == true }.count
        if let dLoss = destLoss, dLoss > 0 {
            diagnostics.append(String(format: "终点实测丢包 %.0f%%，目标链路存在真实丢包或拥堵", dLoss))
        } else if destinationReached {
            if hiddenHopCount > 0 && rateLimitedCount > 0 {
                diagnostics.append("终点 0% 丢包；沿途 \(hiddenHopCount) 个禁 Ping 跳与 \(rateLimitedCount) 个 ICMP 限速跳不影响实际转发")
            } else if hiddenHopCount > 0 {
                diagnostics.append("终点 0% 丢包；沿途 \(hiddenHopCount) 个禁 Ping 隐藏跳不计入真实丢包")
            } else if rateLimitedCount > 0 {
                diagnostics.append("终点 0% 丢包；中间跳偶发 * 为路由器 ICMP 限速，非真实丢包")
            }
        }

        return RoutePathSummary(
            headline: headline,
            subtitle: subtitle,
            carrierChain: chain,
            qualityTier: tier,
            totalHops: hops.count,
            respondedHops: respondedHops.count,
            destinationReached: destinationReached,
            finalRTTMs: finalRTT,
            averageLossPercent: avgLoss,
            destinationLossPercent: destLoss,
            hiddenHopCount: hiddenHopCount,
            diagnosticNotes: diagnostics
        )
    }

    // MARK: - Private Helpers

    private static func matchCustomRules(
        ip: String,
        metadata: IPMetadata?,
        rules: [CustomLineRule]
    ) -> RouteLineTag? {
        for rule in rules where rule.isEnabled {
            let pattern = rule.pattern.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !pattern.isEmpty else { continue }

            switch rule.matchType {
            case .cidr:
                if CIDRMatcher.matches(ip: ip, cidr: pattern) {
                    return RouteLineTag(
                        label: rule.name,
                        shortLabel: rule.shortLabel,
                        category: rule.category,
                        detail: rule.detail,
                        matchReason: "命中自定义 CIDR 规则 (\(pattern))",
                        isPremium: rule.isPremium
                    )
                }

            case .asn:
                let digits = pattern.uppercased().replacingOccurrences(of: "AS", with: "")
                if let expectedASN = Int(digits), metadata?.asn == expectedASN {
                    return RouteLineTag(
                        label: rule.name,
                        shortLabel: rule.shortLabel,
                        category: rule.category,
                        detail: rule.detail,
                        matchReason: "命中自定义 ASN 规则 (AS\(expectedASN))",
                        isPremium: rule.isPremium
                    )
                }

            case .rdnsSuffix:
                if let rdns = metadata?.rdns?.lowercased(), rdns.contains(pattern.lowercased()) {
                    return RouteLineTag(
                        label: rule.name,
                        shortLabel: rule.shortLabel,
                        category: rule.category,
                        detail: rule.detail,
                        matchReason: "命中自定义 rDNS 规则 (\(pattern))",
                        isPremium: rule.isPremium
                    )
                }
            }
        }
        return nil
    }

    private static func synthesizeFromMetadata(_ metadata: IPMetadata?) -> RouteLineTag? {
        guard let metadata else { return nil }
        let combined = [metadata.asOrg, metadata.isp]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")

        let lower = combined.lowercased()

        // Keyword fallback for regional/subsidiary Chinese ISP ASNs not explicitly enumerated
        if lower.contains("chinatelecom") || lower.contains("china telecom") || lower.contains("chinanet") {
            let label = metadata.region.map { "\($0)电信" } ?? "中国电信线路"
            return RouteLineTag(
                label: label,
                shortLabel: "电信",
                category: .chinaTelecomBackbone,
                detail: combined,
                matchReason: "在线运营商识别 (\(metadata.formattedASN ?? "ISP"))",
                isPremium: false
            )
        }
        if lower.contains("chinaunicom") || lower.contains("china unicom") || lower.contains("china169") {
            let label = metadata.region.map { "\($0)联通" } ?? "中国联通线路"
            return RouteLineTag(
                label: label,
                shortLabel: "联通",
                category: .chinaUnicomBackbone,
                detail: combined,
                matchReason: "在线运营商识别 (\(metadata.formattedASN ?? "ISP"))",
                isPremium: false
            )
        }
        if lower.contains("chinamobile") || lower.contains("china mobile") || lower.contains("cmnet") {
            let label = metadata.region.map { "\($0)移动" } ?? "中国移动线路"
            return RouteLineTag(
                label: label,
                shortLabel: "移动",
                category: .chinaMobileBackbone,
                detail: combined,
                matchReason: "在线运营商识别 (\(metadata.formattedASN ?? "ISP"))",
                isPremium: false
            )
        }
        if lower.contains("alibaba") || lower.contains("aliyun") {
            return RouteLineTag(
                label: "阿里云网络",
                shortLabel: "阿里云",
                category: .cloudAndCDN,
                detail: combined,
                matchReason: "在线组织识别 (\(metadata.formattedASN ?? "Cloud"))",
                isPremium: false
            )
        }
        if lower.contains("tencent") {
            return RouteLineTag(
                label: "腾讯云网络",
                shortLabel: "腾讯云",
                category: .cloudAndCDN,
                detail: combined,
                matchReason: "在线组织识别 (\(metadata.formattedASN ?? "Cloud"))",
                isPremium: false
            )
        }
        if lower.contains("cloudflare") {
            return RouteLineTag(
                label: "Cloudflare 网络",
                shortLabel: "Cloudflare",
                category: .cloudAndCDN,
                detail: combined,
                matchReason: "在线组织识别 (\(metadata.formattedASN ?? "CDN"))",
                isPremium: false
            )
        }

        // Dynamic clean label from ASN + Organization
        let primaryOrg = (metadata.asOrg?.isEmpty == false ? metadata.asOrg : metadata.isp)?
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if let org = primaryOrg, !org.isEmpty {
            let compactOrg = shortenOrgName(org)
            let isCloud = lower.contains("cloud") || lower.contains("cdn") || lower.contains("hosting") || lower.contains("amazon") || lower.contains("google") || lower.contains("microsoft")
            let fullLabel = metadata.formattedASN != nil ? "\(compactOrg)" : compactOrg
            return RouteLineTag(
                label: fullLabel,
                shortLabel: compactOrg,
                category: isCloud ? .cloudAndCDN : .publicTransit,
                detail: org,
                matchReason: "在线 ASN/ISP 查询 (\(metadata.source.rawValue))",
                isPremium: false
            )
        }

        if let asnText = metadata.formattedASN {
            return RouteLineTag(
                label: "\(asnText) 公网线路",
                shortLabel: asnText,
                category: .publicTransit,
                detail: "由在线查询获取的自治系统编号",
                matchReason: "在线 ASN 查询 (\(metadata.source.rawValue))",
                isPremium: false
            )
        }

        return nil
    }

    private static func shortenOrgName(_ raw: String) -> String {
        var cleaned = raw
        let suffixes = [
            ", Inc.", " Inc.", ", LLC", " LLC", " Ltd.", " Limited",
            " Corporation", " Corp.", " Co., Ltd.", " Co.,Ltd", " Co., Ltd",
            " Communications", " Telecommunications", " Network", " Networks"
        ]
        for suffix in suffixes {
            if let range = cleaned.range(of: suffix, options: [.caseInsensitive, .backwards]),
               range.upperBound == cleaned.endIndex {
                cleaned.removeSubrange(range)
            }
        }
        cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.count > 18 {
            return String(cleaned.prefix(17)) + "…"
        }
        return cleaned.isEmpty ? raw : cleaned
    }

    private static func extractRootDomain(from rdns: String) -> String? {
        let trimmed = rdns.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        let parts = trimmed.split(separator: ".")
        guard parts.count >= 2 else { return nil }
        return parts.suffix(2).joined(separator: ".")
    }
}
