import EverlightCore
import SwiftUI

/// The fictional year: written, missed and upcoming days, with specials marked.
struct CalendarView: View {
    @Environment(GameModel.self) private var game
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 7)

    var body: some View {
        ScrollView {
            if let pack = game.pack, let present = game.present {
                VStack(alignment: .leading, spacing: 22) {
                    upcoming(present)
                    legend
                    ForEach(Array(pack.calendar.months.enumerated()), id: \.offset) { index, month in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(month.name).font(Theme.heading(.headline))
                                Spacer()
                                Text(month.season).font(.caption).foregroundStyle(Theme.mist)
                            }
                            LazyVGrid(columns: columns, spacing: 6) {
                                ForEach(1...month.length, id: \.self) { dayOfMonth in
                                    if let day = pack.calendar.gameDay(monthIndex: index, day: dayOfMonth) {
                                        DayCell(day: day, dayOfMonth: dayOfMonth, present: present)
                                    }
                                }
                            }
                        }
                    }
                }
                .padding()
                .frame(maxWidth: 700)
                .frame(maxWidth: .infinity)
            }
        }
        .nightBackground()
        .navigationTitle("Calendar")
    }

    private func upcoming(_ present: PresentState) -> some View {
        let start = present.gameDayNow
        let next = start <= 366 ? (start...366).filter { game.dayType($0) != .ordinary }.prefix(3) : []
        return VStack(alignment: .leading, spacing: 8) {
            Text("Coming up").font(.headline).foregroundStyle(Theme.gold)
            if next.isEmpty {
                Text("No more special days this year.").foregroundStyle(Theme.mist)
            }
            ForEach(Array(next), id: \.self) { day in
                Label {
                    Text("\(specialLabel(game.dayType(day))?.replacingOccurrences(of: " tonight", with: "") ?? "") · Day \(day) · \(game.fictionalDateText(day))")
                } icon: {
                    Image(systemName: specialSymbol(game.dayType(day)))
                }
                .font(.subheadline)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.navyRaised, in: RoundedRectangle(cornerRadius: 14))
        .accessibilityIdentifier("upcoming_specials")
    }

    private var legend: some View {
        HStack(spacing: 14) {
            legendItem(Theme.gold, "Written")
            legendItem(Theme.ember, "Missed")
            Label("Event", systemImage: "star.fill")
            Label("Lead", systemImage: "key.fill")
        }
        .font(.caption)
        .foregroundStyle(Theme.mist)
    }

    private func legendItem(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(text)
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
        let cell = VStack(spacing: 2) {
            Text("\(dayOfMonth)").font(.footnote.weight(isToday ? .bold : .regular))
            if game.dayType(day) != .ordinary {
                Image(systemName: specialSymbol(game.dayType(day))).font(.system(size: 8))
            } else {
                Color.clear.frame(height: 8)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 40)
        .background(background, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(border, lineWidth: isToday ? 2 : 1))
        .foregroundStyle(written ? Theme.navy : (isFuture ? Theme.mist.opacity(0.6) : Theme.parchment))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityIdentifier("calendar_day_\(day)")

        if written {
            NavigationLink { EntryDetailView(day: day) } label: { cell }.buttonStyle(.plain)
        } else if missed {
            NavigationLink { EntryEditorView(mode: .day(day)) } label: { cell }.buttonStyle(.plain)
        } else {
            cell
        }
    }

    private var background: Color { written ? Theme.gold : Theme.navyRaised }
    private var border: Color { isToday ? Theme.gold : (missed ? Theme.ember : .clear) }

    private var accessibilityText: String {
        var parts = ["Day \(day)", game.fictionalDateText(day)]
        if let label = specialLabel(game.dayType(day)) { parts.append(label.replacingOccurrences(of: " tonight", with: "")) }
        if written { parts.append("written") } else if missed { parts.append("missed, tap to make up") }
        if isToday { parts.append("today") }
        return parts.joined(separator: ", ")
    }
}
