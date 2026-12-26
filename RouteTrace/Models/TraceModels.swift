import Foundation
import SwiftUI

// MARK: - Trace Configuration

enum IPVersionPreference: String, Codable, CaseIterable, Identifiable, Sendable {
    case auto = "auto"
    case ipv4Only = "ipv4"
    case ipv6Only = "ipv6"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .auto: return "自动 (IPv4 优先)"
        case .ipv4Only: return "仅 IPv4"
        case .ipv6Only: return "仅 IPv6"
        }
    }
}

struct TraceConfig: Codable, Equatable, Sendable {
    var maxHops: Int = 30
    var probesPerHop: Int = 3
    var timeoutSeconds: Double = 1.5
    var ipVersion: IPVersionPreference = .auto
    var enableRDNS: Bool = true
    var enableOnlineLookup: Bool = true

    static let `default` = TraceConfig()
}

// MARK: - Probe Results

enum ProbeStatus: Codable, Equatable, Sendable {
    case replied
    case destinationReached
    case timeout
    case unreachable(code: UInt8)
}

struct ProbeResult: Identifiable, Codable, Equatable, Sendable {
    let index: Int
    let responderIP: String?
    let rttMs: Double?
    let status: ProbeStatus

    var id: Int { index }

    var formattedRTT: String {
        if let rtt = rttMs {
            if rtt < 1.0 {
                return String(format: "%.2f ms", rtt)
            }
            return String(format: "%.1f ms", rtt)
        }
        return "*"
    }
}

// MARK: - Line Annotation Models

enum RouteLineCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case chinaTelecomPremium
    case chinaTelecomBackbone
    case chinaUnicomPremium
    case chinaUnicomBackbone
    case chinaMobilePremium
    case chinaMobileBackbone
    case eduAndGov
    case hkMacauTaiwan
    case internationalTier1
    case cloudAndCDN
    case ixp
    case privateNetwork
    case publicTransit
    case timeout

    var id: String { rawValue }

    var displayGroupName: String {
        switch self {
        case .chinaTelecomPremium: return "中国电信精品网"
        case .chinaTelecomBackbone: return "中国电信骨干/城域"
        case .chinaUnicomPremium: return "中国联通精品网"
        case .chinaUnicomBackbone: return "中国联通骨干/城域"
        case .chinaMobilePremium: return "中国移动精品/国际"
        case .chinaMobileBackbone: return "中国移动骨干/城域"
        case .eduAndGov: return "教育/科研/广电"
        case .hkMacauTaiwan: return "港澳台运营商"
        case .internationalTier1: return "国际 Tier-1 骨干"
        case .cloudAndCDN: return "云服务与 CDN"
        case .ixp: return "IXP 互联网交换中心"
        case .privateNetwork: return "局域网 / 内网"
        case .publicTransit: return "普通公网线路"
        case .timeout: return "超时未响应"
        }
    }

    var symbolName: String {
        switch self {
        case .chinaTelecomPremium, .chinaUnicomPremium, .chinaMobilePremium:
            return "crown.fill"
        case .chinaTelecomBackbone, .chinaUnicomBackbone, .chinaMobileBackbone:
            return "network"
        case .eduAndGov:
            return "building.columns.fill"
        case .hkMacauTaiwan:
            return "globe.asia.australia.fill"
        case .internationalTier1:
            return "globe.americas.fill"
        case .cloudAndCDN:
            return "cloud.fill"
        case .ixp:
            return "point.3.connected.trianglepath.dotted"
        case .privateNetwork:
            return "house.fill"
        case .publicTransit:
            return "arrow.triangle.branch"
        case .timeout:
            return "clock.badge.exclamationmark"
        }
    }

    var badgeColor: Color {
        switch self {
        case .chinaTelecomPremium: return Color(red: 0.88, green: 0.56, blue: 0.08) // Premium Gold
        case .chinaTelecomBackbone: return Color(red: 0.10, green: 0.45, blue: 0.88) // Telecom Blue
        case .chinaUnicomPremium: return Color(red: 0.85, green: 0.24, blue: 0.18) // Unicom Premium Red
        case .chinaUnicomBackbone: return Color(red: 0.90, green: 0.42, blue: 0.16) // Unicom Orange
        case .chinaMobilePremium: return Color(red: 0.05, green: 0.62, blue: 0.48) // Mobile Emerald
        case .chinaMobileBackbone: return Color(red: 0.12, green: 0.66, blue: 0.78) // Mobile Cyan
        case .eduAndGov: return Color(red: 0.46, green: 0.34, blue: 0.82) // Academic Indigo
        case .hkMacauTaiwan: return Color(red: 0.76, green: 0.26, blue: 0.64) // Magenta
        case .internationalTier1: return Color(red: 0.34, green: 0.38, blue: 0.86) // Tier-1 Royal Indigo
        case .cloudAndCDN: return Color(red: 0.08, green: 0.54, blue: 0.72) // Cloud Teal
        case .ixp: return Color(red: 0.18, green: 0.64, blue: 0.32) // IXP Green
        case .privateNetwork: return Color(red: 0.45, green: 0.50, blue: 0.58) // Slate
        case .publicTransit: return Color(red: 0.35, green: 0.46, blue: 0.62) // Steel Blue
        case .timeout: return Color.secondary
        }
    }
}

struct RouteLineTag: Codable, Equatable, Sendable {
    let label: String
    let shortLabel: String
    let category: RouteLineCategory
    let detail: String
    let matchReason: String
    let isPremium: Bool

    static let timeout = RouteLineTag(
        label: "超时未响应",
        shortLabel: "超时",
        category: .timeout,
        detail: "该跳路由器禁 Ping、限速或发生丢包，未返回 ICMP 超时报文",
        matchReason: "所有探测包均未在超时窗口内收到回复",
        isPremium: false
    )

    static let probing = RouteLineTag(
        label: "线路识别中",
        shortLabel: "识别中",
        category: .publicTransit,
        detail: "正在匹配本地骨干网规则与在线 ASN/归属地信息",
        matchReason: "等待节点信息",
        isPremium: false
    )
}

// MARK: - IP Metadata

enum MetadataSource: String, Codable, Equatable, Sendable {
    case localRule = "本地规则库"
    case ipWhoIs = "ipwho.is"
    case ipSB = "ip.sb"
    case ipInfo = "ipinfo.io"
    case cache = "本地缓存"
}

struct IPMetadata: Codable, Equatable, Sendable {
    let ip: String
    var asn: Int?
    var asOrg: String?
    var isp: String?
    var country: String?
    var countryCode: String?
    var region: String?
    var city: String?
    var rdns: String?
    var source: MetadataSource
    var fetchedAt: Date
    var calibratedLocation: String? = nil

    var formattedASN: String? {
        guard let asn, asn > 0 else { return nil }
        return "AS\(asn)"
    }

    var formattedLocation: String {
        if let cal = calibratedLocation?.trimmingCharacters(in: .whitespacesAndNewlines), !cal.isEmpty {
            return cal
        }
        let parts = [country, region, city]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        var deduplicated: [String] = []
        for part in parts {
            if !deduplicated.contains(part) {
                deduplicated.append(part)
            }
        }
        return deduplicated.joined(separator: " · ")
    }
}

// MARK: - Trace Hop

struct TraceHop: Identifiable, Codable, Equatable, Sendable {
    let ttl: Int
    var probes: [ProbeResult]
    var primaryIP: String?
    var alternateIPs: [String]
    var metadata: IPMetadata?
    var lineTag: RouteLineTag
    var isDestination: Bool
    var isEnriching: Bool
    var isRateLimitedHint: Bool? = nil

    var id: Int { ttl }

    var validRTTs: [Double] {
        probes.compactMap(\.rttMs)
    }

    var minRTTMs: Double? { validRTTs.min() }
    var maxRTTMs: Double? { validRTTs.max() }

    var avgRTTMs: Double? {
        let values = validRTTs
        guard !values.isEmpty else { return nil }
        return values.reduce(0, +) / Double(values.count)
    }

    var jitterMs: Double? {
        let values = validRTTs
        guard values.count >= 2 else { return nil }
        var sumDiff = 0.0
        for i in 1..<values.count {
            sumDiff += abs(values[i] - values[i - 1])
        }
        return sumDiff / Double(values.count - 1)
    }

    var packetLossPercent: Double {
        guard !probes.isEmpty else { return 0 }
        let lost = probes.filter { $0.rttMs == nil }.count
        return (Double(lost) / Double(probes.count)) * 100.0
    }

    var isAllTimeout: Bool {
        primaryIP == nil && validRTTs.isEmpty
    }

    var formattedAvgRTT: String {
        guard let avg = avgRTTMs else { return "*" }
        if avg < 1.0 {
            return String(format: "%.2f ms", avg)
        }
        return String(format: "%.1f ms", avg)
    }

    var formattedLocation: String {
        if let loc = metadata?.formattedLocation, !loc.isEmpty {
            return loc
        }
        if lineTag.shortLabel == "内网互联" {
            return "骨干 / 机房内网"
        }
        if lineTag.category == .privateNetwork {
            return "本地内网"
        }
        if isAllTimeout {
            return "无响应节点"
        }
        return "归属地未知"
    }
}

// MARK: - Route Path Summary

enum RouteQualityTier: String, Codable, Equatable, Sendable {
    case premium
    case standard
    case localOnly
    case incomplete

    var badgeText: String {
        switch self {
        case .premium: return "精品优化线路"
        case .standard: return "常规公网线路"
        case .localOnly: return "本地/内网直达"
        case .incomplete: return "路径未完整到达"
        }
    }

    var tintColor: Color {
        switch self {
        case .premium: return Color(red: 0.88, green: 0.56, blue: 0.08)
        case .standard: return Color(red: 0.14, green: 0.48, blue: 0.88)
        case .localOnly: return Color(red: 0.20, green: 0.65, blue: 0.40)
        case .incomplete: return Color.orange
        }
    }
}

struct RoutePathSummary: Codable, Equatable, Sendable {
    let headline: String
    let subtitle: String
    let carrierChain: [String]
    let qualityTier: RouteQualityTier
    let totalHops: Int
    let respondedHops: Int
    let destinationReached: Bool
    let finalRTTMs: Double?
    let averageLossPercent: Double
    let destinationLossPercent: Double?
    let hiddenHopCount: Int
    let diagnosticNotes: [String]

    /// Primary loss metric: actual destination packet loss when reached, otherwise responded-hop loss.
    var effectiveLossPercent: Double {
        if destinationReached, let destLoss = destinationLossPercent {
            return destLoss
        }
        return averageLossPercent
    }

    init(
        headline: String,
        subtitle: String,
        carrierChain: [String],
        qualityTier: RouteQualityTier,
        totalHops: Int,
        respondedHops: Int,
        destinationReached: Bool,
        finalRTTMs: Double?,
        averageLossPercent: Double,
        destinationLossPercent: Double? = nil,
        hiddenHopCount: Int = 0,
        diagnosticNotes: [String] = []
    ) {
        self.headline = headline
        self.subtitle = subtitle
        self.carrierChain = carrierChain
        self.qualityTier = qualityTier
        self.totalHops = totalHops
        self.respondedHops = respondedHops
        self.destinationReached = destinationReached
        self.finalRTTMs = finalRTTMs
        self.averageLossPercent = averageLossPercent
        self.destinationLossPercent = destinationLossPercent
        self.hiddenHopCount = hiddenHopCount
        self.diagnosticNotes = diagnosticNotes
    }

    enum CodingKeys: String, CodingKey {
        case headline, subtitle, carrierChain, qualityTier
        case totalHops, respondedHops, destinationReached, finalRTTMs, averageLossPercent
        case destinationLossPercent, hiddenHopCount, diagnosticNotes
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        headline = try c.decode(String.self, forKey: .headline)
        subtitle = try c.decode(String.self, forKey: .subtitle)
        carrierChain = try c.decode([String].self, forKey: .carrierChain)
        qualityTier = try c.decode(RouteQualityTier.self, forKey: .qualityTier)
        totalHops = try c.decode(Int.self, forKey: .totalHops)
        respondedHops = try c.decode(Int.self, forKey: .respondedHops)
        destinationReached = try c.decode(Bool.self, forKey: .destinationReached)
        finalRTTMs = try c.decodeIfPresent(Double.self, forKey: .finalRTTMs)
        averageLossPercent = try c.decode(Double.self, forKey: .averageLossPercent)
        destinationLossPercent = try c.decodeIfPresent(Double.self, forKey: .destinationLossPercent)
        hiddenHopCount = try c.decodeIfPresent(Int.self, forKey: .hiddenHopCount) ?? 0
        diagnosticNotes = try c.decodeIfPresent([String].self, forKey: .diagnosticNotes) ?? []
    }

    static let empty = RoutePathSummary(
        headline: "等待开始路由跟踪",
        subtitle: "输入域名或 IP 地址，自动标注每跳骨干网线路与归属地",
        carrierChain: [],
        qualityTier: .standard,
        totalHops: 0,
        respondedHops: 0,
        destinationReached: false,
        finalRTTMs: nil,
        averageLossPercent: 0,
        destinationLossPercent: nil,
        hiddenHopCount: 0,
        diagnosticNotes: []
    )
}

// MARK: - Persisted Trace Record

struct TraceRecord: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    let createdAt: Date
    let targetInput: String
    let resolvedIP: String
    let ipFamily: String
    let config: TraceConfig
    let hops: [TraceHop]
    let summary: RoutePathSummary
    let durationSeconds: Double
}

// MARK: - Custom User Annotation Rule

enum CustomRuleMatchType: String, Codable, CaseIterable, Identifiable, Sendable {
    case cidr = "CIDR 网段"
    case asn = "ASN 编号"
    case rdnsSuffix = "rDNS 域名关键词"

    var id: String { rawValue }

    var placeholder: String {
        switch self {
        case .cidr: return "例如 59.43.0.0/16 或 203.0.113.0/24"
        case .asn: return "例如 4809 或 AS4809"
        case .rdnsSuffix: return "例如 example.net"
        }
    }
}

struct CustomLineRule: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    var name: String
    var shortLabel: String
    var matchType: CustomRuleMatchType
    var pattern: String
    var category: RouteLineCategory
    var detail: String
    var isPremium: Bool
    var isEnabled: Bool

    init(
        id: UUID = UUID(),
        name: String,
        shortLabel: String = "",
        matchType: CustomRuleMatchType,
        pattern: String,
        category: RouteLineCategory = .publicTransit,
        detail: String = "用户自定义线路规则",
        isPremium: Bool = false,
        isEnabled: Bool = true
    ) {
        self.id = id
        self.name = name
        self.shortLabel = shortLabel.isEmpty ? name : shortLabel
        self.matchType = matchType
        self.pattern = pattern
        self.category = category
        self.detail = detail
        self.isPremium = isPremium
        self.isEnabled = isEnabled
    }
}
