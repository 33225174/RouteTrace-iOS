import SwiftUI

struct LineRulesView: View {
    @EnvironmentObject private var customRuleStore: CustomRuleStore
    @EnvironmentObject private var viewModel: TracerouteViewModel

    @State private var searchText = ""
    @State private var selectedSection: RuleTab = .builtIn
    @State private var showAddRuleSheet = false
    @State private var cachedIPCount: Int = 0
    @State private var cacheClearedNotice = false

    enum RuleTab: String, CaseIterable, Identifiable {
        case builtIn = "内置骨干网规则"
        case custom = "自定义规则"

        var id: String { rawValue }
    }

    private var filteredBuiltInRules: [BuiltInLineRule] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return BuiltInLineRules.allRules }
        return BuiltInLineRules.allRules.filter { rule in
            rule.label.lowercased().contains(query)
                || rule.shortLabel.lowercased().contains(query)
                || rule.detail.lowercased().contains(query)
                || rule.matcher.displayPattern.lowercased().contains(query)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                // Local IP Metadata Cache section
                Section {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("本地 IP 归属地与 ASN 缓存")
                                .font(.subheadline)
                            Text("已缓存 \(cachedIPCount) 条公网节点（7 天有效，加速重复跳点标注）")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        Button(cacheClearedNotice ? "已清理" : "清理缓存") {
                            Task {
                                await IPMetadataService.shared.clearCache()
                                cachedIPCount = await IPMetadataService.shared.cachedCount()
                                cacheClearedNotice = true
                                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                                    cacheClearedNotice = false
                                }
                            }
                        }
                        .font(.caption.bold())
                        .buttonStyle(.bordered)
                    }
                } header: {
                    Text("混合查询缓存")
                }

                // Switch between Built-in & Custom rules
                Section {
                    Picker("规则来源", selection: $selectedSection) {
                        ForEach(RuleTab.allCases) { tab in
                            Text(tab.rawValue).tag(tab)
                        }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                }

                if selectedSection == .custom {
                    customRulesSection
                } else {
                    builtInRulesSection
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("线路规则库")
            .searchable(text: $searchText, prompt: "搜索运营商、ASN、CIDR 或域名特征")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showAddRuleSheet = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("添加自定义规则")
                }
            }
            .sheet(isPresented: $showAddRuleSheet) {
                AddCustomRuleSheet { newRule in
                    customRuleStore.add(newRule)
                    viewModel.reapplyAnnotationRules()
                    selectedSection = .custom
                }
            }
            .task {
                cachedIPCount = await IPMetadataService.shared.cachedCount()
            }
        }
    }

    private var customRulesSection: some View {
        Section {
            if customRuleStore.rules.isEmpty {
                VStack(alignment: .center, spacing: 8) {
                    Text("尚未添加自定义线路规则")
                        .font(.subheadline.weight(.medium))
                        .foregroundColor(.secondary)
                    Text("自定义规则优先级最高，可为公司专线、私有出口或特定 ASN/CIDR 赋予专属标注名称。")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                    Button("添加第一条规则") {
                        showAddRuleSheet = true
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .padding(.top, 4)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
            } else {
                ForEach(customRuleStore.rules) { rule in
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Text(rule.name)
                                    .font(.subheadline.bold())
                                    .foregroundColor(rule.isEnabled ? .primary : .secondary)
                                Text(rule.matchType.rawValue)
                                    .font(.caption2)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color(uiColor: .tertiarySystemFill))
                                    .clipShape(Capsule())
                            }
                            Text(rule.pattern)
                                .font(.system(.caption, design: .monospaced))
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { rule.isEnabled },
                            set: { _ in
                                customRuleStore.toggle(id: rule.id)
                                viewModel.reapplyAnnotationRules()
                            }
                        ))
                        .labelsHidden()
                    }
                }
                .onDelete { offsets in
                    customRuleStore.delete(at: offsets)
                    viewModel.reapplyAnnotationRules()
                }
            }
        } header: {
            Text("自定义规则（优先于内置规则匹配）")
        }
    }

    private var builtInRulesSection: some View {
        Section {
            ForEach(filteredBuiltInRules) { rule in
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Text(rule.label)
                            .font(.subheadline.bold())
                            .foregroundColor(rule.category.badgeColor)
                        Spacer()
                        Text(rule.matcher.kindLabel)
                            .font(.caption2.bold())
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(rule.category.badgeColor.opacity(0.14))
                            .foregroundColor(rule.category.badgeColor)
                            .clipShape(Capsule())
                        Text(rule.matcher.displayPattern)
                            .font(.system(.caption, design: .monospaced))
                            .foregroundColor(.secondary)
                    }
                    Text(rule.detail)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .padding(.vertical, 2)
            }
        } header: {
            Text("内置骨干网与 IXP 规则（共 \(filteredBuiltInRules.count) 条）")
        }
    }
}

struct AddCustomRuleSheet: View {
    let onSave: (CustomLineRule) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var matchType: CustomRuleMatchType = .cidr
    @State private var pattern = ""
    @State private var category: RouteLineCategory = .chinaTelecomPremium
    @State private var detail = ""
    @State private var isPremium = false

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !pattern.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("规则定义") {
                    TextField("线路标注名称（如：公司香港 IPLC 专线）", text: $name)

                    Picker("匹配类型", selection: $matchType) {
                        ForEach(CustomRuleMatchType.allCases) { kind in
                            Text(kind.rawValue).tag(kind)
                        }
                    }

                    TextField(matchType.placeholder, text: $pattern)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }

                Section("标签样式与说明") {
                    Picker("颜色分类", selection: $category) {
                        ForEach(RouteLineCategory.allCases.filter { $0 != .timeout }) { cat in
                            Text(cat.displayGroupName).tag(cat)
                        }
                    }
                    Toggle("标记为精品优化线路", isOn: $isPremium)
                    TextField("备注说明（可选）", text: $detail)
                }
            }
            .navigationTitle("新增自定义规则")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let rule = CustomLineRule(
                            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                            matchType: matchType,
                            pattern: pattern.trimmingCharacters(in: .whitespacesAndNewlines),
                            category: category,
                            detail: detail.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                ? "用户自定义线路规则"
                                : detail.trimmingCharacters(in: .whitespacesAndNewlines),
                            isPremium: isPremium
                        )
                        onSave(rule)
                        dismiss()
                    }
                    .disabled(!canSave)
                }
            }
        }
    }
}
