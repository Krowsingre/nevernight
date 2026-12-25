import EverlightCore
import SwiftUI

/// The calendar (Design III): one fictional month at a time, missed days to
/// make up, Rewind Time, and the history of rewinds.
struct CalendarView: View {
    @Environment(GameModel.self) private var game
    @Environment(Navigator.self) private var navigator
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Two columns on wide screens, one at accessibility text sizes.
    private var twoColumns: Bool { sizeClass == .regular && !typeSize.isAccessibilitySize }
    @State private var monthIndex: Int?
    @State private var showingRewind = false

    var body: some View {
        ScrollView {
            if let pack = game.pack, let present = game.present {
                let month = monthIndex ?? currentMonth(present)
                Group {
                    if twoColumns {
                        HStack(alignment: .top, spacing: Theme.Space.xxl) {
                            monthGrid(pack, month: month, present: present).frame(maxWidth: .infinity)
                            sidePanel(present).frame(maxWidth: 320)
                        }
                    } else {
                        VStack(alignment: .leading, spacing: Theme.Space.xl) {
                            monthGrid(pack, month: month, present: present)
                            sidePanel(present)
                        }
                    }
                }
                .padding(twoColumns ? Theme.Space.xl : Theme.Space.l)
                .readableColumn()
            }
        }
        .nightBackground()
        .navigationTitle("Calendar")
        .toolbar { ScreenToolbar() }
        .sheet(isPresented: $showingRewind) { RewindSheet() }
        .onAppear(perform: applyFocus)
        .onChange(of: navigator.calendarFocusDay) { _, _ in applyFocus() }
    }

    private func currentMonth(_ present: PresentState) -> Int {
        game.pack?.calendar.date(forGameDay: min(max(present.gameDayNow, 1), 366))?.monthIndex ?? 0
    }

    private func applyFocus() {
        guard let day = navigator.calendarFocusDay else { return }
        monthIndex = game.pack?.calendar.date(forGameDay: day)?.monthIndex
        navigator.calendarFocusDay = nil
    }

    // MARK: Month

    private func monthGrid(_ pack: ContentPack, month: Int, present: PresentState) -> some View {
        let info = pack.calendar.months[month]
        let columns = Array(repeating: GridItem(.flexible(minimum: Theme.minimumTarget), spacing: 4), count: 7)
        return VStack(alignment: .leading, spacing: Theme.Space.m) {
            HStack {
                Button { monthIndex = max(0, month - 1) } label: {
                    Image(systemName: "chevron.left").frame(width: Theme.minimumTarget, height: Theme.minimumTarget)
                }
                .disabled(month == 0)
                .accessibilityLabel("Previous month")
                Spacer()
                VStack(spacing: 2) {
                    Text(info.name).font(Theme.heading())
                    Text(info.season).font(.caption).foregroundStyle(Theme.mist)
                }
                .accessibilityElement(children: .combine)
                Spacer()
                Button { monthIndex = min(pack.calendar.months.count - 1, month + 1) } label: {
                    Image(systemName: "chevron.right").frame(width: Theme.minimumTarget, height: Theme.minimumTarget)
                }
                .disabled(month == pack.calendar.months.count - 1)
                .accessibilityLabel("Next month")
            }
            LazyVGrid(columns: columns, spacing: 4) {
                ForEach(1...info.length, id: \.self) { dayOfMonth in
                    if let day = pack.calendar.gameDay(monthIndex: month, day: dayOfMonth) {
                        DayCell(day: day, dayOfMonth: dayOfMonth, present: present)
                    }
                }
            }
            HStack(spacing: Theme.Space.l) {
                Label("Lead", systemImage: "diamond")
                Label("Event", systemImage: "sparkle")
                Text("Dashed outline = missed")
            }
            .font(.caption)
            .foregroundStyle(Theme.mist)
            Button { monthIndex = currentMonth(present) } label: { LinkLabel(title: "Return to today") }
        }
        .accessibilityIdentifier("calendar_month")
    }

    // MARK: Missed days and rewinds

    private func sidePanel(_ present: PresentState) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            Text(present.missedDays.count == 1 ? "1 missed day" : "\(present.missedDays.count) missed days")
                .font(Theme.heading())
                .accessibilityIdentifier("missed_days_label")
            ForEach(present.missedDays, id: \.self) { day in
                NavigationLink { EntryEditorView(mode: .day(day)) } label: {
                    ItemRow(symbol: "pencil", title: "Day \(day) · \(game.roleLabel(day))",
                            subtitle: "Make up · \(game.fictionalDateText(day))")
                }
                .buttonStyle(.plain)
                Divider().overlay(Theme.hairline)
            }
            if present.rewindPreview.available {
                Button { showingRewind = true } label: {
                    Label("Rewind Time · \(max(0, 6 - game.state.rewindUses)) left", systemImage: "arrow.counterclockwise")
                }
                .buttonStyle(OutlineButtonStyle())
                .accessibilityIdentifier("open_rewind")
            }
            if present.missedDays.isEmpty {
                Text("Every day so far is written.").foregroundStyle(Theme.mist)
            }
            Text("Year completes \(present.projectedYearEnd.formatted())")
                .font(.subheadline)
                .foregroundStyle(Theme.mist)
                .accessibilityIdentifier("year_end_date")
            if !present.writtenAheadDays.isEmpty {
                Text("\(present.writtenAheadDays.count) days you wrote before Rewind Time lie ahead. They're counted in Days written, and you can keep or rewrite each one when it comes round.")
                    .font(.footnote)
                    .foregroundStyle(Theme.mist)
            }
            ForEach(game.reconciliations, id: \.rewindID) { notice in
                NoticeBox(symbol: "arrow.triangle.merge", title: "Your rewind was combined",
                          detail: "You chose to go back to Day \(notice.confirmedDestination). Another device rewound at the same time, so time went back to Day \(notice.actualDestination) and one rewind was used. The year now completes \(notice.yearEnd.formatted()). Rewinds left: \(notice.usesLeft).") {
                    EmptyView()
                }
                .accessibilityIdentifier("rewind_reconciliation")
            }
            if !game.rewindHistory.isEmpty {
                Text("Rewind history").font(.headline).padding(.top, Theme.Space.s)
                ForEach(Array(game.rewindHistory.enumerated()), id: \.offset) { _, rewind in
                    Text("Day \(rewind.from) → Day \(rewind.to)").font(.subheadline).foregroundStyle(Theme.mist)
                }
            }
        }
    }
}

struct DayCell: View {
    @Environment(GameModel.self) private var game
    let day: Int
    let dayOfMonth: Int
    let present: PresentState

    private var written: Bool { game.state.completedDays.contains(day) }
    private var missed: Bool { present.missedDays.contains(day) }
    private var isToday: Bool { day == present.gameDayNow }
    private var isFuture: Bool { day > present.gameDayNow }

    var body: some View {
        let cell = ZStack(alignment: .topTrailing) {
            Text("\(dayOfMonth)")
                .font(.callout.weight(isToday ? .bold : .regular))
                .frame(maxWidth: .infinity, minHeight: Theme.minimumTarget)
            if game.dayType(day) != .ordinary {
                Image(systemName: specialSymbol(game.dayType(day)))
                    .font(.caption2)
                    .imageScale(.small)
                    .padding(4)
                    .accessibilityHidden(true)
            }
        }
        .background(background, in: RoundedRectangle(cornerRadius: Theme.Radius.tile))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.Radius.tile)
                .strokeBorder(border, style: StrokeStyle(lineWidth: 1, dash: missed ? [3, 3] : []))
        }
        .foregroundStyle(isToday ? Theme.midnight : (missed ? Theme.ember : (isFuture ? Theme.mist : Theme.parchment)))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityIdentifier("calendar_day_\(day)")

        if written {
            NavigationLink { EntryReaderView(day: day) } label: { cell }.buttonStyle(.plain)
        } else if missed || isToday {
            NavigationLink { EntryEditorView(mode: .day(day)) } label: { cell }.buttonStyle(.plain)
        } else {
            cell
        }
    }

    private var background: Color {
        if isToday { return Theme.gold }
        return written ? Color(hex: 0x23334E) : .clear
    }

    private var border: Color { missed ? Theme.ember : Theme.hairline }

    private var accessibilityText: String {
        var parts = ["Day \(day)", game.fictionalDateText(day), game.roleLabel(day)]
        if written { parts.append("written") } else if missed { parts.append("missed, make up") }
        if isToday { parts.append("today") } else if isFuture { parts.append("in \(day - present.gameDayNow) days") }
        return parts.joined(separator: ", ")
    }
}

/// Confirms Rewind Time with the exact numbers that will be recorded.
struct RewindSheet: View {
    @Environment(GameModel.self) private var game
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                if let present = game.present, present.rewindPreview.available {
                    let preview = present.rewindPreview
                    let newEnd = present.projectedYearEnd.adding(days: preview.daysRewound)
                    VStack(alignment: .leading, spacing: Theme.Space.l) {
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: Theme.Space.m) {
                            StatTile(label: "Missed days", value: "\(preview.missedCount)", onPaper: true)
                            StatTile(label: "Days added", value: "\(preview.daysRewound)", onPaper: true)
                            StatTile(label: "Today", value: "Day \(preview.fromGameDay)", onPaper: true)
                            StatTile(label: "Return to", value: "Day \(preview.destinationGameDay)", onPaper: true)
                        }
                        Text("Your year extends by \(preview.daysRewound) \(preview.daysRewound == 1 ? "day" : "days") and will complete on \(newEnd.formatted()) instead of \(present.projectedYearEnd.formatted()).")
                            .accessibilityIdentifier("rewind_new_end")
                        Text("Entries you already wrote after Day \(preview.destinationGameDay) are kept. As you reach each one, keep it or rewrite it.")
                            .foregroundStyle(Theme.inkSoft)
                        Text("\(preview.usesLeftAfter) of 6 rewinds will remain")
                            .font(.headline)
                            .accessibilityIdentifier("rewind_uses_left")
                        Button("Rewind to Day \(preview.destinationGameDay)") {
                            game.confirmRewind()
                            dismiss()
                        }
                        .buttonStyle(TealButtonStyle())
                        .accessibilityIdentifier("confirm_rewind")
                    }
                    .padding(Theme.Space.xl)
                } else {
                    Text("Rewind Time isn't available now.").padding()
                }
            }
            .background(Theme.parchment.ignoresSafeArea())
            .foregroundStyle(Theme.ink)
            .environment(\.colorScheme, .light)
            .navigationTitle("Rewind Time?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}
