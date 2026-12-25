import SwiftUI

/// Colours and type from the mockups (docs/mockups/README.md).
enum Theme {
    static let navy = Color(red: 0x12 / 255, green: 0x18 / 255, blue: 0x2E / 255)
    static let navyRaised = Color(red: 0x1C / 255, green: 0x24 / 255, blue: 0x42 / 255)
    static let gold = Color(red: 0xE9 / 255, green: 0xC7 / 255, blue: 0x7B / 255)
    static let parchment = Color(red: 0xF3 / 255, green: 0xEB / 255, blue: 0xDA / 255)
    static let ink = Color(red: 0x2A / 255, green: 0x22 / 255, blue: 0x18 / 255)
    static let mist = Color(red: 0x9A / 255, green: 0xA3 / 255, blue: 0xC4 / 255)
    static let ember = Color(red: 0xE0 / 255, green: 0x8A / 255, blue: 0x6E / 255)

    static func heading(_ style: Font.TextStyle = .title2) -> Font { .system(style, design: .serif).weight(.semibold) }
    static func journal(_ style: Font.TextStyle = .body) -> Font { .system(style, design: .serif) }
}

/// A parchment card, as the night's card and entries appear in the mockups.
struct ParchmentCard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.parchment, in: RoundedRectangle(cornerRadius: 14))
            .foregroundStyle(Theme.ink)
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.gold.opacity(0.6), lineWidth: 1))
    }
}

struct GoldButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .background(Theme.gold.opacity(configuration.isPressed ? 0.75 : 1), in: Capsule())
            .foregroundStyle(Theme.navy)
    }
}

extension View {
    /// The navy night background used behind every screen.
    func nightBackground() -> some View {
        background(Theme.navy.ignoresSafeArea())
            .foregroundStyle(Theme.parchment)
            .tint(Theme.gold)
    }
}
