import EverlightCore
import SwiftUI

/// Tonight: the day's card, its entry, missed days and Rewind Time.
struct TodayView: View {
    @Environment(GameModel.self) private var game
    @State private var showingRewind = false

    var body: some View {
        ScrollView {
            if let present = game.present {
                VStack(alignment: .leading, spacing: 18) {
                    header(present)
                    if present.yearConcluded {
                        YearEndView()
                    } else if present.pendingReplayDays.contains(present.gameDayNow) {
                        ReplayCard(day: present.gameDayNow)
                    } else {
                        tonight(present)
                    }
                    if !present.missedDays.isEmpty { missed(present) }
                }
                .padding()
                .frame(maxWidth: 700)
                .frame(maxWidth: .infinity)
            }
        }
        .nightBackground()
        .navigationTitle("Tonight")
        .sheet(isPresented: $showingRewind) { RewindSheet() }
    }

    private func header(_ present: PresentState) -> some View {
        let day = min(present.gameDayNow, 366)
        return VStack(alignment: .leading, spacing: 6) {
            Text(present.yearConcluded ? "The year is complete" : "Day \(day) of 366")
                .font(Theme.heading(.title))
                .accessibilityIdentifier("today_day_label")
            if !present.yearConcluded {
                Text([game.fictionalDateText(day), game.season(day)].compactMap { $0 }.joined(separator: " · "))
                    .foregroundStyle(Theme.mist)
            }
            HStack(spacing: 16) {
                Label("\(present.streak) night streak", systemImage: "flame")
                Label("\(game.completionPercent)% written", systemImage: "book")
            }
            .font(.subheadline)
            .foregroundStyle(Theme.gold)
        }
    }

    @ViewBuilder
    private func tonight(_ present: PresentState) -> some View {
        let day = present.gameDayNow
        let offer = game.offer(forGameDay: day)
        let entry = game.entryID(forDay: day)
        let written = entry.flatMap { game.shownRevision(for: $0).revision }

        if let label = specialLabel(game.dayType(day)) {
            Label(label, systemImage: specialSymbol(game.dayType(day)))
                .font(.headline)
                .foregroundStyle(Theme.gold)
        }
        ForEach(offer.items, id: \.id) { item in
            ParchmentCard {
                if let category = item.category {
                    Text(category.uppercased()).font(.caption.weight(.semibold)).foregroundStyle(Theme.ink.opacity(0.6))
                }
                Text(item.text).font(Theme.journal(.title3)).accessibilityIdentifier("today_card")
            }
        }
        if game.state.completedDays.contains(day), let written {
            ParchmentCard {
                Text("Tonight's entry").font(.caption.weight(.semibold)).foregroundStyle(Theme.ink.opacity(0.6))
                EntryPreview(revision: written)
            }
            if let lead = game.lead(onGameDay: day) {
                LeadRewardCard(lead: lead)
            }
            NavigationLink("Edit tonight's entry") { EntryEditorView(mode: .day(day)) }
                .accessibilityIdentifier("edit_tonight")
        } else {
            NavigationLink { EntryEditorView(mode: .day(day)) } label: {
                Text(entry.flatMap { game.draft(for: $0) } == nil ? "Write tonight's entry" : "Continue tonight's entry")
            }
            .buttonStyle(GoldButtonStyle())
            .accessibilityIdentifier("write_tonight")
        }
    }

    private func missed(_ present: PresentState) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(present.missedDays.count == 1 ? "1 missed day" : "\(present.missedDays.count) missed days")
                .font(.headline)
                .foregroundStyle(Theme.ember)
                .accessibilityIdentifier("missed_days_label")
            Text("You can always make up a missed day from the calendar.")
                .font(.subheadline)
                .foregroundStyle(Theme.mist)
            if present.rewindPreview.available {
                Button("Rewind Time") { showingRewind = true }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("open_rewind")
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.navyRaised, in: RoundedRectangle(cornerRadius: 14))
    }
}

func specialLabel(_ type: DayType) -> String? {
    switch type {
    case .ordinary: return nil
    case .event: return "An event tonight"
    case .lead: return "A lead tonight"
    case .holiday: return "A holy day tonight"
    }
}

func specialSymbol(_ type: DayType) -> String {
    switch type {
    case .ordinary: return "circle"
    case .event: return "star.fill"
    case .lead: return "key.fill"
    case .holiday: return "sparkles"
    }
}

/// The piece of history and picture piece a lead's entry unlocks.
struct LeadRewardCard: View {
    let lead: Lead

    var body: some View {
        ParchmentCard {
            Label("Lead \(lead.number) of 12: a piece of history", systemImage: "key.fill")
                .font(.caption.weight(.semibold))
            Text(lead.history.text).font(Theme.journal())
            Text("A picture piece was added to the restoration.").font(.footnote).foregroundStyle(Theme.ink.opacity(0.6))
        }
        .accessibilityIdentifier("lead_reward")
    }
}

/// A short read-only view of an entry's writing.
struct EntryPreview: View {
    let revision: StoredRevision

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !revision.text.isEmpty {
                Text(revision.text).font(Theme.journal()).lineLimit(8)
            }
            if let drawing = revision.drawing, !drawing.isEmpty {
                DrawingImage(data: drawing).frame(maxHeight: 220)
            }
        }
    }
}

/// Keep or rewrite a day that Rewind Time brought back round.
struct ReplayCard: View {
    @Environment(GameModel.self) private var game
    let day: Int

    var body: some View {
        let written = game.entryID(forDay: day).flatMap { game.shownRevision(for: $0).revision }
        VStack(alignment: .leading, spacing: 12) {
            Text("You've written this day before").font(.headline).foregroundStyle(Theme.gold)
            if let written {
                ParchmentCard { EntryPreview(revision: written) }
            }
            HStack {
                Button("Keep it") { game.resolveReplay(day: day, keep: true, text: nil, drawing: nil) }
                    .buttonStyle(GoldButtonStyle())
                    .accessibilityIdentifier("replay_keep")
                NavigationLink("Rewrite it") { EntryEditorView(mode: .rewrite(day)) }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("replay_rewrite")
            }
        }
    }
}

/// Confirms Rewind Time with the exact numbers that will be recorded.
struct RewindSheet: View {
    @Environment(GameModel.self) private var game
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            if let preview = game.present?.rewindPreview, preview.available {
                VStack(alignment: .leading, spacing: 16) {
                    Image(systemName: "hourglass").font(.system(size: 44)).foregroundStyle(Theme.gold)
                        .accessibilityHidden(true)
                    Text(preview.missedCount == 1 ? "You missed 1 day." : "You missed \(preview.missedCount) days.")
                        .font(Theme.heading())
                    Text("Time will turn back \(preview.daysRewound) days, from Day \(preview.fromGameDay) to Day \(preview.destinationGameDay). The year will end later to match.")
                    Text("Days you already wrote after Day \(preview.destinationGameDay) come round again. When they do, you can keep or rewrite each one.")
                        .foregroundStyle(Theme.mist)
                    Text("Rewinds left after this: \(preview.usesLeftAfter) of 6")
                        .font(.headline)
                        .foregroundStyle(Theme.gold)
                        .accessibilityIdentifier("rewind_uses_left")
                    Spacer()
                    Button("Rewind \(preview.daysRewound) days") {
                        game.confirmRewind()
                        dismiss()
                    }
                    .buttonStyle(GoldButtonStyle())
                    .accessibilityIdentifier("confirm_rewind")
                }
                .padding()
                .nightBackground()
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
                .navigationTitle("Rewind Time")
            } else {
                Text("Rewind Time isn't available now.").padding().nightBackground()
            }
        }
    }
}
