import SwiftUI

struct ContentView: View {
    @State private var selectedTab: AppTab = .trace

    enum AppTab: Hashable {
        case trace
        case history
        case rules
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            TraceView()
                .tabItem {
                    Label("路由跟踪", systemImage: "point.topleft.down.curvedto.point.bottomright.up")
                }
                .tag(AppTab.trace)

            HistoryView(onRerunTarget: { target in
                selectedTab = .trace
                NotificationCenter.default.post(name: .routeTraceRerunTarget, object: target)
            })
            .tabItem {
                Label("历史记录", systemImage: "clock.arrow.circlepath")
            }
            .tag(AppTab.history)

            LineRulesView()
                .tabItem {
                    Label("线路规则", systemImage: "tag.fill")
                }
                .tag(AppTab.rules)
        }
    }
}

extension Notification.Name {
    static let routeTraceRerunTarget = Notification.Name("com.routetrace.rerunTarget")
}
