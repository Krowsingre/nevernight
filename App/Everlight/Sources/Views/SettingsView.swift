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
                Section {
                    LabeledContent("Sync", value: sync.statusText)
                        .accessibilityIdentifier("sync_status")
                    if game.unreadableCount > 0 || !game.syncProblemDays.isEmpty {
                        Button("Download my journal from iCloud again") { sync.requestFullRefetch() }
                    }
                } header: {
                    Text("iCloud")
                } footer: {
                    Text("“Saved on this device” means your writing is safe here and waiting to reach iCloud.")
                }
                if !game.otherJourneys.isEmpty {
                    Section {
                        ForEach(Array(game.otherJourneys.enumerated()), id: \.offset) { _, journey in
                            LabeledContent("Begun", value: journey.startLocalDate.formatted())
                        }
                    } header: {
                        Text("Other journeys")
                    } footer: {
                        Text("Another journey was begun on one of your devices. It is kept safely. The earliest journey is the active one; choosing a different one isn't available yet.")
                    }
                    .accessibilityIdentifier("other_journeys")
                }
                if game.draftsWereDamaged {
                    Section("Drafts") {
                        Text("A drafts file couldn't be read and was set aside unchanged. Finished entries aren't affected.")
                            .font(.footnote)
                    }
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
