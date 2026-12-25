import EverlightCore
import SwiftUI

/// Restoration (Design III with the original mockup's history): the picture is
/// restored a piece at a time as leads are written, each piece opening its
/// history and journal entry. It is open all year; the final restoration entry
/// and the ending follow the confirmed rules once Day 366 has passed.
struct RestorationView: View {
    @Environment(GameModel.self) private var game
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Two columns on wide screens, one at accessibility text sizes.
    private var twoColumns: Bool { sizeClass == .regular && !typeSize.isAccessibilitySize }
    @State private var selectedLead: Lead?

    var body: some View {
        ScrollView {
            if let present = game.present {
                Group {
                    if twoColumns {
                        HStack(alignment: .top, spacing: Theme.Space.xxl) {
                            picture(present).frame(maxWidth: .infinity)
                            history(present).frame(maxWidth: 400)
                        }
                    } else {
                        VStack(alignment: .leading, spacing: Theme.Space.xl) {
                            picture(present)
                            history(present)
                        }
                    }
                }
                .padding(Theme.Space.xl)
                .readableColumn()
            }
        }
        .nightBackground()
        .navigationTitle("Restoration")
        .toolbar { ScreenToolbar() }
        .sheet(item: $selectedLead) { lead in LeadSheet(lead: lead) }
    }

    private func picture(_ present: PresentState) -> some View {
        let earned = Set(game.earnedLeadNumbers)
        let leads = (game.pack?.leads ?? []).sorted { $0.number < $1.number }
        return VStack(alignment: .leading, spacing: Theme.Space.m) {
            ZStack {
                SceneArt(seasonIndex: 0, label: "The restoration picture")
                Grid(horizontalSpacing: 0, verticalSpacing: 0) {
                    ForEach(0..<3, id: \.self) { row in
                        GridRow {
                            ForEach(0..<4, id: \.self) { column in
                                let number = row * 4 + column + 1
                                let lead = leads.first { $0.number == number }
                                Button { selectedLead = lead } label: {
                                    ZStack {
                                        Rectangle().fill(earned.contains(number) ? Color.clear : Color(hex: 0x1A243E).opacity(0.93))
                                        if !earned.contains(number) {
                                            Text("\(number)").font(.subheadline).foregroundStyle(Theme.mist)
                                        }
                                    }
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                    .overlay(Rectangle().strokeBorder(Theme.midnight.opacity(0.5)))
                                }
                                .buttonStyle(.plain)
                                .disabled(lead == nil)
                                .accessibilityLabel(earned.contains(number) ? "Piece \(number), restored" : "Piece \(number), not yet recovered")
                            }
                        }
                    }
                }
            }
            .aspectRatio(1.85, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card - 2))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("restoration_grid")
            Text("\(earned.count) of 12 pieces revealed").font(Theme.heading())
                .accessibilityIdentifier("restoration_count")
            Text("Each lead you write restores a part of the picture. Select a piece to read its history.")
                .font(.subheadline)
                .foregroundStyle(Theme.mist)
            if present.yearConcluded { yearEnd(present) }
        }
    }

    private func history(_ present: PresentState) -> some View {
        let leads = (game.pack?.leads ?? []).sorted { $0.number < $1.number }
        return VStack(alignment: .leading, spacing: Theme.Space.s) {
            Text("The history so far").font(Theme.heading())
            let reached = leads.filter { $0.gameDay <= present.gameDayNow }
            if reached.isEmpty {
                Text("The first lead arrives on Day \(leads.first?.gameDay ?? 1).").foregroundStyle(Theme.mist)
            }
            ForEach(reached, id: \.number) { lead in
                Button { selectedLead = lead } label: {
                    ItemRow(symbol: "diamond", title: "Lead \(lead.number)",
                            subtitle: game.state.completedDays.contains(lead.gameDay)
                                ? "Day \(lead.gameDay) · Read history" : "Day \(lead.gameDay) · Recover this lead")
                }
                .buttonStyle(.plain)
                Divider().overlay(Theme.hairline)
            }
        }
    }

    // MARK: After Day 366

    /// The finished restoration stays readable, with its history, before and
    /// after the ending.
    private var restorationLink: some View {
        NavigationLink { EntryReaderView(restoration: ()) } label: {
            ItemRow(symbol: "book", title: "Your restoration", subtitle: "Read, see earlier versions or edit")
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("read_restoration")
    }

    @ViewBuilder
    private func yearEnd(_ present: PresentState) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            if !game.state.restorationCompleted {
                if let prompt = game.pack?.restorationPrompt {
                    PromptCard(item: prompt, role: "Restoration")
                }
                NavigationLink("Write the restoration") { EntryEditorView(mode: .restoration) }
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityIdentifier("write_restoration")
            } else if let revealed = game.state.revealedEnding {
                restorationLink
                EndingView(ending: revealed.ending)
            } else if game.endingBlockedByWriting {
                restorationLink
                NoticeBox(symbol: "icloud", title: "The ending is waiting for your writing",
                          detail: "Some lead entries or the restoration haven't arrived from your other device yet.") { EmptyView() }
            } else {
                restorationLink
                Text("The restoration is written. The ending awaits.").foregroundStyle(Theme.mist)
                Button("Read the ending") { game.revealEnding() }
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityIdentifier("reveal_ending")
            }
            if !present.missedDays.isEmpty {
                Text("Days made up from now on count toward completion, not the ending.")
                    .font(.footnote)
                    .foregroundStyle(Theme.mist)
            }
        }
        .padding(.top, Theme.Space.l)
    }
}

extension Lead: @retroactive Identifiable {
    public var id: Int { number }
}

/// One lead's piece: its history and its journal entry once written.
struct LeadSheet: View {
    @Environment(GameModel.self) private var game
    @Environment(\.dismiss) private var dismiss
    let lead: Lead

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.l) {
                    let written = game.state.completedDays.contains(lead.gameDay)
                    let today = game.present?.gameDayNow ?? 1
                    TagText(text: "\(game.fictionalDateText(lead.gameDay)) · Day \(lead.gameDay)")
                    if written {
                        ParchmentCard { Text(lead.history.text).font(Theme.journal()) }
                        NavigationLink("Read Day \(lead.gameDay)") { EntryReaderView(day: lead.gameDay) }
                            .buttonStyle(PrimaryButtonStyle())
                    } else if lead.gameDay > today {
                        Text("Available on Day \(lead.gameDay), in \(lead.gameDay - today) days.").foregroundStyle(Theme.mist)
                    } else {
                        Text("Write Day \(lead.gameDay) to recover this piece and its history.").foregroundStyle(Theme.mist)
                        NavigationLink("Write Day \(lead.gameDay)") { EntryEditorView(mode: .day(lead.gameDay)) }
                            .buttonStyle(PrimaryButtonStyle())
                    }
                }
                .padding(Theme.Space.xl)
            }
            .nightBackground()
            .navigationTitle("Lead \(lead.number)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

struct EndingView: View {
    @Environment(GameModel.self) private var game
    let ending: Ending

    var body: some View {
        if let endings = game.pack?.endings {
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                Text(ending.isCanon ? "The true ending" : "An ending").font(Theme.heading())
                ParchmentCard {
                    switch ending {
                    case .special:
                        Text(endings.trueEnding.text).font(Theme.journal())
                        Divider()
                        Text(endings.specialAddition.text).font(Theme.journal())
                    case .trueEnding:
                        Text(endings.trueEnding.text).font(Theme.journal())
                    case .nonCanonA:
                        Text(endings.nonCanonA.text).font(Theme.journal())
                    case .nonCanonB:
                        Text(endings.nonCanonB.text).font(Theme.journal())
                    case .nonCanonC:
                        Text(endings.nonCanonC.text).font(Theme.journal())
                    }
                }
            }
            .accessibilityIdentifier("ending_text")
        }
    }
}
