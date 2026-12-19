import SwiftUI

// MARK: - Themes

enum ThemeID: String, CaseIterable, Identifiable {
    case midnight, ocean, wine, sage, ember, dusk, custom
    var id: Self { self }

    var title: String {
        switch self {
        case .midnight: return "Midnight"
        case .ocean: return "Ocean"
        case .wine: return "Wine"
        case .sage: return "Sage"
        case .ember: return "Ember"
        case .dusk: return "Dusk"
        case .custom: return "Custom"
        }
    }

    /// Top-left and bottom-right colours of the window background.
    var colors: [String] {
        switch self {
        case .midnight: return ["000000", "000000"]
        case .ocean: return ["07182B", "1F4C73"]
        case .wine: return ["1C060C", "5C1628"]
        case .sage: return ["08160F", "2E4D3C"]
        case .ember: return ["170B05", "5A2A0E"]
        case .dusk: return ["0E0A1F", "3E2C66"]
        case .custom: return ThemeManager.customColors
        }
    }
}

/// Appearance settings, saved in UserDefaults. Views rebuild when these change.
@MainActor
final class ThemeManager: ObservableObject {
    static let shared = ThemeManager()
    private let d = UserDefaults.standard

    @Published var theme: ThemeID { didSet { d.set(theme.rawValue, forKey: "theme.id") } }
    @Published var glass: Bool { didSet { d.set(glass, forKey: "theme.glass") } }
    @Published var dotDigits: Bool { didSet { d.set(dotDigits, forKey: "theme.dotDigits") } }
    @Published var customA: String { didSet { d.set(customA, forKey: "theme.customA") } }
    @Published var customB: String { didSet { d.set(customB, forKey: "theme.customB") } }

    init() {
        theme = ThemeID(rawValue: d.string(forKey: "theme.id") ?? "") ?? .midnight
        glass = d.object(forKey: "theme.glass") as? Bool ?? false
        dotDigits = d.bool(forKey: "theme.dotDigits")
        customA = d.string(forKey: "theme.customA") ?? "101820"
        customB = d.string(forKey: "theme.customB") ?? "3A5A80"
    }

    /// A key that changes whenever anything visual changes, used to refresh the whole window.
    var key: String { "\(theme.rawValue)-\(glass)-\(dotDigits)-\(customA)-\(customB)" }

    nonisolated static var customColors: [String] {
        let d = UserDefaults.standard
        return [d.string(forKey: "theme.customA") ?? "101820", d.string(forKey: "theme.customB") ?? "3A5A80"]
    }

    nonisolated static var glassOn: Bool { UserDefaults.standard.bool(forKey: "theme.glass") }
    nonisolated static var dotsOn: Bool { UserDefaults.standard.bool(forKey: "theme.dotDigits") }
}

/// The window background: a soft two-colour gradient with a faint light in one corner.
struct ThemeBackground: View {
    @EnvironmentObject private var theme: ThemeManager

    var body: some View {
        let c = theme.theme.colors.map { Color(nsColor: NSColor(hex: $0)) }
        ZStack {
            LinearGradient(colors: c, startPoint: .topLeading, endPoint: .bottomTrailing)
            if theme.theme != .midnight {
                RadialGradient(colors: [Color.white.opacity(0.07), .clear], center: .topTrailing, startRadius: 10, endRadius: 700)
                RadialGradient(colors: [Color.black.opacity(0.35), .clear], center: .bottomLeading, startRadius: 10, endRadius: 600)
            }
        }
        .ignoresSafeArea()
    }
}

// MARK: - Dot-matrix numbers

/// Draws digits as a 5×7 grid of dots, like an LED display.
struct DotText: View {
    let text: String
    var height: CGFloat
    var color: Color = .white

    private static let glyphs: [Character: [String]] = [
        "0": ["01110", "10001", "10011", "10101", "11001", "10001", "01110"],
        "1": ["00100", "01100", "00100", "00100", "00100", "00100", "01110"],
        "2": ["01110", "10001", "00001", "00010", "00100", "01000", "11111"],
        "3": ["11110", "00001", "00001", "01110", "00001", "00001", "11110"],
        "4": ["00010", "00110", "01010", "10010", "11111", "00010", "00010"],
        "5": ["11111", "10000", "11110", "00001", "00001", "10001", "01110"],
        "6": ["00110", "01000", "10000", "11110", "10001", "10001", "01110"],
        "7": ["11111", "00001", "00010", "00100", "01000", "01000", "01000"],
        "8": ["01110", "10001", "10001", "01110", "10001", "10001", "01110"],
        "9": ["01110", "10001", "10001", "01111", "00001", "00010", "01100"],
        ":": ["0", "0", "1", "0", "1", "0", "0"],
        ".": ["0", "0", "0", "0", "0", "0", "1"],
        "-": ["000", "000", "000", "111", "000", "000", "000"],
        " ": ["00", "00", "00", "00", "00", "00", "00"],
        "%": ["11001", "11010", "00010", "00100", "01000", "01011", "10011"],
    ]

    var body: some View {
        let pitch = height / 7
        let chars = Array(text)
        let widths = chars.map { (Self.glyphs[$0]?.first?.count ?? 5) }
        let total = CGFloat(widths.reduce(0, +) + max(0, chars.count - 1)) * pitch
        Canvas { ctx, _ in
            var x: CGFloat = 0
            for (i, ch) in chars.enumerated() {
                let rows = Self.glyphs[ch] ?? Self.glyphs[" "]!
                for (r, row) in rows.enumerated() {
                    for (c, bit) in row.enumerated() {
                        let rect = CGRect(x: x + CGFloat(c) * pitch + pitch * 0.1, y: CGFloat(r) * pitch + pitch * 0.1,
                                          width: pitch * 0.8, height: pitch * 0.8)
                        ctx.fill(Path(ellipseIn: rect), with: .color(bit == "1" ? color : color.opacity(0.07)))
                    }
                }
                x += CGFloat(widths[i] + 1) * pitch
            }
        }
        .frame(width: total, height: height)
        .accessibilityLabel(text)
    }
}

/// A big number: regular SF digits, or dot-matrix when that's turned on in Settings.
struct BigNumber: View {
    let text: String
    var size: CGFloat
    var color: Color = .white

    var body: some View {
        if ThemeManager.dotsOn {
            DotText(text: text, height: size * 0.72, color: color)
                .padding(.vertical, size * 0.12)
        } else {
            Text(text)
                .font(.system(size: size, weight: .regular).monospacedDigit())
                .foregroundStyle(color)
        }
    }
}
