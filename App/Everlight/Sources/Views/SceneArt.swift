import SwiftUI

/// The colours of one season's landscape. The author's art can replace the
/// drawn scene: an image named "scene-season-N" (N from 1) in the asset catalog
/// or content pack is shown instead.
struct SceneStyle: Equatable {
    var skyTop: Color
    var skyMiddle: Color
    var horizon: Color
    var water: Color
    var moon: Color
    var far: Color
    var middle: Color
    var near: Color
    var silhouette: Color

    static let seasons: [SceneStyle] = [
        // First season: the Design III moonrise.
        SceneStyle(skyTop: Color(hex: 0x111D41), skyMiddle: Color(hex: 0x496889), horizon: Color(hex: 0xEDB688),
                   water: Color(hex: 0x263E58), moon: Color(hex: 0xFFE4AB), far: Color(hex: 0x62758B),
                   middle: Color(hex: 0x354D69), near: Color(hex: 0x1C354E), silhouette: Color(hex: 0x0C1B30)),
        SceneStyle(skyTop: Color(hex: 0x0F2238), skyMiddle: Color(hex: 0x3E7184), horizon: Color(hex: 0xF2CF8E),
                   water: Color(hex: 0x1F4450), moon: Color(hex: 0xFFF0C4), far: Color(hex: 0x5D8379),
                   middle: Color(hex: 0x2F5A55), near: Color(hex: 0x1A3B3A), silhouette: Color(hex: 0x0B2223)),
        SceneStyle(skyTop: Color(hex: 0x1D1838), skyMiddle: Color(hex: 0x6B4F72), horizon: Color(hex: 0xE89A6B),
                   water: Color(hex: 0x342A44), moon: Color(hex: 0xFFD49A), far: Color(hex: 0x7A6175),
                   middle: Color(hex: 0x4D3B55), near: Color(hex: 0x2D2438), silhouette: Color(hex: 0x171324)),
        SceneStyle(skyTop: Color(hex: 0x0E1730), skyMiddle: Color(hex: 0x4D5F80), horizon: Color(hex: 0xC9D6E6),
                   water: Color(hex: 0x2A3A55), moon: Color(hex: 0xF4F6FF), far: Color(hex: 0x8C9BB2),
                   middle: Color(hex: 0x52637E), near: Color(hex: 0x2B3A54), silhouette: Color(hex: 0x121C2E))
    ]

    static func forSeason(_ index: Int) -> SceneStyle { seasons[((index % seasons.count) + seasons.count) % seasons.count] }
}

/// The illustrated environment at the top of Today and Restoration.
struct SceneArt: View {
    let seasonIndex: Int
    var label = "Moonrise over the lake and watchtower"

    var body: some View {
        Group {
            if let image = UIImage(named: "scene-season-\(seasonIndex + 1)") {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                DrawnScene(style: .forSeason(seasonIndex))
            }
        }
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityAddTraits(.isImage)
    }
}

/// A night landscape drawn in a 1000 × 350 space and scaled to fill.
private struct DrawnScene: View {
    let style: SceneStyle

    /// One pine, 100 units tall, standing on the origin.
    static let pine: [(CGFloat, CGFloat)] = [(0, -100), (-14, -54), (-7, -58), (-23, -20), (-12, -25), (-30, 7),
                                              (30, 7), (12, -25), (23, -20), (7, -58), (14, -54)]

    var body: some View {
        Canvas { context, size in
            let scale = max(size.width / 1000, size.height / 350)
            let dx = (size.width - 1000 * scale) / 2
            let dy = (size.height - 350 * scale) / 2
            func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: dx + x * scale, y: dy + y * scale) }
            func polygon(_ points: [(CGFloat, CGFloat)]) -> Path {
                var path = Path()
                path.addLines(points.map { p($0.0, $0.1) })
                path.closeSubpath()
                return path
            }

            // Sky.
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(
                Gradient(stops: [.init(color: style.skyTop, location: 0), .init(color: style.skyMiddle, location: 0.41),
                                 .init(color: style.horizon, location: 0.64), .init(color: style.water, location: 1)]),
                startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))

            // Stars, the same on every draw.
            var seed: UInt64 = 92
            func random() -> CGFloat {
                seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                return CGFloat(seed >> 33) / CGFloat(1 << 31)
            }
            for _ in 0..<160 {
                let center = p(random() * 1000, random() * 180)
                let radius = (random() * 1.35 + 0.26) * scale
                context.opacity = Double(random())
                context.fill(Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)),
                             with: .color(Color(hex: 0xFFF8DA)))
            }
            context.opacity = 1

            // Moon and glow.
            let moon = p(637, 130)
            context.fill(Path(ellipseIn: CGRect(x: moon.x - 135 * scale, y: moon.y - 135 * scale, width: 270 * scale, height: 270 * scale)),
                         with: .radialGradient(Gradient(colors: [style.moon.opacity(0.6), style.moon.opacity(0)]),
                                               center: moon, startRadius: 0, endRadius: 135 * scale))
            context.fill(Path(ellipseIn: CGRect(x: moon.x - 46 * scale, y: moon.y - 46 * scale, width: 92 * scale, height: 92 * scale)),
                         with: .color(style.moon))

            // Mountains, far to near.
            context.fill(polygon([(0, 170), (200, 79), (378, 178), (455, 130), (555, 196), (617, 165), (705, 201), (843, 102),
                                  (1000, 177), (1000, 232), (0, 232)]), with: .color(style.far))
            context.fill(polygon([(0, 155), (120, 134), (232, 152), (329, 119), (530, 209), (587, 196), (654, 215), (818, 142),
                                  (1000, 210), (1000, 236), (0, 236)]), with: .color(style.middle))
            context.fill(polygon([(0, 129), (250, 185), (400, 201), (524, 236), (0, 236)]), with: .color(style.near))
            context.fill(polygon([(1000, 114), (780, 195), (653, 236), (1000, 236)]), with: .color(style.near))

            // Lake and the moon's reflection.
            context.fill(polygon([(0, 236), (1000, 236), (1000, 350), (0, 350)]), with: .color(style.water))
            for i in 0..<90 {
                let width = random() * 29
                let x = 637 + (random() - 0.5) * (22 + CGFloat(i)) - random() * 20
                context.opacity = Double(random() * 0.76)
                context.fill(Path(CGRect(origin: p(x, 236 + CGFloat(i)), size: CGSize(width: width * scale, height: max(1, scale)))),
                             with: .color(style.moon))
            }
            context.opacity = 1

            // Headland and watchtower with lit windows.
            context.fill(polygon([(690, 219), (720, 207), (756, 206), (802, 180), (990, 160), (990, 253), (636, 253)]),
                         with: .color(style.silhouette))
            context.fill(polygon([(715, 214), (720, 141), (744, 141), (749, 210)]), with: .color(style.silhouette))
            context.fill(polygon([(712, 144), (732, 102), (752, 144)]), with: .color(style.silhouette))
            context.fill(polygon([(730, 112), (730, 87), (749, 92), (732, 97)]), with: .color(style.silhouette))
            let windows: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [(727, 153, 4, 12), (736, 153, 4, 12), (731, 182, 4, 7)]
            for window in windows {
                context.fill(Path(CGRect(origin: p(window.0, window.1), size: CGSize(width: window.2 * scale, height: window.3 * scale))),
                             with: .color(Color(hex: 0xFFD690)))
            }

            // Pines along both shores.
            for _ in 0..<125 {
                let x = random() * 1000
                let height = 12 + random() * 68
                let y = 328 - abs(x - 560) * 0.21 + random() * 20
                guard x < 415 || x > 790 else { continue }
                let k = height / 100
                let points: [(CGFloat, CGFloat)] = Self.pine.map { (x + $0.0 * k, y + $0.1 * k) }
                context.fill(polygon(points), with: .color(style.silhouette))
            }
            context.fill(polygon([(0, 188), (458, 305), (557, 350), (0, 350)]), with: .color(style.silhouette))
            context.fill(polygon([(1000, 192), (778, 290), (681, 350), (1000, 350)]), with: .color(style.silhouette))
        }
    }
}
