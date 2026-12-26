import Foundation
import SwiftUI

/// Drives live traceroute execution, concurrent per-hop line annotation enrichment,
/// whole-path summary inference, and automatic history persistence.
@MainActor
final class TracerouteViewModel: ObservableObject {

    @Published var targetInput: String = ""
    @Published var config: TraceConfig = .default
    @Published private(set) var isTracing: Bool = false
    @Published private(set) var statusText: String = "就绪"
    @Published private(set) var resolvedTarget: ResolvedTarget?
    @Published private(set) var hops: [TraceHop] = []
    @Published private(set) var summary: RoutePathSummary = .empty
    @Published var errorMessage: String?
    @Published private(set) var lastCompletedRecord: TraceRecord?

    private let engine = ICMPTracerouteEngine()
    private let metadataService = IPMetadataService.shared
    private var historyStore: TraceHistoryStore?
    private var customRuleStore: CustomRuleStore?

    private var activeTraceTask: Task<Void, Never>?
    private var enrichmentTasks: [Int: Task<Void, Never>] = [:]
    private var currentTraceID = UUID()

    struct TracePreset: Identifiable, Sendable {
        let label: String
        let host: String
        var id: String { host }
    }

    static let quickPresets: [TracePreset] = [
        TracePreset(label: "Cloudflare", host: "1.1.1.1"),
        TracePreset(label: "Google DNS", host: "8.8.8.8"),
        TracePreset(label: "百度", host: "www.baidu.com"),
        TracePreset(label: "GitHub", host: "github.com"),
        TracePreset(label: "114DNS", host: "114.114.114.114")
    ]

    func bind(historyStore: TraceHistoryStore, customRuleStore: CustomRuleStore) {
        self.historyStore = historyStore
        self.customRuleStore = customRuleStore
    }

    // MARK: - Trace Controls

    func startTrace(customTarget: String? = nil) {
        if let customTarget {
            targetInput = customTarget
        }
        let cleaned = DNSResolver.sanitizeTargetInput(targetInput)
        guard !cleaned.isEmpty else {
            errorMessage = "请输入要跟踪的域名或 IP 地址。"
            return
        }

        stopTrace()

        let traceID = UUID()
        currentTraceID = traceID
        errorMessage = nil
        resolvedTarget = nil
        hops = []
        summary = .empty
        lastCompletedRecord = nil
        isTracing = true
        statusText = "正在解析 \(cleaned)…"

        let traceConfig = config
        let startDate = Date()

        activeTraceTask = Task { [weak self] in
            guard let self else { return }
            var destinationReached = false
            var elapsedSeconds: Double = 0

            do {
                for try await event in self.engine.trace(target: cleaned, config: traceConfig) {
                    guard self.currentTraceID == traceID, !Task.isCancelled else { break }

                    switch event {
                    case .resolved(let target):
                        self.resolvedTarget = target
                        self.statusText = "正在跟踪 \(target.ipAddress) (\(target.ipFamilyLabel))…"

                    case .hopStarted(let ttl):
                        self.ensureHopExists(ttl: ttl)
                        self.statusText = "正在探测第 \(ttl) 跳…"

                    case .probeCompleted(let ttl, let probe):
                        self.applyProbe(ttl: ttl, probe: probe, traceID: traceID, config: traceConfig)

                    case .hopCompleted(let ttl, let probes, let reached):
                        self.finalizeHop(ttl: ttl, probes: probes, reached: reached, traceID: traceID, config: traceConfig)

                    case .finished(let reached, let elapsed):
                        destinationReached = reached
                        elapsedSeconds = elapsed
                    }
                }

                guard self.currentTraceID == traceID else { return }

                // Give in-flight IP enrichment tasks a short grace window so exported/saved records are complete
                await self.waitForPendingEnrichments(timeoutSeconds: 2.5)
                guard self.currentTraceID == traceID else { return }

                self.recomputePathAnnotations(destinationReached: destinationReached)
                self.isTracing = false
                self.statusText = destinationReached
                    ? String(format: "跟踪完成 · 共 %d 跳 (%.1fs)", self.hops.count, elapsedSeconds)
                    : String(format: "跟踪结束 · 未收到终点应答 (%.1fs)", elapsedSeconds)

                if let target = self.resolvedTarget, !self.hops.isEmpty {
                    let record = TraceRecord(
                        id: UUID(),
                        createdAt: startDate,
                        targetInput: cleaned,
                        resolvedIP: target.ipAddress,
                        ipFamily: target.ipFamilyLabel,
                        config: traceConfig,
                        hops: self.hops,
                        summary: self.summary,
                        durationSeconds: elapsedSeconds
                    )
                    self.lastCompletedRecord = record
                    self.historyStore?.save(record)
                }
            } catch {
                guard self.currentTraceID == traceID else { return }
                self.isTracing = false
                self.statusText = "跟踪失败"
                self.errorMessage = error.localizedDescription
            }
        }
    }

    func stopTrace() {
        currentTraceID = UUID()
        activeTraceTask?.cancel()
        activeTraceTask = nil
        for (_, task) in enrichmentTasks {
            task.cancel()
        }
        enrichmentTasks.removeAll()
        if isTracing {
            isTracing = false
            statusText = "已手动停止"
        }
    }

    func clearResults() {
        stopTrace()
        hops = []
        resolvedTarget = nil
        summary = .empty
        lastCompletedRecord = nil
        errorMessage = nil
        statusText = "就绪"
    }

    /// Re-evaluates all hops when the user adds, toggles, or deletes custom annotation rules.
    func reapplyAnnotationRules() {
        let customRules = customRuleStore?.rules ?? []
        for idx in hops.indices {
            hops[idx].lineTag = RouteLineAnnotator.annotateHop(
                ip: hops[idx].primaryIP,
                metadata: hops[idx].metadata,
                customRules: customRules
            )
        }
        let reached = hops.contains(where: \.isDestination)
        recomputePathAnnotations(destinationReached: reached)
    }

    /// Builds an ad-hoc TraceRecord from current live hops so users can export even mid-trace or after stopping.
    func buildExportableRecord() -> TraceRecord? {
        if let completed = lastCompletedRecord {
            return completed
        }
        guard let target = resolvedTarget, !hops.isEmpty else { return nil }
        return TraceRecord(
            id: UUID(),
            createdAt: Date(),
            targetInput: target.originalInput,
            resolvedIP: target.ipAddress,
            ipFamily: target.ipFamilyLabel,
            config: config,
            hops: hops,
            summary: summary,
            durationSeconds: 0
        )
    }

    // MARK: - Live Hop Updates & Metadata Enrichment

    private func ensureHopExists(ttl: Int) {
        if hops.contains(where: { $0.ttl == ttl }) { return }
        let placeholder = TraceHop(
            ttl: ttl,
            probes: [],
            primaryIP: nil,
            alternateIPs: [],
            metadata: nil,
            lineTag: .probing,
            isDestination: false,
            isEnriching: false
        )
        hops.append(placeholder)
        hops.sort { $0.ttl < $1.ttl }
    }

    private func applyProbe(ttl: Int, probe: ProbeResult, traceID: UUID, config: TraceConfig) {
        ensureHopExists(ttl: ttl)
        guard let idx = hops.firstIndex(where: { $0.ttl == ttl }) else { return }

        hops[idx].probes.append(probe)
        if probe.status == .destinationReached {
            hops[idx].isDestination = true
        }

        if let responderIP = probe.responderIP {
            if hops[idx].primaryIP == nil {
                hops[idx].primaryIP = responderIP
                // Immediately annotate using local CIDR / special IP / custom rules with zero latency
                let hintMeta = RouteLineAnnotator.localHintMetadata(for: responderIP)
                if hops[idx].metadata == nil {
                    hops[idx].metadata = hintMeta
                }
                let customRules = customRuleStore?.rules ?? []
                hops[idx].lineTag = RouteLineAnnotator.annotateHop(
                    ip: responderIP,
                    metadata: hops[idx].metadata,
                    customRules: customRules
                )
                triggerMetadataEnrichment(ttl: ttl, ip: responderIP, traceID: traceID, config: config)
            } else if hops[idx].primaryIP != responderIP && !hops[idx].alternateIPs.contains(responderIP) {
                hops[idx].alternateIPs.append(responderIP)
            }
        }
    }

    private func finalizeHop(ttl: Int, probes: [ProbeResult], reached: Bool, traceID: UUID, config: TraceConfig) {
        guard let idx = hops.firstIndex(where: { $0.ttl == ttl }) else { return }
        hops[idx].probes = probes
        if reached {
            hops[idx].isDestination = true
        }

        if hops[idx].primaryIP == nil {
            hops[idx].lineTag = .timeout
            hops[idx].isEnriching = false
        }

        recomputePathAnnotations(destinationReached: hops.contains(where: \.isDestination))
    }

    private func triggerMetadataEnrichment(ttl: Int, ip: String, traceID: UUID, config: TraceConfig) {
        guard let idx = hops.firstIndex(where: { $0.ttl == ttl }) else { return }
        hops[idx].isEnriching = true

        enrichmentTasks[ttl]?.cancel()
        enrichmentTasks[ttl] = Task { [weak self] in
            guard let self else { return }
            let meta = await self.metadataService.lookup(
                ip: ip,
                enableOnline: config.enableOnlineLookup,
                enableRDNS: config.enableRDNS
            )
            guard self.currentTraceID == traceID, !Task.isCancelled else { return }
            guard let hopIdx = self.hops.firstIndex(where: { $0.ttl == ttl }) else { return }

            if let meta {
                self.hops[hopIdx].metadata = meta
            }
            let customRules = self.customRuleStore?.rules ?? []
            self.hops[hopIdx].lineTag = RouteLineAnnotator.annotateHop(
                ip: ip,
                metadata: self.hops[hopIdx].metadata,
                customRules: customRules
            )
            self.hops[hopIdx].isEnriching = false
            self.enrichmentTasks[ttl] = nil

            self.recomputePathAnnotations(destinationReached: self.hops.contains(where: \.isDestination))
        }
    }

    private func recomputePathAnnotations(destinationReached: Bool) {
        hops = RouteLineAnnotator.refinePathAnnotations(hops)
        summary = RouteLineAnnotator.summarizePath(hops: hops, destinationReached: destinationReached)
    }

    private func waitForPendingEnrichments(timeoutSeconds: Double) async {
        let pending = Array(enrichmentTasks.values)
        guard !pending.isEmpty else { return }

        await withTaskGroup(of: Void.self) { group in
            group.addTask {
                for task in pending {
                    _ = await task.value
                }
            }
            group.addTask {
                try? await Task.sleep(nanoseconds: UInt64(timeoutSeconds * 1_000_000_000))
            }
            _ = await group.next()
            group.cancelAll()
        }
    }
}
