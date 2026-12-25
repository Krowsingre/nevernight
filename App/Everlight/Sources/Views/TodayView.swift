import EverlightCore
import SwiftUI

/// Today (Design III): the illustrated environment, the night's card and the
/// writing action first; upcoming days and restoration progress for context.
struct TodayView: View {
    @Environment(GameModel.self) private var game
    @Environment(Navigator.self) private var navigator
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Two columns on wide screens, one at accessibility text sizes.
    private var twoColumns: Bool { sizeClass == .regular && !typeSize.isAccessibilitySize }

    var body: some View {
        ScrollView {
            if let present = game.present {
                VStack(alignment: .leading, spacing: Theme.Space.xl) {
                    TodayHero(present: present)
                    if present.yearConcluded {
                        yearComplete
                    } else if twoColumns {
                        HStack(alignment: .top, spacing: Theme.Space.xxl) {
                            tonight(present).frame(maxWidth: .infinity)
                            context(present).frame(maxWidth: 380)
                        }
                    } else {
                        tonight(present)
                        context(present)
                    }
                }
                .padding(Theme.Space.xl)
                .readableColumn()
            }
        }
        .nightBackground()
        .navigationTitle("Today")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ScreenToolbar() }
    }

    // MARK: Tonight

    @ViewBuilder
    private func tonight(_ present: PresentState) -> some View {
        let day = present.gameDayNow
        let entry = game.entryID(forDay: day)
        let written = game.state.completedDays.contains(day)
        let hasDraft = entry.flatMap { game.draft(for: $0) } != nil
        let replay = present.pendingReplayDays.contains(day)

        VStack(alignment: .leading, spacing: Theme.Space.l) {
            ForEach(game.offer(forGameDay: day).items, id: \.id) { item in
                PromptCard(item: item, role: game.roleLabel(day))
            }
            if replay {
                Text("You wrote this day before Rewind Time. Keep that entry, or write it again.")
                    .font(.subheadline).foregroundStyle(Theme.mist)
                Button("Keep earlier entry") { game.resolveReplay(day: day, keep: true) }
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityIdentifier("replay_keep")
                HStack(spacing: Theme.Space.m) {
                    NavigationLink("Read earlier entry") { EntryReaderView(day: day) }
                        .buttonStyle(OutlineButtonStyle())
                    NavigationLink("Rewrite entry") { EntryEditorView(mode: .rewrite(day)) }
                        .buttonStyle(OutlineButtonStyle())
                        .accessibilityIdentifier("replay_rewrite")
                }
            } else if written {
                NavigationLink { EntryReaderView(day: day) } label: {
                    Label("Read entry", systemImage: "book")
                }
                .buttonStyle(PrimaryButtonStyle())
                .accessibilityIdentifier("read_tonight")
                if let lead = game.lead(onGameDay: day) { LeadRewardCard(lead: lead) }
            } else {
                NavigationLink { EntryEditorView(mode: .day(day)) } label: {
                    Label(hasDraft ? "Continue draft" : "Begin entry", systemImage: "pencil")
                }
                .buttonStyle(PrimaryButtonStyle())
                .accessibilityIdentifier("write_tonight")
            }
            if !present.missedDays.isEmpty {
                Button { navigator.showCalendar(at: present.missedDays[0]) } label: {
                    LinkLabel(title: present.missedDays.count == 1
                              ? "1 missed day · make it up in Calendar"
                              : "\(present.missedDays.count) missed days · make them up in Calendar")
                }
                .accessibilityIdentifier("missed_days_link")
            }
        }
    }

    // MARK: Context

    private func context(_ present: PresentState) -> some View {
        let upcoming = game.upcomingSpecialDays(after: present.gameDayNow, limit: 3)
        return VStack(alignment: .leading, spacing: Theme.Space.s) {
            HStack {
                Text("Coming up").font(Theme.heading())
                Spacer()
                Button { navigator.selection = .calendar } label: { LinkLabel(title: "Calendar") }
            }
            if upcoming.isEmpty {
                Text("Your final days").foregroundStyle(Theme.mist)
            }
            ForEach(upcoming, id: \.self) { day in
                Button { navigator.showCalendar(at: day) } label: {
                    ItemRow(symbol: specialSymbol(game.dayType(day)), title: game.roleLabel(day),
                            subtitle: "In \(day - present.gameDayNow) \(day - present.gameDayNow == 1 ? "day" : "days") · \(game.fictionalDateText(day))")
                }
                .buttonStyle(.plain)
                Divider().overlay(Theme.hairline)
            }
            Button { navigator.selection = .restoration } label: {
                LinkLabel(title: "\(game.earnedLeadNumbers.count) of 12 leads found")
            }
            .accessibilityIdentifier("restoration_progress")
        }
        .accessibilityIdentifier("upcoming_specials")
    }

    private var yearComplete: some View {
        ParchmentCard {
            Text("The year is complete").font(Theme.heading())
            Text("Turn to the restoration to see what your journey has recovered.")
                .font(Theme.journal())
            Button("Open the restoration") { navigator.selection = .restoration }
                .buttonStyle(TealButtonStyle())
                .accessibilityIdentifier("open_restoration")
        }
    }
}

/// The illustrated environment with the fictional date, day count, status and streak.
struct TodayHero: View {
    @Environment(GameModel.self) private var game
    @Environment(\.horizontalSizeClass) private var sizeClass
    let present: PresentState

    var body: some View {
        let day = min(present.gameDayNow, 366)
        // The text sizes the hero, so nothing is clipped at large text sizes;
        // the scene fills behind it, under a scrim that keeps text readable
        // over the bright moon (audit NN-15).
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            Spacer(minLength: sizeClass == .regular ? 110 : 80)
            TagText(text: game.fictionalDateText(day))
            Text(present.yearConcluded ? "The year is complete" : "Day \(day) of 366")
                .font(Theme.display())
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("today_day_label")
            statusLine
        }
        .padding(Theme.Space.xl)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            ZStack {
                SceneArt(seasonIndex: game.seasonIndex(day))
                LinearGradient(colors: [.clear, Theme.midnight.opacity(0.92)], startPoint: .top, endPoint: .bottom)
                LinearGradient(colors: [Theme.midnight.opacity(0.6), .clear], startPoint: .leading, endPoint: .trailing)
            }
            .accessibilityHidden(true)
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.hero))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("today_hero")
    }

    /// One line, the status and then the streak, wrapping freely.
    private var statusLine: some View {
        (Text(status).foregroundColor(Theme.parchment)
         + Text(present.streak > 0 ? "  ·  " : "").foregroundColor(Theme.mist)
         + (present.streak > 0
            ? Text(Image(systemName: "flame")).foregroundColor(Theme.gold) + Text(" \(present.streak)-night streak").foregroundColor(Theme.gold)
            : Text("")))
            .font(.subheadline.weight(.medium))
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityLabel(present.streak > 0 ? "\(status), \(present.streak)-night streak" : status)
            .accessibilityIdentifier("today_streak")
    }

    private var status: String {
        let day = present.gameDayNow
        if present.yearConcluded { return game.state.restorationCompleted ? "Restoration written" : "The restoration awaits" }
        if present.pendingReplayDays.contains(day) { return "Ready for replay" }
        if game.state.completedDays.contains(day) { return "Entry complete" }
        if let entry = game.entryID(forDay: day), game.draft(for: entry) != nil { return "Draft in progress" }
        return game.roleLabel(day) + " day"
    }
}

/// The night's card: assigned automatically, never chosen (decision A).
struct PromptCard: View {
    let item: ContentItem
    let role: String

    var body: some View {
        ParchmentCard {
            HStack {
                TagText(text: [role, item.category].compactMap { $0 }.joined(separator: " · "), color: Theme.goldOnPaper)
                Spacer()
                Image(systemName: "sparkle").foregroundStyle(Theme.goldOnPaper).accessibilityHidden(true)
            }
            Text(item.text)
                .font(Theme.journal(.title3))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("today_card")
        }
    }
}

func specialSymbol(_ type: DayType) -> String {
    switch type {
    case .ordinary: return "pencil"
    case .event: return "sparkle"
    case .lead: return "diamond"
    case .holiday: return "sun.max"
    }
}

/// The piece of history and picture piece a lead's entry unlocks.
struct LeadRewardCard: View {
    let lead: Lead

    var body: some View {
        ParchmentCard {
            TagText(text: "Lead \(lead.number) of 12 · history recovered", color: Theme.goldOnPaper)
            Text(lead.history.text).font(Theme.journal())
            Text("A piece of the picture was restored.").font(.footnote).foregroundStyle(Theme.inkSoft)
        }
        .accessibilityIdentifier("lead_reward")
    }
}

/// The figures behind the journey (Design III Progress).
struct ProgressSheet: View {
    @Environment(GameModel.self) private var game
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                if let present = game.present {
                    VStack(alignment: .leading, spacing: Theme.Space.l) {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: Theme.Space.m)], spacing: Theme.Space.m) {
                            StatTile(label: "Current streak", value: nights(present.streak))
                            StatTile(label: "Longest streak", value: nights(present.longestStreak))
                            StatTile(label: "Days played", value: "\(present.playCounter)")
                            StatTile(label: "Days written", value: "\(game.state.completedDays.count) of 366")
                            StatTile(label: "Missed days", value: "\(present.missedDays.count)")
                            StatTile(label: "Leads discovered", value: "\(game.earnedLeadNumbers.count) of 12")
                            StatTile(label: "Rewinds left", value: "\(max(0, 6 - game.state.rewindUses)) of 6")
                            StatTile(label: "Year completes", value: present.projectedYearEnd.formatted())
                        }
                        .accessibilityIdentifier("progress_stats")
                        VStack(alignment: .leading, spacing: Theme.Space.s) {
                            Text(game.streakRuleText)
                            Text("Days written includes every finished day, including entries kept after a rewind.")
                            if !present.writtenAheadDays.isEmpty {
                                Text("\(present.writtenAheadDays.count) of your written days lie ahead because of Rewind Time. They come round again, and you can keep or rewrite each one.")
                            }
                            Text("The year completes on the date Day 366 falls, moved later by each rewind.")
                        }
                        .font(.footnote)
                        .foregroundStyle(Theme.mist)
                    }
                    .padding(Theme.Space.xl)
                }
            }
            .nightBackground()
            .navigationTitle("Your year")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    private func nights(_ count: Int) -> String { count == 1 ? "1 night" : "\(count) nights" }
}

extension LocalDate {
    /// A localized long date, such as "4 Jan 2028".
    func formatted() -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        guard let date = calendar.date(from: DateComponents(year: year, month: month, day: day)) else { return description }
        let style = Date.FormatStyle(date: .abbreviated, time: .omitted, timeZone: calendar.timeZone)
        return date.formatted(style)
    }
}
