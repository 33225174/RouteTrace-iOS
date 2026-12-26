import SwiftUI

struct TraceView: View {
    @EnvironmentObject private var viewModel: TracerouteViewModel

    @FocusState private var isInputFocused: Bool
    @State private var selectedHop: TraceHop?
    @State private var showConfigSheet = false
    @State private var exportRecord: TraceRecord?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    inputSection
                    presetStrip

                    if let error = viewModel.errorMessage {
                        errorBanner(error)
                    }

                    if !viewModel.hops.isEmpty {
                        RouteSummaryCardView(
                            summary: viewModel.summary,
                            resolvedTarget: viewModel.resolvedTarget,
                            isTracing: viewModel.isTracing
                        )

                        hopsTimelineSection
                    } else if !viewModel.isTracing {
                        emptyStateView
                    } else {
                        probingPlaceholder
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("RouteTrace")
            .toolbar {
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    if !viewModel.hops.isEmpty {
                        Button {
                            exportRecord = viewModel.buildExportableRecord()
                        } label: {
                            Image(systemName: "square.and.arrow.up")
                        }
                        .accessibilityLabel("导出报告")
                    }

                    Button {
                        showConfigSheet = true
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                    }
                    .accessibilityLabel("探测设置")
                }
            }
            .sheet(item: $selectedHop) { hop in
                HopDetailSheet(hop: hop)
            }
            .sheet(isPresented: $showConfigSheet) {
                TraceConfigSheet(config: $viewModel.config)
            }
            .sheet(item: $exportRecord) { record in
                ExportReportSheet(record: record)
            }
            .onReceive(NotificationCenter.default.publisher(for: .routeTraceRerunTarget)) { note in
                if let target = note.object as? String {
                    isInputFocused = false
                    viewModel.startTrace(customTarget: target)
                }
            }
        }
    }

    // MARK: - Subviews

    private var inputSection: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundColor(.secondary)
                    TextField("输入域名或 IP（如 1.1.1.1 / github.com）", text: $viewModel.targetInput)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.go)
                        .focused($isInputFocused)
                        .onSubmit {
                            isInputFocused = false
                            viewModel.startTrace()
                        }

                    if !viewModel.targetInput.isEmpty {
                        Button {
                            viewModel.targetInput = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundColor(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(Color(uiColor: .secondarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                Button {
                    isInputFocused = false
                    if viewModel.isTracing {
                        viewModel.stopTrace()
                    } else {
                        viewModel.startTrace()
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: viewModel.isTracing ? "stop.fill" : "play.fill")
                            .font(.system(size: 13, weight: .bold))
                        Text(viewModel.isTracing ? "停止" : "跟踪")
                            .font(.subheadline.bold())
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(viewModel.isTracing ? Color.red : Color.accentColor)
                    .foregroundColor(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }

            // Live status strip
            HStack(spacing: 8) {
                Circle()
                    .fill(viewModel.isTracing ? Color.green : (viewModel.hops.isEmpty ? Color.secondary.opacity(0.4) : Color.accentColor))
                    .frame(width: 7, height: 7)
                Text(viewModel.statusText)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                Spacer()
                if !viewModel.hops.isEmpty && !viewModel.isTracing {
                    Button("清空") {
                        viewModel.clearResults()
                    }
                    .font(.caption.weight(.medium))
                }
            }
            .padding(.horizontal, 4)
        }
    }

    private var presetStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(TracerouteViewModel.quickPresets) { preset in
                    Button {
                        isInputFocused = false
                        viewModel.startTrace(customTarget: preset.host)
                    } label: {
                        HStack(spacing: 4) {
                            Text(preset.label)
                                .font(.caption.weight(.semibold))
                            Text(preset.host)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(.secondary)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color(uiColor: .secondarySystemGroupedBackground))
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundColor(.orange)
            Text(message)
                .font(.caption)
                .foregroundColor(.primary)
            Spacer()
        }
        .padding(12)
        .background(Color.orange.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var hopsTimelineSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("逐跳线路标注")
                    .font(.subheadline.bold())
                    .foregroundColor(.secondary)
                Spacer()
                Text("点击任意跳点查看详情")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal, 4)

            LazyVStack(spacing: 0) {
                let firstID = viewModel.hops.first?.id
                let lastID = viewModel.hops.last?.id
                ForEach(viewModel.hops) { hop in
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
    }

    private var probingPlaceholder: some View {
        VStack(spacing: 12) {
            ProgressView()
                .scaleEffect(1.2)
            Text(viewModel.statusText)
                .font(.subheadline)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
    }

    private var emptyStateView: some View {
        VStack(spacing: 16) {
            Image(systemName: "point.topleft.down.curvedto.point.bottomright.up")
                .font(.system(size: 44))
                .foregroundColor(.accentColor.opacity(0.85))
                .padding(.top, 16)

            VStack(spacing: 6) {
                Text("全跳点线路智能标注")
                    .font(.headline)
                Text("基于 iOS 原生 ICMP 探测，实时识别并标注每一跳的运营商骨干网、精品线路、IXP 交换中心与地理归属。")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12)
            }

            // Highlight supported route badges
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    samplePill("电信 CN2 GIA", color: RouteLineCategory.chinaTelecomPremium.badgeColor)
                    samplePill("联通 9929", color: RouteLineCategory.chinaUnicomPremium.badgeColor)
                    samplePill("移动 CMIN2", color: RouteLineCategory.chinaMobilePremium.badgeColor)
                }
                HStack(spacing: 8) {
                    samplePill("电信 163", color: RouteLineCategory.chinaTelecomBackbone.badgeColor)
                    samplePill("NTT / Arelion", color: RouteLineCategory.internationalTier1.badgeColor)
                    samplePill("HKIX / DE-CIX", color: RouteLineCategory.ixp.badgeColor)
                }
            }
            .padding(.bottom, 12)
        }
        .frame(maxWidth: .infinity)
        .padding(20)
        .background(Color(uiColor: .secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func samplePill(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption2.bold())
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(color.opacity(0.14))
            .foregroundColor(color)
            .clipShape(Capsule())
    }
}

// MARK: - Trace Config Sheet

struct TraceConfigSheet: View {
    @Binding var config: TraceConfig
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("探测参数") {
                    Stepper("最大跳数：\(config.maxHops) 跳", value: $config.maxHops, in: 5...64)
                    Stepper("每跳发包数：\(config.probesPerHop) 次", value: $config.probesPerHop, in: 1...5)

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("单次探测超时")
                            Spacer()
                            Text(String(format: "%.1f 秒", config.timeoutSeconds))
                                .font(.system(.subheadline, design: .monospaced))
                                .foregroundColor(.secondary)
                        }
                        Slider(value: $config.timeoutSeconds, in: 0.5...4.0, step: 0.5)
                    }

                    Picker("IP 协议偏好", selection: $config.ipVersion) {
                        ForEach(IPVersionPreference.allCases) { pref in
                            Text(pref.displayName).tag(pref)
                        }
                    }
                }

                Section {
                    Toggle("启用在线 ASN 与归属地查询", isOn: $config.enableOnlineLookup)
                    Toggle("启用反向 DNS (PTR) 解析", isOn: $config.enableRDNS)
                } header: {
                    Text("混合标注策略")
                } footer: {
                    Text("开启在线查询时，将结合本地骨干网规则库与多源 HTTPS 接口（带 7 天本地缓存）提供精准归属地与 ASN 标注；关闭时将纯离线使用内置及自定义规则库。")
                }

                Section {
                    Button("恢复默认设置", role: .destructive) {
                        config = .default
                    }
                }
            }
            .navigationTitle("探测设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}
