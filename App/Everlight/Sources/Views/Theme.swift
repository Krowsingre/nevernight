import SwiftUI

/// The native design system for Design III (docs/mockups/design-iii).
/// Every colour, type style, spacing step, radius and shared component lives
/// here; screens use these names, never raw values.
enum Theme {
    // MARK: Colour
    static let midnight = Color(hex: 0x10162B)
    static let midnightRaised = Color(hex: 0x172340)
    static let sidebar = Color(hex: 0x121A32)
    static let gold = Color(hex: 0xEDCB87)
    // Darker than the prototype's #775120: small text on parchment measured
    // below 4.5:1 in the accessibility audit. #5E3F14 is about 8:1.
    static let goldOnPaper = Color(hex: 0x5E3F14)
    static let parchment = Color(hex: 0xF7EFDE)
    static let paperBright = Color(hex: 0xFFF9ED)
    static let ink = Color(hex: 0x30291F)
    // Darker than the prototype's #6C604E for the same reason; about 7:1.
    static let inkSoft = Color(hex: 0x574C3C)
    static let teal = Color(hex: 0x193F3B)
    static let mist = Color(hex: 0xB6BFD6)
    static let ember = Color(hex: 0xE1A790)
    static let hairline = Color.white.opacity(0.13)
    static let paperLine = Color(hex: 0x483714).opacity(0.19)

    // Kept for screens written before Design III.
    static let navy = midnight
    static let navyRaised = midnightRaised

    // MARK: Type (scales with Dynamic Type)
    static func display(_ style: Font.TextStyle = .largeTitle) -> Font { .system(style, design: .serif) }
    static func heading(_ style: Font.TextStyle = .title2) -> Font { .system(style, design: .serif) }
    static func journal(_ style: Font.TextStyle = .body) -> Font { .system(style, design: .serif) }
    static let tag = Font.caption2.weight(.semibold)

    // MARK: Spacing and shape
    enum Space {
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
        static let xl: CGFloat = 24
        static let xxl: CGFloat = 32
    }

    enum Radius {
        static let card: CGFloat = 18
        static let hero: CGFloat = 21
        static let control: CGFloat = 12
        static let tile: CGFloat = 9
    }

    /// The narrowest readable column for wide screens.
    static let readableWidth: CGFloat = 1060
    static let minimumTarget: CGFloat = 44
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

// MARK: Components

/// A small uppercase label, such as the fictional date or "Lead".
struct TagText: View {
    let text: String
    var color: Color = Theme.gold

    var body: some View {
        // Wraps rather than truncating, at any width and text size. No extra
        // letter spacing: tracked text was measured as clipped at large sizes.
        Text(text.uppercased()).font(Theme.tag).foregroundStyle(color)
            .lineLimit(nil)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// The parchment card the night's prompt sits on, with its inset gold rule.
struct ParchmentCard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) { content }
            .padding(Theme.Space.xl)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.parchment, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.Radius.card - 6)
                    .strokeBorder(Theme.goldOnPaper.opacity(0.34), lineWidth: 1)
                    .padding(8)
                    .accessibilityHidden(true)
            )
            .foregroundStyle(Theme.ink)
            .environment(\.colorScheme, .light)
    }
}

/// The main action on night screens: gold, full width.
struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .padding(.vertical, Theme.Space.m + 2)
            .padding(.horizontal, Theme.Space.l)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(Theme.gold.opacity(configuration.isPressed ? 0.75 : 1),
                        in: RoundedRectangle(cornerRadius: Theme.Radius.control))
            .foregroundStyle(Theme.midnight)
            .contentShape(Rectangle())
    }
}

/// The main action on parchment surfaces: deep teal.
struct TealButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .padding(.vertical, Theme.Space.m)
            .padding(.horizontal, Theme.Space.l)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(Theme.teal.opacity(configuration.isPressed ? 0.8 : 1),
                        in: RoundedRectangle(cornerRadius: Theme.Radius.control))
            .foregroundStyle(Color(hex: 0xFFF7E6))
    }
}

/// A quiet bordered action, such as "Rewind Time" in the calendar.
struct OutlineButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.medium))
            .padding(Theme.Space.m)
            .frame(maxWidth: .infinity, minHeight: Theme.minimumTarget)
            .background(configuration.isPressed ? Theme.hairline : .clear,
                        in: RoundedRectangle(cornerRadius: Theme.Radius.control + 4))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control + 4).strokeBorder(Theme.hairline))
    }
}

/// A gold text link with a chevron, such as "Calendar ›".
struct LinkLabel: View {
    let title: String
    var body: some View {
        HStack(spacing: Theme.Space.xs) {
            Text(title)
            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).accessibilityHidden(true)
        }
        .font(.subheadline.weight(.medium))
        .foregroundStyle(Theme.gold)
        .frame(minHeight: Theme.minimumTarget)
    }
}

/// A list row with an icon badge, as in Coming up, the Journal and missed days.
struct ItemRow: View {
    let symbol: String
    let title: String
    let subtitle: String
    var showsChevron = true
    /// Set only for journal previews, which are cut short on purpose. Other
    /// rows show their whole subtitle at every text size.
    var previewLines: Int?
    @ScaledMetric(relativeTo: .body) private var badgeWidth: CGFloat = 42
    @ScaledMetric(relativeTo: .body) private var badgeHeight: CGFloat = 46
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: Theme.Space.m) {
            Image(systemName: symbol)
                .font(.body)
                .foregroundStyle(Theme.gold)
                .frame(width: badgeWidth, height: badgeHeight)
                .background(Theme.midnightRaised, in: RoundedRectangle(cornerRadius: Theme.Radius.tile))
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.tile).strokeBorder(Theme.gold.opacity(0.4)))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.medium)).foregroundStyle(Theme.parchment)
                Text(subtitle).font(.subheadline).foregroundStyle(Theme.mist)
                    .lineLimit(typeSize.isAccessibilitySize ? nil : previewLines)
                    .fixedSize(horizontal: false, vertical: previewLines == nil)
                    .accessibilityIdentifier(previewLines == nil ? "row_detail" : "row_subtitle")
            }
            Spacer(minLength: 0)
            if showsChevron {
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.mist)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, Theme.Space.m)
        .frame(minHeight: Theme.minimumTarget)
        .contentShape(Rectangle())
    }
}

/// A labelled figure, as in Progress and the rewind confirmation.
struct StatTile: View {
    let label: String
    let value: String
    var onPaper = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            Text(label).font(.subheadline).foregroundStyle(onPaper ? Theme.inkSoft : Theme.mist)
            Text(value).font(Theme.heading(.title2)).foregroundStyle(onPaper ? Theme.ink : Theme.parchment)
                .minimumScaleFactor(0.7)
        }
        .padding(Theme.Space.m + 2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(onPaper ? Theme.goldOnPaper.opacity(0.08) : Theme.midnightRaised,
                    in: RoundedRectangle(cornerRadius: Theme.Radius.control))
        .accessibilityElement(children: .combine)
    }
}

extension View {
    /// The midnight background behind every screen.
    func nightBackground() -> some View {
        background(Theme.midnight.ignoresSafeArea())
            .foregroundStyle(Theme.parchment)
            .tint(Theme.gold)
    }

    /// Centres content at a readable width on wide screens.
    func readableColumn() -> some View {
        frame(maxWidth: Theme.readableWidth).frame(maxWidth: .infinity)
    }
}
