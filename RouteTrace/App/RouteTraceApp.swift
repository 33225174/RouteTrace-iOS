import SwiftUI

@main
struct RouteTraceApp: App {
    @StateObject private var historyStore = TraceHistoryStore()
    @StateObject private var customRuleStore = CustomRuleStore()
    @StateObject private var viewModel = TracerouteViewModel()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(historyStore)
                .environmentObject(customRuleStore)
                .environmentObject(viewModel)
                .onAppear {
                    viewModel.bind(historyStore: historyStore, customRuleStore: customRuleStore)
                }
        }
    }
}
