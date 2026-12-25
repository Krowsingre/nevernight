import EverlightCore
import SwiftUI

/// The journal (Design III): search, filters, conflicts and sync problems.
struct JournalView: View {
    enum Filter: String, CaseIterable, Identifiable {
        case all = "All", drafts = "Drafts", missed = "Missed", leads = "Leads"
        var id: String { rawValue }
    }

    @Environment(GameModel.self) private var game
    @State private var query = ""
    @State private var filter: Filter = .all

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.l) {
                notices
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Theme.Space.s) {
                        ForEach(Filter.allCases) { option in
                            Button { filter = option } label: {
                                Text(option.rawValue)
                                    .font(.subheadline.weight(.medium))
                                    .padding(.horizontal, Theme.Space.l)
                                    .frame(minWidth: Theme.minimumTarget, minHeight: Theme.minimumTarget)
                                    .background(filter == option ? Theme.gold.opacity(0.15) : .clear,
                                                in: RoundedRectangle(cornerRadius: Theme.Radius.control))
                                    .foregroundStyle(filter == option ? Theme.gold : Theme.mist)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(filter == option ? .isSelected : [])
                        }
                    }
                }
                .accessibilityIdentifier("journal_filter")
                if showsRestorationRow {
                    NavigationLink { EntryReaderView(restoration: ()) } label: {
                        ItemRow(symbol: "diamond", title: "The restoration",
                                subtitle: restorationSubtitle, previewLines: 2)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("journal_row_restoration")
                }
                LazyVStack(alignment: .leading, spacing: 0) {
                    let days = matchingDays
                    if days.isEmpty {
                        Text(query.isEmpty ? emptyText : "No matching entries")
                            .foregroundStyle(Theme.mist)
                            .padding(.vertical, Theme.Space.l)
                    }
                    ForEach(days, id: \.self) { day in
                        NavigationLink { destination(day) } label: { row(day) }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("journal_row_\(day)")
                        Divider().overlay(Theme.hairline)
                    }
                }
            }
            .padding(Theme.Space.xl)
            .readableColumn()
        }
        .searchable(text: $query, prompt: "Search entries or day number")
        .nightBackground()
        .navigationTitle("Journal")
        .toolbar { ScreenToolbar() }
    }

    // MARK: Notices

    /// Conflicts and sync problems appear once, here, not on every entry.
    @ViewBuilder
    private var notices: some View {
        let conflicts = conflictDays
        let problems = game.syncProblemDays
        if !conflicts.isEmpty {
            NoticeBox(symbol: "square.on.square", title: conflicts.count == 1 ? "Two versions of Day \(conflicts[0])"
                      : "\(conflicts.count) entries have two versions",
                      detail: "Both copies are safe. Choose which appears first.") {
                ForEach(conflicts, id: \.self) { day in
                    NavigationLink { EntryReaderView(day: day) } label: { LinkLabel(title: "Review Day \(day)") }
                }
            }
            .accessibilityIdentifier("conflict_notice")
        }
        if !problems.isEmpty {
            NoticeBox(symbol: "icloud.slash", title: problems.count == 1 ? "1 entry hasn't arrived"
                      : "\(problems.count) entries haven't arrived",
                      detail: "Their days still count. Open Everlight on your other device so it can upload them.") {
                Text(problems.map { "Day \($0)" }.joined(separator: ", ")).font(.footnote).foregroundStyle(Theme.mist)
            }
            .accessibilityIdentifier("sync_problem_notice")
        }
    }

    private var restorationText: String {
        guard let entry = game.restorationEntryID else { return "" }
        let draft = game.draft(for: entry)?.blocks.plainText ?? ""
        let saved = game.revisions(for: entry).map(\.plainText).joined(separator: " ")
        return "restoration \(draft) \(saved)".lowercased()
    }

    private var showsRestorationRow: Bool {
        guard let entry = game.restorationEntryID,
              !game.revisions(for: entry).isEmpty || game.draft(for: entry) != nil else { return false }
        let needle = query.trimmingCharacters(in: .whitespaces).lowercased()
        return (filter == .all || filter == .drafts) && (needle.isEmpty || restorationText.contains(needle))
    }

    private var restorationSubtitle: String {
        guard let entry = game.restorationEntryID else { return "" }
        if let revision = game.shownRevision(for: entry).revision {
            return revision.plainText.isEmpty ? "Handwriting" : revision.plainText
        }
        return "Draft · " + (game.draft(for: entry)?.blocks.plainText ?? "")
    }

    private var conflictDays: [Int] {
        game.state.completedDays.sorted().filter { day in
            guard let entry = game.entryID(forDay: day) else { return false }
            return game.shownRevision(for: entry).conflictHeads.count > 1
        }
    }

    // MARK: Rows

    private var emptyText: String {
        switch filter {
        case .all: return "Your journal is empty. Tonight's entry will be the first page."
        case .drafts: return "No drafts."
        case .missed: return "No missed days."
        case .leads: return "No leads yet."
        }
    }

    private var matchingDays: [Int] {
        guard let present = game.present else { return [] }
        let today = min(present.gameDayNow, 366)
        let drafts = Set((1...today).filter { day in game.entryID(forDay: day).flatMap { game.draft(for: $0) } != nil })
        let base: [Int]
        switch filter {
        case .all: base = Array(game.state.completedDays.union(drafts))
        case .drafts: base = Array(drafts)
        case .missed: base = present.missedDays
        case .leads: base = (1...today).filter { game.dayType($0) == .lead }
        }
        let needle = query.trimmingCharacters(in: .whitespaces).lowercased()
        return base.sorted(by: >).filter { day in
            needle.isEmpty || game.searchableText(forDay: day).contains(needle)
        }
    }

    @ViewBuilder
    private func destination(_ day: Int) -> some View {
        if game.state.completedDays.contains(day) {
            EntryReaderView(day: day)
        } else {
            EntryEditorView(mode: .day(day))
        }
    }

    private func row(_ day: Int) -> some View {
        let entry = game.entryID(forDay: day)
        let revision = entry.flatMap { game.shownRevision(for: $0).revision }
        let draft = entry.flatMap { game.draft(for: $0) }
        let subtitle: String
        if let draft, !game.state.completedDays.contains(day) {
            subtitle = "Draft · " + (draft.blocks.plainText.isEmpty ? "Handwriting" : draft.blocks.plainText)
        } else if let revision {
            subtitle = revision.plainText.isEmpty ? "Handwriting" : revision.plainText
        } else if game.state.completedDays.contains(day) {
            subtitle = availabilityText(game.availability(ofDay: day))
        } else {
            subtitle = "Make up this day · \(game.fictionalDateText(day))"
        }
        let symbol = draft != nil && !game.state.completedDays.contains(day) ? "pencil"
            : (game.state.completedDays.contains(day) ? specialSymbol(game.dayType(day)) : "pencil.line")
        return ItemRow(symbol: symbol, title: "Day \(day) · \(game.roleLabel(day))", subtitle: subtitle, previewLines: 2)
    }
}

func availabilityText(_ availability: WritingAvailability) -> String {
    switch availability {
    case .available: return ""
    case .waiting: return "Waiting for iCloud"
    case .missing: return "This entry hasn't arrived. Open Everlight on your other device so it can upload it."
    case .unreadable: return "This entry couldn't be opened. It has been kept for recovery."
    }
}

/// A boxed notice with a title, detail and optional actions.
struct NoticeBox<Actions: View>: View {
    let symbol: String
    let title: String
    let detail: String
    @ViewBuilder var actions: Actions

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Label(title, systemImage: symbol).font(.headline).foregroundStyle(Theme.gold)
            Text(detail).font(.subheadline).foregroundStyle(Theme.mist)
            actions
        }
        .padding(Theme.Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card - 2).strokeBorder(Theme.hairline))
    }
}

/// What a reader shows: one of the 366 days, or the restoration entry.
enum ReaderTarget: Hashable {
    case day(Int)
    case restoration
}

/// A finished entry: its card, its writing with every earlier version, and for a
/// lead the history it recovered. The restoration entry has the same reader,
/// before and after the ending (audit NN-12).
struct EntryReaderView: View {
    @Environment(GameModel.self) private var game
    let target: ReaderTarget
    @State private var versionIndex: Int?

    init(day: Int) { target = .day(day) }
    init(restoration: Void = ()) { target = .restoration }

    private var day: Int? { if case .day(let day) = target { return day } else { return nil } }

    private var entry: EntryID? {
        switch target {
        case .day(let day): return game.entryID(forDay: day)
        case .restoration: return game.restorationEntryID
        }
    }

    private var title: String { day.map { "Day \($0)" } ?? "The restoration" }

    private var availability: WritingAvailability {
        day.map { game.availability(ofDay: $0) } ?? game.restorationAvailability
    }

    var body: some View {
        let versions = entry.map { game.versions(for: $0) } ?? []
        let shown = entry.map { game.shownRevision(for: $0) }
        let shownIndex = versions.firstIndex(where: { $0.id == shown?.revision?.id }) ?? max(0, versions.count - 1)
        let index = min(versionIndex ?? shownIndex, max(0, versions.count - 1))
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.l) {
                if let day {
                    TagText(text: "\(game.fictionalDateText(day)) · \(game.roleLabel(day))")
                } else {
                    TagText(text: "Restoration")
                }
                if let card = versions.indices.contains(index) ? versions[index].card : nil {
                    ParchmentCard { Text(card.textSnapshot).font(Theme.journal(.title3)) }
                } else if let day, let item = game.offer(forGameDay: day).items.first {
                    PromptCard(item: item, role: game.roleLabel(day))
                } else if day == nil, let prompt = game.pack?.restorationPrompt {
                    PromptCard(item: prompt, role: "Restoration")
                }
                if let entry, let shown, shown.conflictHeads.count > 1 {
                    ConflictBanner(entry: entry, heads: shown.conflictHeads)
                }
                if availability != .available {
                    NoticeBox(symbol: availability == .unreadable ? "exclamationmark.triangle" : "icloud",
                              title: availabilityText(availability),
                              detail: versions.isEmpty ? "The day still counts." : "Earlier versions are shown below.") { EmptyView() }
                }
                if !versions.isEmpty {
                    HStack {
                        Button { versionIndex = index - 1 } label: { Label("Earlier", systemImage: "chevron.left") }
                            .disabled(index == 0)
                            .accessibilityIdentifier("earlier_version")
                        Spacer()
                        Text("Version \(index + 1) of \(versions.count)")
                            .font(.subheadline)
                            .foregroundStyle(Theme.mist)
                            .accessibilityIdentifier("version_count")
                        Spacer()
                        Button { versionIndex = index + 1 } label: { Label("Newer", systemImage: "chevron.right") }
                            .disabled(index >= versions.count - 1)
                            .accessibilityIdentifier("newer_version")
                    }
                    .frame(minHeight: Theme.minimumTarget)
                    ParchmentCard {
                        Text(versions[index].createdAtUTC.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption)
                            .foregroundStyle(Theme.inkSoft)
                        EntryBlocksView(blocks: versions[index].blocks)
                    }
                    .accessibilityIdentifier("entry_reader")
                }
                if let day, let lead = game.lead(onGameDay: day), game.state.completedDays.contains(day) {
                    LeadRewardCard(lead: lead)
                }
                NavigationLink(versions.isEmpty ? "Write" : "Edit latest entry") {
                    if let day { EntryEditorView(mode: .day(day)) } else { EntryEditorView(mode: .restoration) }
                }
                .buttonStyle(PrimaryButtonStyle())
                .accessibilityIdentifier("edit_entry")
            }
            .padding(Theme.Space.xl)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .nightBackground()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
