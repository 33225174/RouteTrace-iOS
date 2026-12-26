import Foundation
import SwiftUI
import UIKit

enum ReportExportFormat: String, CaseIterable, Identifiable {
    case plainText = "纯文本"
    case markdown = "Markdown"
    case json = "JSON"
    case image = "长图卡片"

    var id: String { rawValue }
}

/// Formats completed traceroute records into NextTrace-style plain text, Markdown, JSON, or shareable PNG cards.
enum ReportExporter {

    private static let dateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return df
    }()

    // MARK: - 1. Plain Text (NextTrace / BestTrace Style)

    static func formatPlainText(_ record: TraceRecord) -> String {
        var lines: [String] = []
        lines.append("==================================================================")
        lines.append("RouteTrace 路由跟踪报告")
        lines.append("目标主机: \(record.targetInput) (\(record.resolvedIP)) [\(record.ipFamily)]")
        lines.append("测试时间: \(dateFormatter.string(from: record.createdAt))")
        lines.append("线路结论: \(record.summary.headline) [\(record.summary.qualityTier.badgeText)]")
        if !record.summary.carrierChain.isEmpty {
            lines.append("经过链路: \(record.summary.carrierChain.joined(separator: " → "))")
        }
        let finalRTTText = record.summary.finalRTTMs.map { String(format: "%.1f ms", $0) } ?? "未到达"
        let destLossText = record.summary.destinationReached
            ? String(format: "%.0f%%", record.summary.effectiveLossPercent)
            : "未到达"
        let hiddenNote = record.summary.hiddenHopCount > 0 ? " (含 \(record.summary.hiddenHopCount) 个禁 Ping 跳)" : ""
        lines.append("总计跳数: \(record.summary.totalHops) 跳 (有效 \(record.summary.respondedHops) 跳)\(hiddenNote) | 终点延迟: \(finalRTTText) | 终点丢包: \(destLossText)")
        for note in record.summary.diagnosticNotes {
            lines.append("链路诊断: \(note)")
        }
        lines.append("------------------------------------------------------------------")

        let ipColWidth = max(16, record.hops.compactMap { $0.primaryIP?.count }.max() ?? 16)
        for hop in record.hops {
            let ttlStr = String(format: "%2d", hop.ttl)
            let rawIP = hop.primaryIP ?? "*"
            let ipStr = rawIP.count >= ipColWidth
                ? rawIP
                : rawIP + String(repeating: " ", count: ipColWidth - rawIP.count)
            let tagStr = "[\(hop.lineTag.label)]"
            let rttStr = hop.probes.map(\.formattedRTT).joined(separator: " / ")
            let asnStr = hop.metadata?.formattedASN ?? "-"
            let locStr = hop.formattedLocation
            let destMark = hop.isDestination ? " ★终点" : ""
            let rateMark = (hop.isRateLimitedHint == true) ? " (ICMP限速)" : ""
            lines.append("\(ttlStr)  \(ipStr)  \(tagStr)  (\(asnStr))  \(locStr)  | \(rttStr)\(rateMark)\(destMark)")
            if let rdns = hop.metadata?.rdns, !rdns.isEmpty {
                lines.append("    ↳ rDNS: \(rdns)")
            }
        }

        lines.append("==================================================================")
        return lines.joined(separator: "\n")
    }

    // MARK: - 2. Markdown Table

    static func formatMarkdown(_ record: TraceRecord) -> String {
        var lines: [String] = []
        lines.append("# RouteTrace 路由跟踪报告")
        lines.append("")
        lines.append("- **目标主机**: `\(record.targetInput)` (`\(record.resolvedIP)` · \(record.ipFamily))")
        lines.append("- **测试时间**: \(dateFormatter.string(from: record.createdAt))")
        lines.append("- **线路判定**: **\(record.summary.headline)**（\(record.summary.qualityTier.badgeText)）")
        let destLossText = record.summary.destinationReached
            ? String(format: "%.0f%%", record.summary.effectiveLossPercent)
            : "未到达"
        let finalRTTText = record.summary.finalRTTMs.map { String(format: "%.1f ms", $0) } ?? "未到达"
        lines.append("- **终点指标**: 延迟 `\(finalRTTText)` · 终点丢包 `\(destLossText)`（有效 \(record.summary.respondedHops)/\(record.summary.totalHops) 跳）")
        if !record.summary.carrierChain.isEmpty {
            lines.append("- **链路拓扑**: \(record.summary.carrierChain.joined(separator: " → "))")
        }
        if !record.summary.diagnosticNotes.isEmpty {
            lines.append("- **链路诊断**: \(record.summary.diagnosticNotes.joined(separator: "；"))")
        }
        lines.append("")
        lines.append("| 跳数 | IP 地址 | 线路标注 | ASN | 归属地 | 平均延迟 | 丢包/状态 | rDNS |")
        lines.append("|---:|---|---|---|---|---:|---:|---|")

        for hop in record.hops {
            let ip = hop.primaryIP ?? "*"
            let tag = hop.lineTag.label
            let asn = hop.metadata?.formattedASN ?? "-"
            let loc = hop.formattedLocation
            let avg = hop.formattedAvgRTT
            let loss: String
            if hop.isAllTimeout {
                loss = "禁Ping"
            } else if hop.isRateLimitedHint == true {
                loss = String(format: "限速 %.0f%%", hop.packetLossPercent)
            } else {
                loss = String(format: "%.0f%%", hop.packetLossPercent)
            }
            let rdns = hop.metadata?.rdns ?? "-"
            lines.append("| \(hop.ttl) | `\(ip)` | **\(tag)** | \(asn) | \(loc) | \(avg) | \(loss) | `\(rdns)` |")
        }

        return lines.joined(separator: "\n")
    }

    // MARK: - 3. Pretty JSON

    static func formatJSON(_ record: TraceRecord) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(record),
              let str = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return str
    }

    // MARK: - 4. High-Res Shareable Card Image (iOS 16+ ImageRenderer)

    @MainActor
    static func renderCardImage(for record: TraceRecord) -> UIImage? {
        let cardView = PrintableTraceCardView(record: record)
        let renderer = ImageRenderer(content: cardView)
        renderer.scale = 2.0
        return renderer.uiImage
    }

    /// Writes rendered PNG image to a temporary URL suitable for ShareLink / AirDrop / Save Image.
    @MainActor
    static func exportImageFileURL(for record: TraceRecord) -> URL? {
        guard let image = renderCardImage(for: record),
              let pngData = image.pngData() else {
            return nil
        }
        let safeHost = record.targetInput.replacingOccurrences(of: "[^a-zA-Z0-9.-]", with: "_", options: .regularExpression)
        let filename = "RouteTrace_\(safeHost)_\(Int(record.createdAt.timeIntervalSince1970)).png"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
        try? pngData.write(to: url, options: [.atomic])
        return url
    }
}

/// Clean high-contrast visual report card rendered to PNG via ImageRenderer.
struct PrintableTraceCardView: View {
    let record: TraceRecord

    private var formattedDate: String {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd HH:mm"
        return df.string(from: record.createdAt)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Header
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Image(systemName: "point.topleft.down.curvedto.point.bottomright.up.fill")
                            .foregroundColor(Color(red: 0.11, green: 0.46, blue: 0.88))
                        Text("RouteTrace 路由报告")
                            .font(.headline.bold())
                    }
                    Text("\(record.targetInput)  (\(record.resolvedIP))")
                        .font(.system(.subheadline, design: .monospaced))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                Spacer()
                Text(formattedDate)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            // Route Summary Banner
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(record.summary.headline)
                        .font(.subheadline.bold())
                    Spacer()
                    Text(record.summary.qualityTier.badgeText)
                        .font(.caption2.bold())
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(record.summary.qualityTier.tintColor.opacity(0.16))
                        .foregroundColor(record.summary.qualityTier.tintColor)
                        .clipShape(Capsule())
                }
                if !record.summary.carrierChain.isEmpty {
                    Text(record.summary.carrierChain.joined(separator: " → "))
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                if let firstNote = record.summary.diagnosticNotes.first {
                    Text(firstNote)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }
            .padding(12)
            .background(Color(uiColor: .secondarySystemBackground))
            .clipShape(RoundedRectangle(cornerRadius: 12))

            // Hops Table
            VStack(spacing: 6) {
                ForEach(record.hops) { hop in
                    HStack(spacing: 8) {
                        Text("\(hop.ttl)")
                            .font(.system(.caption, design: .monospaced).bold())
                            .frame(width: 24, alignment: .trailing)
                            .foregroundColor(.secondary)

                        Text(hop.lineTag.shortLabel)
                            .font(.caption2.bold())
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(hop.lineTag.category.badgeColor.opacity(0.16))
                            .foregroundColor(hop.lineTag.category.badgeColor)
                            .clipShape(Capsule())
                            .frame(minWidth: 74, alignment: .leading)

                        VStack(alignment: .leading, spacing: 1) {
                            Text(hop.primaryIP ?? "* * *")
                                .font(.system(.caption, design: .monospaced).weight(.medium))
                                .lineLimit(1)
                                .minimumScaleFactor(0.72)
                            Text(hop.formattedLocation + (hop.metadata?.formattedASN.map { " · \($0)" } ?? ""))
                                .font(.system(size: 10))
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                        }

                        Spacer(minLength: 4)

                        Text(hop.formattedAvgRTT)
                            .font(.system(.caption, design: .monospaced).bold())
                            .foregroundColor(hop.isAllTimeout ? .secondary : .primary)
                    }
                    .padding(.vertical, 4)
                    Divider()
                }
            }
        }
        .padding(18)
        .frame(width: 460)
        .background(Color(uiColor: .systemBackground))
    }
}
