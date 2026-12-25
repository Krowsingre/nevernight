import EverlightCore
import SwiftUI

/// After Day 366: the restoration picture, its entry, and the ending.
struct YearEndView: View {
    @Environment(GameModel.self) private var game

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            RestorationGrid(earned: Set(game.earnedLeadNumbers))
            Text("\(game.earnedLeadNumbers.count) of 12 pieces restored")
                .font(.headline)
                .foregroundStyle(Theme.gold)
                .accessibilityIdentifier("restoration_count")
            if !game.state.restorationCompleted {
                if let prompt = game.pack?.restorationPrompt {
                    ParchmentCard { Text(prompt.text).font(Theme.journal(.title3)) }
                }
                NavigationLink("Write the restoration") { EntryEditorView(mode: .restoration) }
                    .buttonStyle(GoldButtonStyle())
                    .accessibilityIdentifier("write_restoration")
            } else if let revealed = game.state.revealedEnding {
                EndingView(ending: revealed.ending)
            } else {
                Text("The restoration is written. The ending awaits.")
                    .foregroundStyle(Theme.mist)
                Button("Read the ending") { game.revealEnding() }
                    .buttonStyle(GoldButtonStyle())
                    .accessibilityIdentifier("reveal_ending")
            }
            if let present = game.present, !present.missedDays.isEmpty {
                Text("Days made up from now on count toward completion, not the ending.")
                    .font(.footnote)
                    .foregroundStyle(Theme.mist)
            }
        }
    }
}

/// Twelve picture pieces; one appears for each lead whose entry was written.
struct RestorationGrid: View {
    let earned: Set<Int>
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 4)

    var body: some View {
        LazyVGrid(columns: columns, spacing: 4) {
            ForEach(1...12, id: \.self) { number in
                ZStack {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(earned.contains(number) ? AnyShapeStyle(piece(number)) : AnyShapeStyle(Theme.navyRaised))
                    if !earned.contains(number) {
                        Text("\(number)").font(.caption).foregroundStyle(Theme.mist)
                    }
                }
                .aspectRatio(1, contentMode: .fit)
                .accessibilityLabel(earned.contains(number) ? "Piece \(number), restored" : "Piece \(number), missing")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("restoration_grid")
    }

    /// A placeholder for the author's picture piece art.
    private func piece(_ number: Int) -> LinearGradient {
        let hue = Double(number) / 12
        return LinearGradient(colors: [Color(hue: hue, saturation: 0.35, brightness: 0.85), Theme.gold],
                              startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

struct EndingView: View {
    @Environment(GameModel.self) private var game
    let ending: Ending

    var body: some View {
        if let endings = game.pack?.endings {
            VStack(alignment: .leading, spacing: 14) {
                Text(ending.isCanon ? "The true ending" : "An ending").font(Theme.heading())
                ParchmentCard {
                    switch ending {
                    case .special:
                        Text(endings.trueEnding.text).font(Theme.journal())
                        Divider()
                        Text(endings.specialAddition.text).font(Theme.journal())
                    case .trueEnding: Text(endings.trueEnding.text).font(Theme.journal())
                    case .nonCanonA: Text(endings.nonCanonA.text).font(Theme.journal())
                    case .nonCanonB: Text(endings.nonCanonB.text).font(Theme.journal())
                    case .nonCanonC: Text(endings.nonCanonC.text).font(Theme.journal())
                    }
                }
            }
            .accessibilityIdentifier("ending_text")
        }
    }
}
