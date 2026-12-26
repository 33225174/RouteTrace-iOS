import SwiftUI

struct HistoryView: View {
    @EnvironmentObject private var historyStore: TraceHistoryStore
    let onRerunTarget: (String) -> Void

    @State private var searchText = ""
    @State private var selectedFilter: HistoryFilter = .all
    @State private var showClearConfirm = false

    enum HistoryFilter: String, CaseIterable, Identifiable {
        case all = "全部"
        case premium = "精品线路"
        case reached = "已到达"
        case hasLoss = "含丢包"

        var id: String { rawValue }
    }

    private var filteredRecords: [TraceRecord] {
        historyStore.records.filter { record in
            let matchesFilter: Bool
            switch selectedFilter {
            case .all:
                matchesFilter = true
            case .premium:
                matchesFilter = record.summary.qualityTier == .premium
            case .reached:
                matchesFilter = record.summary.destinationReached
            case .hasLoss:
                matchesFilter = record.summary.effectiveLossPercent > 0 || !record.summary.destinationReached
            }

            guard matchesFilter else { return false }

            let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !query.isEmpty else { return true }

            if record.targetInput.lowercased().contains(query)
                || record.resolvedIP.lowercased().contains(query)
                || record.summary.headline.lowercased().contains(query) {
                return true
            }
            return record.hops.contains { hop in
                hop.lineTag.label.lowercased().contains(query)
                    || (hop.primaryIP?.lowercased().contains(query) ?? false)
                    || (hop.metadata?.formattedASN?.lowercased().contains(query) ?? false)
            }
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Filter bar
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(HistoryFilter.allCases) { filter in
                            Button {
                                selectedFilter = filter
                            } label: {
                                Text(filter.rawValue)
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(selectedFilter == filter ? Color.accentColor : Color(uiColor: .secondarySystemGroupedBackground))
                                    .foregroundColor(selectedFilter == filter ? .white : .primary)
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                }
                .background(Color(uiColor: .systemGroupedBackground))

                if filteredRecords.isEmpty {
                    emptyHistoryView
                } else {
                    List {
                        ForEach(filteredRecords) { record in
                            NavigationLink {
                                HistoryDetailView(record: record, onRerunTarget: onRerunTarget)
                            } label: {
                                HistoryRecordRow(record: record)
                            }
                        }
                        .onDelete { offsets in
                            let idsToDelete = offsets.map { filteredRecords[$0].id }
                            for id in idsToDelete {
                                historyStore.delete(id: id)
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .navigationTitle("历史记录")
            .searchable(text: $searchText, prompt: "搜索域名、IP、线路标签或 ASN")
            .toolbar {
                if !historyStore.records.isEmpty {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button("清空", role: .destructive) {
                            showClearConfirm = true
                        }
                    }
                }
            }
            .confirmationDialog("确定清空全部历史记录？", isPresented: $showClearConfirm, titleVisibility: .visible) {
                Button("清空全部", role: .destructive) {
                    historyStore.clearAll()
                }
                Button("取消", role: .cancel) {}
            }
        }
    }

    private var emptyHistoryView: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "clock.arrow.circlepath")
                .font(.system(size: 40))
                .foregroundColor(.secondary.opacity(0.6))
            Text(historyStore.records.isEmpty ? "暂无跟踪记录" : "没有匹配的历史记录")
                .font(.headline)
                .foregroundColor(.secondary)
            Text(historyStore.records.isEmpty ? "完成路由跟踪后会自动保存在这里，支持随时回看与导出分享。" : "尝试更换搜索关键词或筛选条件。")
                .font(.caption)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(uiColor: .systemGroupedBackground))
    }
}

private struct HistoryRecordRow: View {
    let record: TraceRecord

    private var formattedTime: String {
        let df = DateFormatter()
        df.dateFormat = "MM-dd HH:mm"
        return df.string(from: record.createdAt)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(record.targetInput)
                    .font(.headline)
                    .lineLimit(1)
                Spacer()
                Text(formattedTime)
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }

            HStack(spacing: 6) {
                Text(record.resolvedIP)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundColor(.secondary)
                Text("·")
                    .foregroundColor(.secondary)
                Text("\(record.summary.totalHops) 跳")
                    .font(.caption)
                    .foregroundColor(.secondary)
                if let rtt = record.summary.finalRTTMs {
                    Text("·")
                        .foregroundColor(.secondary)
                    Text(String(format: "%.1f ms", rtt))
                        .font(.system(.caption, design: .monospaced).bold())
                        .foregroundColor(.primary)
                }
            }

            HStack(spacing: 6) {
                Text(record.summary.headline)
                    .font(.caption.bold())
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(record.summary.qualityTier.tintColor.opacity(0.15))
                    .foregroundColor(record.summary.qualityTier.tintColor)
                    .clipShape(Capsule())

                if !record.summary.carrierChain.isEmpty {
                    Text(record.summary.carrierChain.prefix(3).joined(separator: " → "))
                        .font(.caption2)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

struct HistoryDetailView: View {
    let record: TraceRecord
    let onRerunTarget: (String) -> Void

    @State private var selectedHop: TraceHop?
    @State private var showExportSheet = false

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                RouteSummaryCardView(
                    summary: record.summary,
                    resolvedTarget: ResolvedTarget(
                        originalInput: record.targetInput,
                        ipAddress: record.resolvedIP,
                        isIPv6: record.ipFamily == "IPv6"
                    ),
                    isTracing: false
                )

                Button {
                    onRerunTarget(record.targetInput)
                } label: {
                    Label("重新跟踪 \(record.targetInput)", systemImage: "arrow.clockwise")
                        .font(.subheadline.bold())
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.borderedProminent)

                LazyVStack(spacing: 0) {
                    let firstID = record.hops.first?.id
                    let lastID = record.hops.last?.id
                    ForEach(record.hops) { hop in
                        Button {
                            selectedHop = hop
                        } label: {
                            HopRowView(
                                hop: hop,
                                isFirst: hop.id == firstID,
                                isLast: hop.id == lastID
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(16)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle(record.targetInput)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    showExportSheet = true
                } label: {
                    Image(systemName: "square.and.arrow.up")
                }
            }
        }
        .sheet(item: $selectedHop) { hop in
            HopDetailSheet(hop: hop)
        }
        .sheet(isPresented: $showExportSheet) {
            ExportReportSheet(record: record)
        }
    }
}
