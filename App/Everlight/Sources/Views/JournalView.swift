import EverlightCore
import SwiftUI

/// Every written day, newest first.
struct JournalView: View {
    @Environment(GameModel.self) private var game

    var body: some View {
        let days = game.state.completedDays.sorted(by: >)
        List {
            if days.isEmpty {
                Text("Your journal is empty. Tonight's entry will be the first page.")
                    .foregroundStyle(Theme.mist)
                    .listRowBackground(Theme.navyRaised)
            }
            ForEach(days, id: \.self) { day in
                NavigationLink { EntryDetailView(day: day) } label: { JournalRow(day: day) }
                    .listRowBackground(Theme.navyRaised)
                    .accessibilityIdentifier("journal_row_\(day)")
            }
        }
        .scrollContentBackground(.hidden)
        .nightBackground()
        .navigationTitle("Journal")
    }
}

struct JournalRow: View {
    @Environment(GameModel.self) private var game
    let day: Int

    var body: some View {
        let shown = game.entryID(forDay: day).map { game.shownRevision(for: $0) }
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Day \(day)").font(Theme.heading(.headline))
                if game.dayType(day) != .ordinary {
                    Image(systemName: specialSymbol(game.dayType(day))).foregroundStyle(Theme.gold)
                        .accessibilityLabel(specialLabel(game.dayType(day)) ?? "")
                }
                Spacer()
                if (shown?.conflictHeads.count ?? 0) > 1 {
                    Image(systemName: "exclamationmark.circle").foregroundStyle(Theme.ember)
                        .accessibilityLabel("Two versions")
                }
                Text(game.fictionalDateText(day)).font(.caption).foregroundStyle(Theme.mist)
            }
            if let revision = shown?.revision {
                Text(revision.text.isEmpty ? "Handwritten" : revision.text)
                    .font(Theme.journal(.subheadline))
                    .lineLimit(2)
                    .foregroundStyle(Theme.parchment.opacity(0.85))
            } else {
                Text("Waiting for this entry's writing to sync")
                    .font(.subheadline)
                    .foregroundStyle(Theme.mist)
            }
        }
        .padding(.vertical, 4)
    }
}

/// A finished day: its card, its writing and, for a lead, the history earned.
struct EntryDetailView: View {
    @Environment(GameModel.self) private var game
    let day: Int

    var body: some View {
        let shown = game.entryID(forDay: day).map { game.shownRevision(for: $0) }
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let card = shown?.revision?.card {
                    ParchmentCard { Text(card.textSnapshot).font(Theme.journal(.title3)) }
                }
                if let entry = game.entryID(forDay: day), let shown, shown.conflictHeads.count > 1 {
                    ConflictBanner(entry: entry, heads: shown.conflictHeads)
                } else if let revision = shown?.revision {
                    ParchmentCard { EntryPreview(revision: revision) }
                }
                if let lead = game.lead(onGameDay: day) {
                    LeadRewardCard(lead: lead)
                }
                NavigationLink("Edit entry") { EntryEditorView(mode: .day(day)) }
                    .buttonStyle(.bordered)
            }
            .padding()
            .frame(maxWidth: 700)
            .frame(maxWidth: .infinity)
        }
        .nightBackground()
        .navigationTitle("Day \(day)")
    }
}
