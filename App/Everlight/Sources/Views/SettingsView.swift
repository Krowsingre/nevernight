import EverlightCore
import SwiftUI

/// Settings, kept out of the primary navigation. There are no clock controls
/// in any build: the day follows local midnight only.
struct SettingsView: View {
    @Environment(GameModel.self) private var game
    @Environment(SyncController.self) private var sync
    @Environment(\.dismiss) private var dismiss
    private let build = BuildInfo.current

    var body: some View {
        NavigationStack {
            List {
                Section("Journey") {
                    LabeledContent("Days written", value: "\(game.state.completedDays.count) of 366")
                    LabeledContent("Rewinds used", value: "\(game.state.rewindUses) of 6")
                    if let start = game.state.parameters?.startLocalDate {
                        LabeledContent("Began", value: start.formatted())
                    }
                }
                Section("iCloud") {
                    LabeledContent("Sync", value: sync.statusText)
                        .accessibilityIdentifier("sync_status")
                }
                Section("About") {
                    LabeledContent("Version", value: "\(build.appVersion) (\(build.buildNumber))")
                    LabeledContent("Publisher", value: "Krowsingre Publishing")
                    if build.configuration.showsBetaBadge {
                        LabeledContent("Build", value: "Beta")
                    }
                    NavigationLink("Diagnostics") { DiagnosticsView() }
                        .accessibilityIdentifier("open_diagnostics")
                }
            }
            .scrollContentBackground(.hidden)
            .nightBackground()
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}
