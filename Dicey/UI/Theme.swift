//
//  Theme.swift
//  Dicey
//
//  The Dicey look, taken from the app icon: a night-indigo table, a cyan d6,
//  an amber d20, and the magenta-to-green bell curve. The curve is reserved
//  for distributions; everything else stays quiet so it stands out.
//

import SwiftUI

enum Theme {
    static let night = Color(hex: 0x15123A)   // background
    static let dusk = Color(hex: 0x221D50)    // raised surfaces
    static let haze = Color(hex: 0x3A346F)    // lines and inactive bars
    static let moon = Color(hex: 0xEEEBFF)    // primary text
    static let mist = Color(hex: 0xA9A3D6)    // secondary text

    static let cyan = Color(hex: 0x3EC6F0)    // the d6: controls, first side
    static let amber = Color(hex: 0xFFA63D)   // the d20: rolling, second side
    static let orchid = Color(hex: 0xE25CE6)
    static let violet = Color(hex: 0x9A6BFF)
    static let mint = Color(hex: 0x5BE39A)    // success
    static let rose = Color(hex: 0xFF6B8B)    // failure

    static let curve = LinearGradient(colors: [orchid, violet, mint], startPoint: .leading, endPoint: .trailing)

    /// The curve's colour at `t` (0…1) from left to right. Chart marks fill
    /// gradients per mark, so bars sample this instead to share one sweep.
    static func curve(at t: Double) -> Color {
        let stops = [orchid, violet, mint].map { $0.resolve(in: EnvironmentValues()) }
        let x = min(max(t, 0), 1) * Double(stops.count - 1)
        let i = min(Int(x), stops.count - 2)
        let f = Float(x - Double(i))
        let (a, b) = (stops[i], stops[i + 1])
        return Color(Color.Resolved(red: a.red + (b.red - a.red) * f,
                                    green: a.green + (b.green - a.green) * f,
                                    blue: a.blue + (b.blue - a.blue) * f))
    }

    /// Series colours for comparisons, in the order they're assigned.
    static let series: [Color] = [cyan, amber, orchid, mint, violet, moon]

    /// Colours for a mechanic's outcomes, in order. Distinct from each other,
    /// with rose last so it rarely lands on a success.
    static func outcome(_ index: Int) -> Color {
        [mint, cyan, violet, amber, orchid, moon, rose][index % 7]
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255,
                  green: Double(hex >> 8 & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

extension Font {
    /// Big result figures.
    static let figure = Font.system(.largeTitle, weight: .heavy).monospacedDigit()
    static let section = Font.system(.headline, weight: .bold)
}

nonisolated extension Double {
    /// "62.5%", or "<0.1%" / ">99.9%" so tiny chances never read as impossible.
    var percent: String {
        // Sums of many probabilities land a hair off 0 or 1; those are exact.
        if self < 1e-9 { return "0%" }
        if self > 1 - 1e-9 { return "100%" }
        if self < 0.0005 { return "<0.1%" }
        if self > 0.9995 { return ">99.9%" }
        return formatted(.percent.precision(.fractionLength(1)))
    }
}

// MARK: - Die glyphs

/// A flat outline of each die's silhouette, drawn like the icon's line art.
struct DieShape: Shape {
    let kind: DieKind

    func path(in rect: CGRect) -> Path {
        let r = min(rect.width, rect.height) / 2
        let c = CGPoint(x: rect.midX, y: rect.midY)
        func polygon(_ n: Int) -> Path {
            Path { p in
                for i in 0..<n {
                    let a = -.pi / 2 + Double(i) * 2 * .pi / Double(n)
                    let pt = CGPoint(x: c.x + r * cos(a), y: c.y + r * sin(a))
                    i == 0 ? p.move(to: pt) : p.addLine(to: pt)
                }
                p.closeSubpath()
            }
        }

        switch kind {
        case .fudge, .standard(6):
            return Path(roundedRect: rect.insetBy(dx: r * 0.14, dy: r * 0.14), cornerRadius: r * 0.3)
        case .standard(4): return polygon(3).offsetBy(dx: 0, dy: r * 0.18)
        case .standard(8): return polygon(4)
        case .standard(10):   // a kite, the face shape of a d10
            return Path { p in
                p.move(to: CGPoint(x: c.x, y: c.y - r))
                p.addLine(to: CGPoint(x: c.x + r * 0.9, y: c.y + r * 0.15))
                p.addLine(to: CGPoint(x: c.x, y: c.y + r))
                p.addLine(to: CGPoint(x: c.x - r * 0.9, y: c.y + r * 0.15))
                p.closeSubpath()
            }
        case .standard(12): return polygon(5)
        case .standard(20): return polygon(6)
        default: return Path(ellipseIn: rect.insetBy(dx: r * 0.06, dy: r * 0.06))
        }
    }
}

struct DieGlyph: View {
    let kind: DieKind
    var text: String? = nil
    var color = Theme.cyan
    var filled = false
    var size: CGFloat = 48

    var body: some View {
        ZStack {
            DieShape(kind: kind).fill(color.opacity(filled ? 1 : 0.12))
            DieShape(kind: kind).stroke(color, style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
            Text(text ?? kind.label)
                .font(.system(size: size * 0.3, weight: .bold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .foregroundStyle(filled ? Theme.night : color)
                .offset(y: kind == .standard(4) ? size * 0.12 : 0)
                .padding(size * 0.12)
        }
        .frame(width: size, height: size)
    }
}
