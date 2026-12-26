import Foundation

/// A single built-in routing/carrier identification rule displayed in the Rule Library and used by RouteLineAnnotator.
struct BuiltInLineRule: Identifiable, Sendable {
    enum Matcher: Sendable {
        case cidr(String)
        case asn(Int)
        case rdnsContains(String)

        var displayPattern: String {
            switch self {
            case .cidr(let prefix): return prefix
            case .asn(let num): return "AS\(num)"
            case .rdnsContains(let keyword): return "*\(keyword)*"
            }
        }

        var kindLabel: String {
            switch self {
            case .cidr: return "CIDR"
            case .asn: return "ASN"
            case .rdnsContains: return "rDNS"
            }
        }
    }

    let id: String
    let matcher: Matcher
    let label: String
    let shortLabel: String
    let category: RouteLineCategory
    let detail: String
    let isPremium: Bool
    let impliedASN: Int?
    let impliedOrg: String?

    init(
        id: String,
        matcher: Matcher,
        label: String,
        shortLabel: String,
        category: RouteLineCategory,
        detail: String,
        isPremium: Bool = false,
        impliedASN: Int? = nil,
        impliedOrg: String? = nil
    ) {
        self.id = id
        self.matcher = matcher
        self.label = label
        self.shortLabel = shortLabel
        self.category = category
        self.detail = detail
        self.isPremium = isPremium
        self.impliedASN = impliedASN
        self.impliedOrg = impliedOrg
    }
}

/// Comprehensive built-in Chinese domestic backbone, international Tier-1, IXP, and Cloud/CDN rule catalog.
enum BuiltInLineRules {

    // MARK: - 1. High-Precision CIDR Backbone & IXP Rules

    static let cidrRules: [BuiltInLineRule] = [
        // China Telecom CN2 & 163
        BuiltInLineRule(
            id: "cidr-ct-cn2",
            matcher: .cidr("59.43.0.0/16"),
            label: "电信 CN2 骨干网",
            shortLabel: "电信 CN2",
            category: .chinaTelecomPremium,
            detail: "中国电信新一代承载网 (AS4809)，低延迟高品质国际精品骨干",
            isPremium: true,
            impliedASN: 4809,
            impliedOrg: "China Telecom Next Generation Carrier Network (CN2)"
        ),
        BuiltInLineRule(
            id: "cidr-ct-163",
            matcher: .cidr("202.97.0.0/16"),
            label: "电信 163 骨干网",
            shortLabel: "电信 163",
            category: .chinaTelecomBackbone,
            detail: "中国电信 ChinaNet 163 骨干网 (AS4134)，常规国际与省际出口",
            impliedASN: 4134,
            impliedOrg: "ChinaNet Backbone (AS4134)"
        ),
        BuiltInLineRule(
            id: "cidr-ct-v6",
            matcher: .cidr("240e::/18"),
            label: "电信 IPv6 骨干网",
            shortLabel: "电信 IPv6",
            category: .chinaTelecomBackbone,
            detail: "中国电信 IPv6 骨干与城域承载网",
            impliedASN: 4134,
            impliedOrg: "China Telecom IPv6"
        ),

        // China Unicom 9929 & 4837
        BuiltInLineRule(
            id: "cidr-cu-9929-a",
            matcher: .cidr("218.105.0.0/16"),
            label: "联通 9929 精品网",
            shortLabel: "联通 9929",
            category: .chinaUnicomPremium,
            detail: "中国联通工业互联网 A 网 (AS9929)，低负载国际精品线路",
            isPremium: true,
            impliedASN: 9929,
            impliedOrg: "China Unicom Industrial Internet (AS9929)"
        ),
        BuiltInLineRule(
            id: "cidr-cu-9929-b",
            matcher: .cidr("210.51.0.0/16"),
            label: "联通 9929 精品网",
            shortLabel: "联通 9929",
            category: .chinaUnicomPremium,
            detail: "中国联通 A 网 (AS9929) 骨干互联地址段",
            isPremium: true,
            impliedASN: 9929,
            impliedOrg: "China Unicom Industrial Internet (AS9929)"
        ),
        BuiltInLineRule(
            id: "cidr-cu-4837",
            matcher: .cidr("219.158.0.0/16"),
            label: "联通 169 骨干网",
            shortLabel: "联通 4837",
            category: .chinaUnicomBackbone,
            detail: "中国联通 China169 普通骨干网 (AS4837)",
            impliedASN: 4837,
            impliedOrg: "China Unicom Backbone (AS4837)"
        ),
        BuiltInLineRule(
            id: "cidr-cu-v6",
            matcher: .cidr("2408::/18"),
            label: "联通 IPv6 骨干网",
            shortLabel: "联通 IPv6",
            category: .chinaUnicomBackbone,
            detail: "中国联通 IPv6 骨干与城域网",
            impliedASN: 4837,
            impliedOrg: "China Unicom IPv6"
        ),

        // China Mobile CMIN2 / CMI / CMNET
        BuiltInLineRule(
            id: "cidr-cm-cmin2",
            matcher: .cidr("58.250.0.0/16"),
            label: "移动 CMIN2 精品网",
            shortLabel: "移动 CMIN2",
            category: .chinaMobilePremium,
            detail: "中国移动新一代高品质国际精品专网 (AS58807)",
            isPremium: true,
            impliedASN: 58807,
            impliedOrg: "China Mobile CMIN2 (AS58807)"
        ),
        BuiltInLineRule(
            id: "cidr-cm-cmin2-v6",
            matcher: .cidr("2402:4f00::/32"),
            label: "移动 CMIN2 精品网",
            shortLabel: "移动 CMIN2",
            category: .chinaMobilePremium,
            detail: "中国移动国际新一代 IPv6 精品专网 CMIN2 (AS58807)",
            isPremium: true,
            impliedASN: 58807,
            impliedOrg: "China Mobile CMIN2 (AS58807)"
        ),
        BuiltInLineRule(
            id: "cidr-cm-cmi-a",
            matcher: .cidr("223.118.0.0/15"),
            label: "移动国际 CMI",
            shortLabel: "移动 CMI",
            category: .chinaMobilePremium,
            detail: "中国移动国际公司骨干网 (AS58453)，覆盖香港及全球核心 POP",
            isPremium: true,
            impliedASN: 58453,
            impliedOrg: "China Mobile International (AS58453)"
        ),
        BuiltInLineRule(
            id: "cidr-cm-cmi-b",
            matcher: .cidr("223.120.0.0/15"),
            label: "移动国际 CMI",
            shortLabel: "移动 CMI",
            category: .chinaMobilePremium,
            detail: "中国移动国际海外骨干段 (AS58453 / 部分段属 AS58807 CMIN2，在线查得 ASN 后自动细分)",
            isPremium: true,
            impliedASN: 58453,
            impliedOrg: "China Mobile International (AS58453)"
        ),
        BuiltInLineRule(
            id: "cidr-cm-cmnet-a",
            matcher: .cidr("221.176.0.0/13"),
            label: "移动 CMNET 骨干",
            shortLabel: "移动 CMNET",
            category: .chinaMobileBackbone,
            detail: "中国移动国内 CMNET 骨干网 (AS9808)",
            impliedASN: 9808,
            impliedOrg: "China Mobile CMNET (AS9808)"
        ),
        BuiltInLineRule(
            id: "cidr-cm-cmnet-b",
            matcher: .cidr("211.136.0.0/14"),
            label: "移动 CMNET 省网",
            shortLabel: "移动省网",
            category: .chinaMobileBackbone,
            detail: "中国移动省际及城域接入段 (AS9808)",
            impliedASN: 9808,
            impliedOrg: "China Mobile CMNET (AS9808)"
        ),
        BuiltInLineRule(
            id: "cidr-cm-cmnet-v6",
            matcher: .cidr("2409:8080::/32"),
            label: "移动 CMNET 骨干",
            shortLabel: "移动 CMNET",
            category: .chinaMobileBackbone,
            detail: "中国移动国内 CMNET IPv6 核心骨干网 (AS9808)",
            impliedASN: 9808,
            impliedOrg: "China Mobile CMNET IPv6 (AS9808)"
        ),
        BuiltInLineRule(
            id: "cidr-cm-v6-8000",
            matcher: .cidr("2409:8000::/20"),
            label: "移动 IPv6 骨干网",
            shortLabel: "移动 IPv6",
            category: .chinaMobileBackbone,
            detail: "中国移动 IPv6 骨干与城域接入网",
            impliedASN: 9808,
            impliedOrg: "China Mobile IPv6"
        ),
        BuiltInLineRule(
            id: "cidr-cm-v6",
            matcher: .cidr("2409::/18"),
            label: "移动 IPv6 骨干网",
            shortLabel: "移动 IPv6",
            category: .chinaMobileBackbone,
            detail: "中国移动 IPv6 骨干与接入网",
            impliedASN: 9808,
            impliedOrg: "China Mobile IPv6"
        ),

        // CERNET IPv6
        BuiltInLineRule(
            id: "cidr-cernet-v6",
            matcher: .cidr("2001:da8::/32"),
            label: "教育网 CERNET2 IPv6",
            shortLabel: "教育网 IPv6",
            category: .eduAndGov,
            detail: "中国教育和科研计算机网下一代互联网 (CERNET2)",
            impliedASN: 23910,
            impliedOrg: "CERNET2"
        ),

        // Major Global IXP Exchange Fabrics
        BuiltInLineRule(
            id: "cidr-ix-hkix",
            matcher: .cidr("123.255.90.0/23"),
            label: "HKIX 香港交换中心",
            shortLabel: "HKIX",
            category: .ixp,
            detail: "香港互联网交换中心 (Hong Kong Internet Exchange) 对等互联点",
            impliedOrg: "HKIX"
        ),
        BuiltInLineRule(
            id: "cidr-ix-decix",
            matcher: .cidr("80.81.192.0/21"),
            label: "DE-CIX 法兰克福交换中心",
            shortLabel: "DE-CIX",
            category: .ixp,
            detail: "欧洲最大互联网交换中心 DE-CIX Frankfurt 对等互联平面",
            impliedOrg: "DE-CIX Frankfurt"
        ),
        BuiltInLineRule(
            id: "cidr-ix-amsix",
            matcher: .cidr("80.249.208.0/21"),
            label: "AMS-IX 阿姆斯特丹交换中心",
            shortLabel: "AMS-IX",
            category: .ixp,
            detail: "荷兰阿姆斯特丹互联网交换中心对等互联平面",
            impliedOrg: "AMS-IX"
        ),
        BuiltInLineRule(
            id: "cidr-ix-linx",
            matcher: .cidr("195.66.224.0/22"),
            label: "LINX 伦敦交换中心",
            shortLabel: "LINX",
            category: .ixp,
            detail: "英国伦敦互联网交换中心 (LON1) 对等互联平面",
            impliedOrg: "LINX"
        ),
        BuiltInLineRule(
            id: "cidr-ix-jpix",
            matcher: .cidr("210.173.176.0/24"),
            label: "JPIX 东京交换中心",
            shortLabel: "JPIX",
            category: .ixp,
            detail: "日本 JPIX 东京互联网交换中心",
            impliedOrg: "JPIX"
        ),
        BuiltInLineRule(
            id: "cidr-ix-bbix",
            matcher: .cidr("218.100.6.0/24"),
            label: "BBIX 亚洲交换中心",
            shortLabel: "BBIX",
            category: .ixp,
            detail: "软银旗下 BBIX 互联网交换中心对等互联节点",
            impliedOrg: "BBIX"
        ),
        BuiltInLineRule(
            id: "cidr-ix-eq-sg",
            matcher: .cidr("27.111.228.0/22"),
            label: "Equinix SG 交换中心",
            shortLabel: "Equinix SG",
            category: .ixp,
            detail: "新加坡 Equinix IX 互联网交换中心",
            impliedOrg: "Equinix Singapore IX"
        ),
        BuiltInLineRule(
            id: "cidr-ix-eq-ash",
            matcher: .cidr("206.223.115.0/24"),
            label: "Equinix Ashburn IX",
            shortLabel: "Equinix IX",
            category: .ixp,
            detail: "美国弗吉尼亚 Equinix Ashburn 互联网交换中心",
            impliedOrg: "Equinix Ashburn IX"
        ),
        BuiltInLineRule(
            id: "cidr-ix-eq-la",
            matcher: .cidr("206.223.143.0/24"),
            label: "Equinix LA 交换中心",
            shortLabel: "Equinix LA",
            category: .ixp,
            detail: "美国洛杉矶 Equinix IX 互联网交换中心",
            impliedOrg: "Equinix Los Angeles IX"
        ),
        BuiltInLineRule(
            id: "cidr-ix-sgix",
            matcher: .cidr("103.16.102.0/24"),
            label: "SGIX 新加坡交换中心",
            shortLabel: "SGIX",
            category: .ixp,
            detail: "新加坡互联网交换中心 (SGIX)",
            impliedOrg: "SGIX"
        ),

        // Well-known Anycast Public DNS / Edge Targets
        BuiltInLineRule(
            id: "cidr-cf-dns1",
            matcher: .cidr("1.1.1.0/24"),
            label: "Cloudflare Anycast",
            shortLabel: "Cloudflare",
            category: .cloudAndCDN,
            detail: "Cloudflare 全球任播边缘网络与 1.1.1.1 DNS",
            impliedASN: 13335,
            impliedOrg: "Cloudflare, Inc."
        ),
        BuiltInLineRule(
            id: "cidr-cf-dns2",
            matcher: .cidr("1.0.0.0/24"),
            label: "Cloudflare Anycast",
            shortLabel: "Cloudflare",
            category: .cloudAndCDN,
            detail: "Cloudflare 全球任播边缘网络",
            impliedASN: 13335,
            impliedOrg: "Cloudflare, Inc."
        ),
        BuiltInLineRule(
            id: "cidr-google-dns1",
            matcher: .cidr("8.8.8.0/24"),
            label: "Google Anycast",
            shortLabel: "Google",
            category: .cloudAndCDN,
            detail: "Google 全球任播骨干网与 8.8.8.8 公共 DNS",
            impliedASN: 15169,
            impliedOrg: "Google LLC"
        ),
        BuiltInLineRule(
            id: "cidr-google-dns2",
            matcher: .cidr("8.8.4.0/24"),
            label: "Google Anycast",
            shortLabel: "Google",
            category: .cloudAndCDN,
            detail: "Google 全球任播骨干网与 8.8.4.4 公共 DNS",
            impliedASN: 15169,
            impliedOrg: "Google LLC"
        ),
        BuiltInLineRule(
            id: "cidr-alidns",
            matcher: .cidr("223.5.5.0/24"),
            label: "阿里云公共 DNS",
            shortLabel: "阿里云",
            category: .cloudAndCDN,
            detail: "阿里云国内多线 BGP 任播节点",
            impliedASN: 37963,
            impliedOrg: "Alibaba Cloud"
        ),
        BuiltInLineRule(
            id: "cidr-114dns",
            matcher: .cidr("114.114.114.0/24"),
            label: "114DNS 公共节点",
            shortLabel: "114DNS",
            category: .chinaTelecomBackbone,
            detail: "国内三大运营商广泛接入的 114 公共解析节点",
            impliedOrg: "114DNS"
        ),
        BuiltInLineRule(
            id: "cidr-dnspod",
            matcher: .cidr("119.29.29.0/24"),
            label: "腾讯云 DNSPod",
            shortLabel: "腾讯云",
            category: .cloudAndCDN,
            detail: "腾讯云 BGP 任播公共 DNS 节点",
            impliedASN: 45090,
            impliedOrg: "Tencent Cloud"
        )
    ]

    // MARK: - 2. ASN Carrier & Cloud Rules

    static let asnRules: [BuiltInLineRule] = [
        // China Telecom
        BuiltInLineRule(
            id: "asn-4809",
            matcher: .asn(4809),
            label: "电信 CN2 精品网",
            shortLabel: "电信 CN2",
            category: .chinaTelecomPremium,
            detail: "中国电信新一代承载网 (AS4809 / CN2)",
            isPremium: true
        ),
        BuiltInLineRule(
            id: "asn-4134",
            matcher: .asn(4134),
            label: "电信 163 骨干/城域",
            shortLabel: "电信 163",
            category: .chinaTelecomBackbone,
            detail: "中国电信 ChinaNet 骨干及省市城域网 (AS4134)"
        ),
        BuiltInLineRule(
            id: "asn-4812",
            matcher: .asn(4812),
            label: "上海电信城域网",
            shortLabel: "上海电信",
            category: .chinaTelecomBackbone,
            detail: "中国电信上海分公司城域网 (AS4812)"
        ),
        BuiltInLineRule(
            id: "asn-4816",
            matcher: .asn(4816),
            label: "上海电信精品/专线",
            shortLabel: "上海电信",
            category: .chinaTelecomBackbone,
            detail: "中国电信上海政企与宽带接入网 (AS4816)"
        ),
        BuiltInLineRule(
            id: "asn-23764",
            matcher: .asn(23764),
            label: "电信国际 CTGNet",
            shortLabel: "电信 CTG",
            category: .chinaTelecomPremium,
            detail: "中国电信国际有限公司海外精品网络 (CTGNet / AS23764)",
            isPremium: true
        ),

        // China Unicom
        BuiltInLineRule(
            id: "asn-9929",
            matcher: .asn(9929),
            label: "联通 9929 精品网",
            shortLabel: "联通 9929",
            category: .chinaUnicomPremium,
            detail: "中国联通 CUII / A 网精品骨干 (AS9929)",
            isPremium: true
        ),
        BuiltInLineRule(
            id: "asn-10099",
            matcher: .asn(10099),
            label: "联通国际 CUG",
            shortLabel: "联通 CUG",
            category: .chinaUnicomPremium,
            detail: "中国联通国际公司全球骨干网 (AS10099)",
            isPremium: true
        ),
        BuiltInLineRule(
            id: "asn-4837",
            matcher: .asn(4837),
            label: "联通 4837 骨干网",
            shortLabel: "联通 4837",
            category: .chinaUnicomBackbone,
            detail: "中国联通 China169 普通骨干与接入网 (AS4837)"
        ),
        BuiltInLineRule(
            id: "asn-4808",
            matcher: .asn(4808),
            label: "北京联通城域网",
            shortLabel: "北京联通",
            category: .chinaUnicomBackbone,
            detail: "中国联通北京分公司城域网 (AS4808)"
        ),
        BuiltInLineRule(
            id: "asn-17621",
            matcher: .asn(17621),
            label: "上海联通城域网",
            shortLabel: "上海联通",
            category: .chinaUnicomBackbone,
            detail: "中国联通上海分公司城域网 (AS17621)"
        ),
        BuiltInLineRule(
            id: "asn-17816",
            matcher: .asn(17816),
            label: "广东联通城域网",
            shortLabel: "广东联通",
            category: .chinaUnicomBackbone,
            detail: "中国联通广东分公司城域网 (AS17816)"
        ),

        // China Mobile
        BuiltInLineRule(
            id: "asn-58807",
            matcher: .asn(58807),
            label: "移动 CMIN2 精品网",
            shortLabel: "移动 CMIN2",
            category: .chinaMobilePremium,
            detail: "中国移动国际新一代精品专网 CMIN2 (AS58807)",
            isPremium: true
        ),
        BuiltInLineRule(
            id: "asn-58453",
            matcher: .asn(58453),
            label: "移动国际 CMI",
            shortLabel: "移动 CMI",
            category: .chinaMobilePremium,
            detail: "中国移动国际骨干网 (AS58453)",
            isPremium: true
        ),
        BuiltInLineRule(
            id: "asn-9808",
            matcher: .asn(9808),
            label: "移动 CMNET 骨干",
            shortLabel: "移动 CMNET",
            category: .chinaMobileBackbone,
            detail: "中国移动国内 CMNET 核心骨干网 (AS9808)"
        ),
        BuiltInLineRule(
            id: "asn-56040",
            matcher: .asn(56040),
            label: "广东移动省网",
            shortLabel: "广东移动",
            category: .chinaMobileBackbone,
            detail: "中国移动广东分公司接入网 (AS56040)"
        ),
        BuiltInLineRule(
            id: "asn-56041",
            matcher: .asn(56041),
            label: "浙江移动省网",
            shortLabel: "浙江移动",
            category: .chinaMobileBackbone,
            detail: "中国移动浙江分公司接入网 (AS56041)"
        ),
        BuiltInLineRule(
            id: "asn-56042",
            matcher: .asn(56042),
            label: "福建移动省网",
            shortLabel: "福建移动",
            category: .chinaMobileBackbone,
            detail: "中国移动福建分公司接入网 (AS56042)"
        ),
        BuiltInLineRule(
            id: "asn-56044",
            matcher: .asn(56044),
            label: "湖北移动省网",
            shortLabel: "湖北移动",
            category: .chinaMobileBackbone,
            detail: "中国移动湖北分公司接入网 (AS56044)"
        ),
        BuiltInLineRule(
            id: "asn-56045",
            matcher: .asn(56045),
            label: "江西移动省网",
            shortLabel: "江西移动",
            category: .chinaMobileBackbone,
            detail: "中国移动江西分公司接入网 (AS56045)"
        ),
        BuiltInLineRule(
            id: "asn-56046",
            matcher: .asn(56046),
            label: "江苏移动省网",
            shortLabel: "江苏移动",
            category: .chinaMobileBackbone,
            detail: "中国移动江苏分公司接入网 (AS56046)"
        ),
        BuiltInLineRule(
            id: "asn-56047",
            matcher: .asn(56047),
            label: "山东移动省网",
            shortLabel: "山东移动",
            category: .chinaMobileBackbone,
            detail: "中国移动山东分公司接入网 (AS56047)"
        ),
        BuiltInLineRule(
            id: "asn-56048",
            matcher: .asn(56048),
            label: "北京移动省网",
            shortLabel: "北京移动",
            category: .chinaMobileBackbone,
            detail: "中国移动北京分公司接入网 (AS56048)"
        ),
        BuiltInLineRule(
            id: "asn-24400",
            matcher: .asn(24400),
            label: "上海移动省网",
            shortLabel: "上海移动",
            category: .chinaMobileBackbone,
            detail: "中国移动上海分公司接入网 (AS24400)"
        ),

        // Education, Science & Broadcast
        BuiltInLineRule(
            id: "asn-4538",
            matcher: .asn(4538),
            label: "教育网 CERNET",
            shortLabel: "教育网",
            category: .eduAndGov,
            detail: "中国教育和科研计算机网 (AS4538)"
        ),
        BuiltInLineRule(
            id: "asn-23910",
            matcher: .asn(23910),
            label: "教育网 CERNET2",
            shortLabel: "CERNET2",
            category: .eduAndGov,
            detail: "中国下一代互联网示范工程核心网 (AS23910)"
        ),
        BuiltInLineRule(
            id: "asn-7497",
            matcher: .asn(7497),
            label: "科技网 CSTNET",
            shortLabel: "科技网",
            category: .eduAndGov,
            detail: "中国科学院中国科技网 (AS7497)"
        ),
        BuiltInLineRule(
            id: "asn-7641",
            matcher: .asn(7641),
            label: "中国广电 CBN",
            shortLabel: "中国广电",
            category: .eduAndGov,
            detail: "中国广播电视网络骨干网 (AS7641)"
        ),

        // HK / Macau / Taiwan
        BuiltInLineRule(
            id: "asn-3491",
            matcher: .asn(3491),
            label: "PCCW Global 骨干",
            shortLabel: "PCCW",
            category: .hkMacauTaiwan,
            detail: "电讯盈科全球骨干网 (PCCW Global / Console Connect)"
        ),
        BuiltInLineRule(
            id: "asn-4760",
            matcher: .asn(4760),
            label: "香港电讯 HKT",
            shortLabel: "HKT",
            category: .hkMacauTaiwan,
            detail: "香港电讯本地宽带及商企网络 (AS4760)"
        ),
        BuiltInLineRule(
            id: "asn-9269",
            matcher: .asn(9269),
            label: "香港宽频 HKBN",
            shortLabel: "HKBN",
            category: .hkMacauTaiwan,
            detail: "香港宽频网络 (AS9269)"
        ),
        BuiltInLineRule(
            id: "asn-9304",
            matcher: .asn(9304),
            label: "和记环球电讯 HGC",
            shortLabel: "HGC",
            category: .hkMacauTaiwan,
            detail: "香港和记环球电讯国际骨干网 (AS9304)"
        ),
        BuiltInLineRule(
            id: "asn-3462",
            matcher: .asn(3462),
            label: "中华电信 HiNet",
            shortLabel: "HiNet",
            category: .hkMacauTaiwan,
            detail: "台湾中华电信 HiNet 骨干网 (AS3462)"
        ),
        BuiltInLineRule(
            id: "asn-9924",
            matcher: .asn(9924),
            label: "台湾大哥大 TFN",
            shortLabel: "台湾固网",
            category: .hkMacauTaiwan,
            detail: "台湾固网 / 台湾大哥大骨干网 (AS9924)"
        ),
        BuiltInLineRule(
            id: "asn-4609",
            matcher: .asn(4609),
            label: "澳门电讯 CTM",
            shortLabel: "澳门 CTM",
            category: .hkMacauTaiwan,
            detail: "澳门电讯骨干网 (AS4609)"
        ),

        // International Tier-1 Backbones
        BuiltInLineRule(
            id: "asn-2914",
            matcher: .asn(2914),
            label: "NTT 国际骨干",
            shortLabel: "NTT",
            category: .internationalTier1,
            detail: "日本 NTT Global IP Network Tier-1 全球骨干 (AS2914)"
        ),
        BuiltInLineRule(
            id: "asn-1299",
            matcher: .asn(1299),
            label: "Arelion (Telia) 骨干",
            shortLabel: "Arelion",
            category: .internationalTier1,
            detail: "原 Telia Carrier 全球第一大 Tier-1 骨干网 (AS1299)"
        ),
        BuiltInLineRule(
            id: "asn-174",
            matcher: .asn(174),
            label: "Cogent 国际骨干",
            shortLabel: "Cogent",
            category: .internationalTier1,
            detail: "美国 Cogent Communications 国际骨干网 (AS174)"
        ),
        BuiltInLineRule(
            id: "asn-3356",
            matcher: .asn(3356),
            label: "Lumen (Level3) 骨干",
            shortLabel: "Lumen",
            category: .internationalTier1,
            detail: "Lumen / Level3 全球 Tier-1 骨干网 (AS3356)"
        ),
        BuiltInLineRule(
            id: "asn-3257",
            matcher: .asn(3257),
            label: "GTT 国际骨干",
            shortLabel: "GTT",
            category: .internationalTier1,
            detail: "GTT Communications Tier-1 欧美骨干网 (AS3257)"
        ),
        BuiltInLineRule(
            id: "asn-6939",
            matcher: .asn(6939),
            label: "Hurricane Electric",
            shortLabel: "HE.net",
            category: .internationalTier1,
            detail: "Hurricane Electric 全球最大对等互联网络 (AS6939)"
        ),
        BuiltInLineRule(
            id: "asn-6453",
            matcher: .asn(6453),
            label: "TATA 国际骨干",
            shortLabel: "TATA",
            category: .internationalTier1,
            detail: "Tata Communications 亚欧美海缆 Tier-1 骨干 (AS6453)"
        ),
        BuiltInLineRule(
            id: "asn-6461",
            matcher: .asn(6461),
            label: "Zayo 国际骨干",
            shortLabel: "Zayo",
            category: .internationalTier1,
            detail: "Zayo / Abovenet 欧美骨干网 (AS6461)"
        ),
        BuiltInLineRule(
            id: "asn-6762",
            matcher: .asn(6762),
            label: "Sparkle (Seabone)",
            shortLabel: "Sparkle",
            category: .internationalTier1,
            detail: "意大利电信 Sparkle 欧亚海缆骨干 (AS6762)"
        ),
        BuiltInLineRule(
            id: "asn-5511",
            matcher: .asn(5511),
            label: "Orange 国际骨干",
            shortLabel: "Orange",
            category: .internationalTier1,
            detail: "法国电信 Orange OpenTransit 骨干网 (AS5511)"
        ),
        BuiltInLineRule(
            id: "asn-3320",
            matcher: .asn(3320),
            label: "德国电信 DTAG",
            shortLabel: "DTAG",
            category: .internationalTier1,
            detail: "德国电信 Deutsche Telekom 骨干网 (AS3320)"
        ),
        BuiltInLineRule(
            id: "asn-1273",
            matcher: .asn(1273),
            label: "Vodafone 国际骨干",
            shortLabel: "Vodafone",
            category: .internationalTier1,
            detail: "Vodafone / Cable & Wireless 国际骨干 (AS1273)"
        ),
        BuiltInLineRule(
            id: "asn-2516",
            matcher: .asn(2516),
            label: "日本 KDDI 骨干",
            shortLabel: "KDDI",
            category: .internationalTier1,
            detail: "日本 KDDI 国际与本地骨干网 (AS2516)"
        ),
        BuiltInLineRule(
            id: "asn-17676",
            matcher: .asn(17676),
            label: "日本软银 SoftBank",
            shortLabel: "SoftBank",
            category: .internationalTier1,
            detail: "日本 SoftBank BB 骨干网 (AS17676)"
        ),
        BuiltInLineRule(
            id: "asn-4637",
            matcher: .asn(4637),
            label: "Telstra 国际骨干",
            shortLabel: "Telstra",
            category: .internationalTier1,
            detail: "澳洲电讯 Telstra Global 亚太骨干网 (AS4637)"
        ),
        BuiltInLineRule(
            id: "asn-7473",
            matcher: .asn(7473),
            label: "新加坡电信 Singtel",
            shortLabel: "Singtel",
            category: .internationalTier1,
            detail: "新加坡电信国际骨干网 (AS7473)"
        ),
        BuiltInLineRule(
            id: "asn-9002",
            matcher: .asn(9002),
            label: "RETN 欧亚骨干",
            shortLabel: "RETN",
            category: .internationalTier1,
            detail: "RETN 欧洲与陆缆亚欧直连骨干 (AS9002)"
        ),

        // Cloud & CDN Networks
        BuiltInLineRule(
            id: "asn-13335",
            matcher: .asn(13335),
            label: "Cloudflare 边缘网",
            shortLabel: "Cloudflare",
            category: .cloudAndCDN,
            detail: "Cloudflare 全球 Anycast CDN 与安全网络 (AS13335)"
        ),
        BuiltInLineRule(
            id: "asn-15169",
            matcher: .asn(15169),
            label: "Google 全球骨干",
            shortLabel: "Google",
            category: .cloudAndCDN,
            detail: "Google 全球自建骨干与边缘节点 (AS15169)"
        ),
        BuiltInLineRule(
            id: "asn-16509",
            matcher: .asn(16509),
            label: "AWS 亚马逊云",
            shortLabel: "AWS",
            category: .cloudAndCDN,
            detail: "Amazon Web Services 全球云骨干网 (AS16509)"
        ),
        BuiltInLineRule(
            id: "asn-8075",
            matcher: .asn(8075),
            label: "Microsoft Azure",
            shortLabel: "Azure",
            category: .cloudAndCDN,
            detail: "微软全球骨干网与 Azure 云网络 (AS8075)"
        ),
        BuiltInLineRule(
            id: "asn-45102",
            matcher: .asn(45102),
            label: "阿里云国际骨干",
            shortLabel: "阿里云",
            category: .cloudAndCDN,
            detail: "阿里云海外与精品 BGP 网络 (AS45102)"
        ),
        BuiltInLineRule(
            id: "asn-37963",
            matcher: .asn(37963),
            label: "阿里云国内 BGP",
            shortLabel: "阿里云",
            category: .cloudAndCDN,
            detail: "阿里云中国大陆多线 BGP 网络 (AS37963)"
        ),
        BuiltInLineRule(
            id: "asn-132203",
            matcher: .asn(132203),
            label: "腾讯云国际骨干",
            shortLabel: "腾讯云",
            category: .cloudAndCDN,
            detail: "腾讯云海外与全球加速骨干网 (AS132203)"
        ),
        BuiltInLineRule(
            id: "asn-45090",
            matcher: .asn(45090),
            label: "腾讯云国内 BGP",
            shortLabel: "腾讯云",
            category: .cloudAndCDN,
            detail: "腾讯云中国大陆多线 BGP 网络 (AS45090)"
        ),
        BuiltInLineRule(
            id: "asn-136907",
            matcher: .asn(136907),
            label: "华为云骨干网",
            shortLabel: "华为云",
            category: .cloudAndCDN,
            detail: "华为云全球骨干与机房网络 (AS136907)"
        ),
        BuiltInLineRule(
            id: "asn-31898",
            matcher: .asn(31898),
            label: "Oracle Cloud",
            shortLabel: "Oracle",
            category: .cloudAndCDN,
            detail: "甲骨文云全球骨干网 (AS31898)"
        ),
        BuiltInLineRule(
            id: "asn-20473",
            matcher: .asn(20473),
            label: "Vultr / Constant",
            shortLabel: "Vultr",
            category: .cloudAndCDN,
            detail: "Vultr 全球云服务器网络 (AS20473)"
        ),
        BuiltInLineRule(
            id: "asn-14061",
            matcher: .asn(14061),
            label: "DigitalOcean 云",
            shortLabel: "DigitalOcean",
            category: .cloudAndCDN,
            detail: "DigitalOcean 云数据中心网络 (AS14061)"
        ),
        BuiltInLineRule(
            id: "asn-24940",
            matcher: .asn(24940),
            label: "Hetzner 欧洲机房",
            shortLabel: "Hetzner",
            category: .cloudAndCDN,
            detail: "德国 Hetzner Online 数据中心网络 (AS24940)"
        ),
        BuiltInLineRule(
            id: "asn-16276",
            matcher: .asn(16276),
            label: "OVHcloud 骨干",
            shortLabel: "OVHcloud",
            category: .cloudAndCDN,
            detail: "法国 OVHcloud 全球骨干网 (AS16276)"
        ),
        BuiltInLineRule(
            id: "asn-54113",
            matcher: .asn(54113),
            label: "Fastly CDN",
            shortLabel: "Fastly",
            category: .cloudAndCDN,
            detail: "Fastly 全球边缘 CDN 网络 (AS54113)"
        ),
        BuiltInLineRule(
            id: "asn-20940",
            matcher: .asn(20940),
            label: "Akamai CDN",
            shortLabel: "Akamai",
            category: .cloudAndCDN,
            detail: "Akamai 全球内容分发网络 (AS20940)"
        ),
        BuiltInLineRule(
            id: "asn-38365",
            matcher: .asn(38365),
            label: "百度 BGP 网络",
            shortLabel: "百度",
            category: .cloudAndCDN,
            detail: "百度数据中心多线 BGP 网络 (AS38365)"
        ),
        BuiltInLineRule(
            id: "asn-137753",
            matcher: .asn(137753),
            label: "字节跳动网络",
            shortLabel: "字节跳动",
            category: .cloudAndCDN,
            detail: "字节跳动 / 火山引擎骨干网 (AS137753)"
        )
    ]

    // MARK: - 3. rDNS Hostname Heuristic Rules

    static let rdnsRules: [BuiltInLineRule] = [
        BuiltInLineRule(
            id: "rdns-cn2",
            matcher: .rdnsContains("cn2.chinatelecom.cn"),
            label: "电信 CN2 骨干网",
            shortLabel: "电信 CN2",
            category: .chinaTelecomPremium,
            detail: "通过反向解析域名识别为电信 CN2 节点",
            isPremium: true
        ),
        BuiltInLineRule(
            id: "rdns-163",
            matcher: .rdnsContains("163data.com.cn"),
            label: "电信 163 骨干网",
            shortLabel: "电信 163",
            category: .chinaTelecomBackbone,
            detail: "通过反向解析域名识别为中国电信 163 节点"
        ),
        BuiltInLineRule(
            id: "rdns-cmi",
            matcher: .rdnsContains("cmi.chinamobile.com"),
            label: "移动国际 CMI",
            shortLabel: "移动 CMI",
            category: .chinaMobilePremium,
            detail: "通过反向解析识别为中国移动国际节点",
            isPremium: true
        ),
        BuiltInLineRule(
            id: "rdns-ntt",
            matcher: .rdnsContains("ntt.net"),
            label: "NTT 国际骨干",
            shortLabel: "NTT",
            category: .internationalTier1,
            detail: "通过 PTR 域名识别为 NTT Global IP 路由器"
        ),
        BuiltInLineRule(
            id: "rdns-arelion",
            matcher: .rdnsContains("twelve99.net"),
            label: "Arelion (Telia) 骨干",
            shortLabel: "Arelion",
            category: .internationalTier1,
            detail: "通过 PTR 域名识别为 Arelion (AS1299) 骨干路由器"
        ),
        BuiltInLineRule(
            id: "rdns-cogent",
            matcher: .rdnsContains("cogentco.com"),
            label: "Cogent 国际骨干",
            shortLabel: "Cogent",
            category: .internationalTier1,
            detail: "通过 PTR 域名识别为 Cogent 骨干路由器"
        ),
        BuiltInLineRule(
            id: "rdns-level3",
            matcher: .rdnsContains("level3.net"),
            label: "Lumen (Level3) 骨干",
            shortLabel: "Lumen",
            category: .internationalTier1,
            detail: "通过 PTR 域名识别为 Lumen / Level3 路由器"
        ),
        BuiltInLineRule(
            id: "rdns-pccw",
            matcher: .rdnsContains("pccwbtn.net"),
            label: "PCCW Global 骨干",
            shortLabel: "PCCW",
            category: .hkMacauTaiwan,
            detail: "通过 PTR 域名识别为 PCCW Global 骨干路由器"
        ),
        BuiltInLineRule(
            id: "rdns-gtt",
            matcher: .rdnsContains("gtt.net"),
            label: "GTT 国际骨干",
            shortLabel: "GTT",
            category: .internationalTier1,
            detail: "通过 PTR 域名识别为 GTT 国际骨干路由器"
        ),
        BuiltInLineRule(
            id: "rdns-he",
            matcher: .rdnsContains("he.net"),
            label: "Hurricane Electric",
            shortLabel: "HE.net",
            category: .internationalTier1,
            detail: "通过 PTR 域名识别为 HE.net 对等路由节点"
        ),
        BuiltInLineRule(
            id: "rdns-hkix",
            matcher: .rdnsContains("hkix.net"),
            label: "HKIX 香港交换中心",
            shortLabel: "HKIX",
            category: .ixp,
            detail: "通过 PTR 域名识别为 HKIX 交换中心接口"
        ),
        BuiltInLineRule(
            id: "rdns-decix",
            matcher: .rdnsContains("de-cix.net"),
            label: "DE-CIX 交换中心",
            shortLabel: "DE-CIX",
            category: .ixp,
            detail: "通过 PTR 域名识别为 DE-CIX 交换中心接口"
        ),
        BuiltInLineRule(
            id: "rdns-equinix",
            matcher: .rdnsContains("equinix.com"),
            label: "Equinix 交换中心",
            shortLabel: "Equinix IX",
            category: .ixp,
            detail: "通过 PTR 域名识别为 Equinix 交换中心互联接口"
        ),
        BuiltInLineRule(
            id: "rdns-google",
            matcher: .rdnsContains("1e100.net"),
            label: "Google 全球骨干",
            shortLabel: "Google",
            category: .cloudAndCDN,
            detail: "通过 PTR 域名识别为 Google 边缘/骨干节点"
        ),
        BuiltInLineRule(
            id: "rdns-aws",
            matcher: .rdnsContains("amazonaws.com"),
            label: "AWS 亚马逊云",
            shortLabel: "AWS",
            category: .cloudAndCDN,
            detail: "通过 PTR 域名识别为 AWS 节点"
        ),
        BuiltInLineRule(
            id: "rdns-cf",
            matcher: .rdnsContains("cloudflare.com"),
            label: "Cloudflare 边缘网",
            shortLabel: "Cloudflare",
            category: .cloudAndCDN,
            detail: "通过 PTR 域名识别为 Cloudflare 节点"
        ),
        BuiltInLineRule(
            id: "rdns-akamai",
            matcher: .rdnsContains("akamaitechnologies.com"),
            label: "Akamai CDN",
            shortLabel: "Akamai",
            category: .cloudAndCDN,
            detail: "通过 PTR 域名识别为 Akamai CDN 节点"
        )
    ]

    /// Fast O(1) dictionary lookup for ASN rules.
    static let asnLookup: [Int: BuiltInLineRule] = {
        var dict: [Int: BuiltInLineRule] = [:]
        for rule in asnRules {
            if case .asn(let num) = rule.matcher {
                dict[num] = rule
            }
        }
        return dict
    }()

    /// Unified list for browsing & searching in the built-in Rule Library UI.
    static let allRules: [BuiltInLineRule] = cidrRules + asnRules + rdnsRules
}
