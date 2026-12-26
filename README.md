# RouteTrace (iOS)

原生 Swift + SwiftUI 打造的 iOS 路由跟踪（Traceroute）客户端，核心特性是**每一跳自动识别并彩色标注骨干网线路与归属地**，支持历史记录保存与多格式报告导出分享。

## 核心功能

1. **无需越狱的原生 iOS ICMP 路由跟踪引擎**
   - 基于 Darwin 非特权 `SOCK_DGRAM + IPPROTO_ICMP / IPPROTO_ICMPV6` 套接字实现，在普通 iPhone / iPad（Wi-Fi 与 4G/5G 蜂窝网络）上即可直接运行。
   - 支持 IPv4 / IPv6、可调最大跳数、每跳探测次数、超时时间及反向 DNS（PTR）解析。
   - 实时流式输出每跳 RTT、丢包率、抖动与 ECMP 负载均衡多 IP 提示。

2. **全跳点混合线路标注引擎（不留空白跳）**
   - **本地即时标注**：内置中国电信（CN2 GIA / CN2 GT / 163）、中国联通（AS9929 / AS4837 / CUG）、中国移动（CMIN2 / CMI / CMNET）、教育网/科技网/广电、港澳台运营商、国际 Tier-1 骨干（NTT / Arelion / Cogent / Lumen / GTT / HE / TATA / SoftBank / KDDI 等）、主流云厂商及全球核心 IXP（HKIX / DE-CIX / AMS-IX / LINX / JPIX / BBIX / Equinix 等）规则库。
   - **路径上下文综合判定**：自动结合整条路径区分 **电信 CN2 GIA**（全程 59.43 / AS4809）与 **电信 CN2 GT**（202.97 → 59.43），并生成顶部线路结论卡片与经过链路拓扑。
   - **在线混合增强 + 7 天本地缓存**：并发查询 `ipwho.is` → `api.ip.sb` → `ipinfo.io` 多源 HTTPS 接口补全 ASN、ISP 与地理归属地；断网或关闭在线查询时自动降级为本地规则与兜底公网标注。
   - **自定义规则覆盖**：支持按 CIDR、ASN 或 rDNS 域名关键词添加专属线路标注（如公司专线/自建节点）。

3. **历史记录与多格式报告导出**
   - 跟踪完成后自动本地持久化保存，支持按域名、IP、ASN、线路标签检索与状态筛选，支持一键重测。
   - 支持导出 **NextTrace 风格纯文本**、**Markdown 表格**、**JSON 原始数据** 以及 **高清路由长图卡片（PNG）**，一键复制或调用 iOS 系统分享。

## 工程结构

```text
RouteTrace/
├── RouteTrace.xcodeproj/          # 可直接用 Xcode 打开的工程文件
├── project.yml                    # XcodeGen 配置（可选）
├── RouteTrace/
│   ├── App/RouteTraceApp.swift    # SwiftUI App 入口
│   ├── Models/TraceModels.swift   # 跳点、线路标签、配置与记录模型
│   ├── Engine/
│   │   ├── CIDRMatcher.swift      # IPv4/IPv6 CIDR 前缀匹配与私网判定
│   │   ├── ICMPPacketCodec.swift  # RFC 792/4443 封包、校验和与回包解析
│   │   ├── DNSResolver.swift      # 异步正/反向 DNS 解析
│   │   └── ICMPTracerouteEngine.swift # Darwin 非特权 ICMP 探测引擎
│   ├── Annotation/
│   │   ├── BuiltInLineRules.swift # 内置国内外骨干网/Tier-1/IXP 规则库
│   │   ├── RouteLineAnnotator.swift # 多层标注引擎与 CN2 GIA/GT 判定
│   │   └── IPMetadataService.swift  # 多源 HTTPS 查询 + 本地 JSON 缓存
│   ├── Storage/
│   │   ├── TraceHistoryStore.swift # 历史记录持久化
│   │   └── CustomRuleStore.swift   # 自定义规则持久化
│   ├── Export/ReportExporter.swift # 纯文本/Markdown/JSON/PNG 长图导出
│   ├── ViewModels/TracerouteViewModel.swift
│   ├── Views/                     # 路由跟踪、历史记录、规则库、导出页
│   └── Resources/                 # Info.plist 与 Assets.xcassets
└── RouteTraceTests/
    └── RouteTraceTests.swift      # XCTest 单元测试
```

## 构建与运行指南

1. 使用 **Xcode 15 或更高版本**（macOS）双击打开 `RouteTrace.xcodeproj`。
2. 选中 `RouteTrace` Target → **Signing & Capabilities**，在 `Team` 中选择你的 Apple 开发者账号（免费个人 Apple ID 即可真机调试），如有需要可修改 `Bundle Identifier`。
3. 选择真机（推荐，iOS 16.0+）或 iOS 模拟器，按 `⌘R` 编译运行。
4. 按 `⌘U` 运行 `RouteTraceTests` 单元测试套件，验证 CIDR 匹配、ICMP 报文字节解码、CN2 GIA/GT 路径判定及报告导出。

> **提示**：部分公共 Wi-Fi 或企业防火墙可能屏蔽 ICMP 包，如遇全跳超时，可切换至蜂窝网络或另一 Wi-Fi 测试。
