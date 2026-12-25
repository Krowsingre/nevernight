import EverlightCore
import SwiftUI

struct SettingsView: View {
    @Environment(GameModel.self) private var game
    @Environment(SyncController.self) private var sync
    private let build = BuildInfo.current

    var body: some View {
        List {
            Section("Journey") {
                LabeledContent("Days written", value: "\(game.state.completedDays.count) of 366")
                LabeledContent("Rewinds used", value: "\(game.state.rewindUses) of 6")
                if let start = game.state.parameters?.startLocalDate {
                    LabeledContent("Began", value: start.description)
                }
            }
            Section("iCloud") {
                LabeledContent("Sync", value: sync.statusText)
                    .accessibilityIdentifier("sync_status")
            }
            Section("About") {
                LabeledContent("Version", value: "\(build.appVersion) (\(build.buildNumber))")
                LabeledContent("Engine", value: EverlightCore.version)
                if build.configuration.showsBetaBadge {
                    LabeledContent("Build", value: "Beta")
                }
                NavigationLink("Diagnostics") { DiagnosticsView() }
                    .accessibilityIdentifier("open_diagnostics")
            }
            #if !PRODUCTION
            Section {
                LabeledContent("Clock offset", value: "\(game.testDayOffset) days")
                Button("Advance 1 day") { game.advanceTestClock(days: 1) }
                    .accessibilityIdentifier("test_advance_day")
                Button("Advance 7 days") { game.advanceTestClock(days: 7) }
                ForEach(RulesConfig.v1.activeTestPolicies, id: \.self) { decision in
                    Text("Test policy \(decision) is active").font(.footnote)
                }
                if AppContent.isPlaceholder {
                    Text("Placeholder content is in use").font(.footnote)
                }
            } header: {
                Text("Tester tools")
            } footer: {
                Text("Beta builds only. Moving the clock forward is like waiting; it can't be undone.")
            }
            #endif
        }
        .scrollContentBackground(.hidden)
        .nightBackground()
        .navigationTitle("Settings")
    }
}
