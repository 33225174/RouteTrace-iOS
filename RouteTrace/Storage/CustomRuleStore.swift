import Foundation

/// Persists user-defined custom CIDR / ASN / rDNS line annotation rules.
@MainActor
final class CustomRuleStore: ObservableObject {

    @Published private(set) var rules: [CustomLineRule] = []

    private let fileURL: URL

    init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            let dir = appSupport.appendingPathComponent("RouteTrace", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            self.fileURL = dir.appendingPathComponent("custom_line_rules.json")
        }
        load()
    }

    func add(_ rule: CustomLineRule) {
        rules.insert(rule, at: 0)
        persist()
    }

    func toggle(id: UUID) {
        guard let idx = rules.firstIndex(where: { $0.id == id }) else { return }
        rules[idx].isEnabled.toggle()
        persist()
    }

    func delete(at offsets: IndexSet) {
        rules.remove(atOffsets: offsets)
        persist()
    }

    func delete(id: UUID) {
        rules.removeAll { $0.id == id }
        persist()
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([CustomLineRule].self, from: data) else {
            return
        }
        self.rules = decoded
    }

    private func persist() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted]
        guard let data = try? encoder.encode(rules) else { return }
        try? data.write(to: fileURL, options: [.atomic])
    }
}
