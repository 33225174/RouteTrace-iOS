import SwiftUI
import UIKit

// MARK: - Prominent Per-Hop Colored Line Badge

struct RouteLineBadgeView: View {
    let tag: RouteLineTag
    var compact: Bool = false

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: tag.category.symbolName)
                .font(.system(size: compact ? 9 : 10, weight: .semibold))
            Text(compact ? tag.shortLabel : tag.label)
                .font(.system(size: compact ? 11 : 12, weight: .semibold))
                .lineLimit(1)
        }
        .padding(.horizontal, compact ? 7 : 9)
        .padding(.vertical, compact ? 3 : 4)
        .background(tag.category.badgeColor.opacity(tag.isPremium ? 0.20 : 0.14))
        .foregroundColor(tag.category.badgeColor)
        .overlay(
            Capsule()
                .strokeBorder(tag.category.badgeColor.opacity(tag.isPremium ? 0.45 : 0.22), lineWidth: 0.75)
        )
        .clipShape(Capsule())
    }
}

// MARK: - Whole-Path Summary Card

struct RouteSummaryCardView: View {
    let summary: RoutePathSummary
    let resolvedTarget: ResolvedTarget?
    let isTracing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(summary.headline)
                        .font(.headline)
                        .foregroundColor(.primary)
                    Text(summary.subtitle)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Text(summary.qualityTier.badgeText)
                    .font(.caption2.bold())
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(summary.qualityTier.tintColor.opacity(0.16))
                    .foregroundColor(summary.qualityTier.tintColor)
                    .clipShape(Capsule())
            }

            if !summary.carrierChain.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        ForEach(summary.carrierChain.indices, id: \.self) { idx in
                            if idx > 0 {
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundColor(.secondary.opacity(0.7))
                            }
                            Text(summary.carrierChain[idx])
                                .font(.caption2.weight(.medium))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(Color(uiColor: .tertiarySystemBackground))
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                        }
                    }
                }
            }

            Divider()

            HStack(spacing: 12) {
                metricItem(title: "总跳数", value: "\(summary.totalHops) 跳")
                Spacer()
                metricItem(
                    title: "终点延迟",
                    value: summary.finalRTTMs.map { String(format: "%.1f ms", $0) } ?? (isTracing ? "探测中" : "-")
                )
                Spacer()
                metricItem(
                    title: "终点丢包",
                    value: summary.destinationReached
                        ? String(format: "%.0f%%", summary.effectiveLossPercent)
                        : (isTracing ? "探测中" : "未到达"),
                    valueColor: summary.destinationReached
                        ? (summary.effectiveLossPercent == 0 ? .green : .orange)
                        : .secondary
                )
                if let resolvedTarget {
                    Spacer()
                    metricItem(title: "协议", value: "ICMP\(resolvedTarget.isIPv6 ? "v6" : "v4")")
                }
            }

            if !summary.diagnosticNotes.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(summary.diagnosticNotes, id: \.self) { note in
                        let isWarning = note.contains("突增") || note.contains("真实丢包")
                        HStack(alignment: .top, spacing: 5) {
                            Image(systemName: isWarning ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                                .font(.system(size: 10))
                                .foregroundColor(isWarning ? .orange : .green)
                                .padding(.top, 2)
                            Text(note)
                                .font(.caption2)
                                .foregroundColor(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(.top, 2)
            }
        }
        .padding(14)
        .background(Color(uiColor: .secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(summary.qualityTier.tintColor.opacity(0.22), lineWidth: 1)
        )
    }

    private func metricItem(title: String, value: String, valueColor: Color = .primary) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundColor(.secondary)
            Text(value)
                .font(.system(.caption, design: .monospaced).bold())
                .foregroundColor(valueColor)
        }
    }
}

// MARK: - Single Hop Timeline Row

struct HopRowView: View {
    let hop: TraceHop
    let isFirst: Bool
    let isLast: Bool

    private var nodeColor: Color {
        if hop.isDestination {
            return .green
        }
        if hop.isAllTimeout {
            return .secondary.opacity(0.5)
        }
        return hop.lineTag.category.badgeColor
    }

    private var rttColor: Color {
        guard let avg = hop.avgRTTMs else { return .secondary }
        if avg < 60 { return .green }
        if avg < 160 { return .orange }
        return .red
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            // Timeline indicator column
            VStack(spacing: 0) {
                Rectangle()
                    .fill(isFirst ? Color.clear : Color.secondary.opacity(0.25))
                    .frame(width: 2, height: 10)

                ZStack {
                    Circle()
                        .fill(nodeColor.opacity(0.18))
                        .frame(width: 28, height: 28)
                    Text("\(hop.ttl)")
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundColor(hop.isAllTimeout ? .secondary : nodeColor)
                }

                Rectangle()
                    .fill(isLast ? Color.clear : Color.secondary.opacity(0.25))
                    .frame(width: 2)
                    .frame(maxHeight: .infinity)
            }
            .frame(width: 28)

            // Main hop content card
            VStack(alignment: .leading, spacing: 7) {
                // Row 1: Prominent Line Annotation Tag + Destination badge + Avg RTT
                HStack(alignment: .center, spacing: 6) {
                    RouteLineBadgeView(tag: hop.lineTag)

                    if hop.isDestination {
                        Label("终点", systemImage: "flag.checkered")
                            .font(.caption2.bold())
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(Color.green.opacity(0.16))
                            .foregroundColor(.green)
                            .clipShape(Capsule())
                    }

                    if hop.isEnriching {
                        ProgressView()
                            .scaleEffect(0.65)
                    }

                    Spacer(minLength: 4)

                    Text(hop.formattedAvgRTT)
                        .font(.system(.subheadline, design: .monospaced).bold())
                        .foregroundColor(rttColor)
                }

                // Row 2: IP Address + ASN Pill
                HStack(spacing: 6) {
                    Text(hop.primaryIP ?? "* * *")
                        .font(.system(.subheadline, design: .monospaced).weight(.medium))
                        .foregroundColor(hop.isAllTimeout ? .secondary : .primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)

                    if let asnText = hop.metadata?.formattedASN {
                        Text(asnText)
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color(uiColor: .tertiarySystemFill))
                            .foregroundColor(.secondary)
                            .clipShape(RoundedRectangle(cornerRadius: 5))
                    }

                    if !hop.alternateIPs.isEmpty {
                        Text("+\(hop.alternateIPs.count) ECMP")
                            .font(.system(size: 10, weight: .medium))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Color.purple.opacity(0.12))
                            .foregroundColor(.purple)
                            .clipShape(RoundedRectangle(cornerRadius: 5))
                    }
                }

                // Row 3: Geo Location & rDNS
                HStack(spacing: 6) {
                    Image(systemName: "mappin.and.ellipse")
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                    Text(hop.formattedLocation)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(1)

                    if hop.packetLossPercent > 0 && !hop.isAllTimeout {
                        Spacer(minLength: 4)
                        if hop.isRateLimitedHint == true {
                            Text(String(format: "限速 %.0f%%", hop.packetLossPercent))
                                .font(.caption2.weight(.medium))
                                .foregroundColor(.secondary)
                        } else {
                            Text(String(format: "丢包 %.0f%%", hop.packetLossPercent))
                                .font(.caption2.bold())
                                .foregroundColor(.orange)
                        }
                    }
                }

                if let rdns = hop.metadata?.rdns, !rdns.isEmpty {
                    Text(rdns)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.secondary.opacity(0.85))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                // Row 4: Per-probe RTT pills
                if !hop.probes.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(hop.probes) { probe in
                            Text(probe.formattedRTT)
                                .font(.system(size: 10, weight: .medium, design: .monospaced))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(
                                    probe.rttMs == nil
                                        ? Color.secondary.opacity(0.10)
                                        : Color(uiColor: .tertiarySystemBackground)
                                )
                                .foregroundColor(probe.rttMs == nil ? .secondary : .primary)
                                .clipShape(RoundedRectangle(cornerRadius: 5))
                        }
                    }
                }
            }
            .padding(12)
            .background(Color(uiColor: .secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .padding(.bottom, 8)
        }
    }
}

// MARK: - Hop Detail Inspector Sheet

struct HopDetailSheet: View {
    let hop: TraceHop
    @Environment(\.dismiss) private var dismiss
    @State private var copiedFeedback = false

    var body: some View {
        NavigationStack {
            List {
                Section("线路标注详情") {
                    HStack {
                        Text("线路标签")
                        Spacer()
                        RouteLineBadgeView(tag: hop.lineTag)
                    }
                    LabeledContent("所属分组", value: hop.lineTag.category.displayGroupName)
                    LabeledContent("命中依据", value: hop.lineTag.matchReason)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("线路说明")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        Text(hop.lineTag.detail)
                            .font(.subheadline)
                    }
                    .padding(.vertical, 2)
                }

                Section("节点网络信息") {
                    HStack {
                        Text("IP 地址")
                        Spacer()
                        Text(hop.primaryIP ?? "无响应")
                            .font(.system(.subheadline, design: .monospaced))
                        if let ip = hop.primaryIP {
                            Button {
                                UIPasteboard.general.string = ip
                                copiedFeedback = true
                                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                                    copiedFeedback = false
                                }
                            } label: {
                                Image(systemName: copiedFeedback ? "checkmark.circle.fill" : "doc.on.doc")
                                    .foregroundColor(copiedFeedback ? .green : .accentColor)
                            }
                            .buttonStyle(.borderless)
                        }
                    }

                    if !hop.alternateIPs.isEmpty {
                        LabeledContent("ECMP 负载均衡节点", value: hop.alternateIPs.joined(separator: ", "))
                    }
                    LabeledContent("ASN 自治系统", value: hop.metadata?.formattedASN ?? "未知")
                    LabeledContent("运营商 / 组织", value: hop.metadata?.asOrg ?? hop.metadata?.isp ?? "未知")
                    LabeledContent("地理位置", value: hop.formattedLocation)
                    LabeledContent("反向 DNS (PTR)", value: hop.metadata?.rdns ?? "无记录")
                    if let source = hop.metadata?.source {
                        LabeledContent("数据来源", value: source.rawValue)
                    }
                }

                Section("探测延迟统计") {
                    LabeledContent(
                        "丢包率",
                        value: hop.isAllTimeout
                            ? "100% (禁 Ping / 无响应)"
                            : (hop.isRateLimitedHint == true
                                ? String(format: "%.0f%% (ICMP 限速，非真实丢包)", hop.packetLossPercent)
                                : String(format: "%.0f%%", hop.packetLossPercent))
                    )
                    LabeledContent("最小延迟", value: hop.minRTTMs.map { String(format: "%.2f ms", $0) } ?? "-")
                    LabeledContent("平均延迟", value: hop.avgRTTMs.map { String(format: "%.2f ms", $0) } ?? "-")
                    LabeledContent("最大延迟", value: hop.maxRTTMs.map { String(format: "%.2f ms", $0) } ?? "-")
                    LabeledContent("抖动 (Jitter)", value: hop.jitterMs.map { String(format: "%.2f ms", $0) } ?? "-")

                    ForEach(hop.probes) { probe in
                        HStack {
                            Text("探测 #\(probe.index + 1)")
                            Spacer()
                            if let responder = probe.responderIP {
                                Text(responder)
                                    .font(.system(.caption, design: .monospaced))
                                    .foregroundColor(.secondary)
                            }
                            Text(probe.formattedRTT)
                                .font(.system(.subheadline, design: .monospaced).bold())
                                .frame(minWidth: 68, alignment: .trailing)
                        }
                    }
                }
            }
            .navigationTitle("第 \(hop.ttl) 跳详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}
