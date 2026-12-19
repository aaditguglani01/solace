import SwiftUI

enum AppTab: String, CaseIterable, Identifiable {
    case home = "Home"
    case planner = "Planner"
    case time = "Time"
    case habits = "Habits"
    case todo = "To-Do"
    case syllabus = "Syllabus"
    case ambient = "Ambient"
    case year = "Year"
    var id: Self { self }

    var icon: String {
        switch self {
        case .home: return "circle.circle"
        case .planner: return "calendar"
        case .time: return "timer"
        case .habits: return "checkmark.seal"
        case .todo: return "checklist"
        case .syllabus: return "book.closed"
        case .ambient: return "sparkles"
        case .year: return "star"
        }
    }
}

/// Shared palette for the pitch-black look.
enum Ink {
    // Translucent, so they sit nicely on any theme's background (identical to before on black).
    static let background = Color.black
    static let surface = Color.white.opacity(0.06)
    static let stroke = Color.white.opacity(0.15)
    static let dim = Color.white.opacity(0.25)
    static let label = Color.white.opacity(0.52)
}

struct ContentView: View {
    @AppStorage("selectedTab") private var tab: AppTab = .home
    @EnvironmentObject private var theme: ThemeManager
    @EnvironmentObject private var year: YearStore
    @AppStorage("focus.active") private var focusActive = false
    private let welcomeYear = State<Int?>(initialValue: nil)

    var body: some View {
        ZStack(alignment: .bottom) {
            Group {
                switch tab {
                case .home: HomeView()
                case .planner: PlannerView()
                case .time: TimeView()
                case .habits: HabitsView()
                case .todo: TodoView()
                case .syllabus: SyllabusView()
                case .ambient: AmbientView()
                case .year: YearView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.top, 26)      // room for the window buttons
            .padding(.bottom, 64)   // room for the tab bar

            TabPill(selection: $tab)
                .padding(.bottom, 16)

            FocusEventToast()
                .padding(.bottom, 74)
        }
        .overlay(alignment: .topTrailing) {
            SettingsLink {
                Image(systemName: "gearshape")
                    .font(.system(size: 13))
                    .foregroundStyle(Ink.label)
                    .frame(width: 26, height: 26)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Settings")
            .padding(.top, 8)
            .padding(.trailing, 12)
        }
        .overlay {
            if focusActive { FocusOverlay().transition(.opacity) }
        }
        .animation(.easeInOut(duration: 0.3), value: focusActive)
        .id(theme.key) // redraw everything when the look changes
        .background(ThemeBackground())
        .onAppear {
            // New-year moment: the first time Solace opens in a new year (from 1 January).
            let y = Calendar.current.component(.year, from: Date())
            if y >= 2027 && !year.data.welcomedYears.contains(y) { welcomeYear.wrappedValue = y }
        }
        .sheet(item: Binding(get: { welcomeYear.wrappedValue.map { WelcomeYear(year: $0) } },
                             set: { welcomeYear.wrappedValue = $0?.year })) { w in
            NewYearSheet(y: w.year).environmentObject(year)
        }
        .preferredColorScheme(.dark)
        .tint(.white)
    }
}

/// Floating pill tab bar at the bottom.
struct TabPill: View {
    @Binding var selection: AppTab

    var body: some View {
        // Full labels when there's room; otherwise icons, with the label only on the selected tab.
        ViewThatFits(in: .horizontal) {
            pill(labels: true)
            pill(labels: false)
        }
        .padding(.horizontal, 16)
    }

    private func pill(labels: Bool) -> some View {
        HStack(spacing: 2) {
            ForEach(AppTab.allCases) { tab in
                let selected = tab == selection
                Button {
                    withAnimation(.snappy(duration: 0.22)) { selection = tab }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: tab.icon).font(.system(size: 12, weight: .medium))
                        if labels || selected {
                            Text(tab.rawValue).font(.system(size: 13, weight: .medium))
                        }
                    }
                    .foregroundStyle(selected ? Color.white : Ink.label)
                    .padding(.horizontal, labels || selected ? 13 : 11)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(selected ? Color.white.opacity(0.16) : .clear))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help(tab.rawValue)
            }
        }
        .padding(4)
        .background(Capsule().fill(Ink.surface))
        .overlay(Capsule().strokeBorder(Ink.stroke, lineWidth: 1))
        .fixedSize()
    }
}

/// A quiet, text-only switcher (secondary navigation inside a tab).
struct TextSwitcher<T: Hashable & Identifiable>: View {
    let items: [T]
    @Binding var selection: T
    let title: (T) -> String

    var body: some View {
        HStack(spacing: 22) {
            ForEach(items) { item in
                Button {
                    withAnimation(.snappy(duration: 0.2)) { selection = item }
                } label: {
                    Text(title(item))
                        .font(.system(size: 13, weight: selection == item ? .semibold : .regular))
                        .foregroundStyle(selection == item ? Color.white : Ink.label)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// Round button: icon or short text. `primary` = solid white with a black glyph.
struct CircleButton: View {
    var icon: String? = nil
    var text: String? = nil
    var primary = false
    var diameter: CGFloat = 52
    var help: String = ""
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Group {
                if let icon {
                    Image(systemName: icon).font(.system(size: diameter * 0.32, weight: .semibold))
                } else {
                    Text(text ?? "").font(.system(size: diameter * 0.3, weight: .semibold).monospacedDigit())
                }
            }
            .foregroundStyle(primary ? Color.black : Color.white)
            .frame(width: diameter, height: diameter)
            .background(Circle().fill(primary ? Color.white : Ink.surface))
            .overlay(Circle().strokeBorder(primary ? Color.clear : Ink.stroke, lineWidth: 1))
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

/// Two grey dots used as the ":" between big digits.
struct ColonDots: View {
    var size: CGFloat

    var body: some View {
        VStack(spacing: size * 0.32) {
            Circle().frame(width: size * 0.12, height: size * 0.12)
            Circle().frame(width: size * 0.12, height: size * 0.12)
        }
        .foregroundStyle(Color(white: 0.4))
        .padding(.horizontal, size * 0.08)
    }
}

enum TimeFormat {
    /// 1:05:09, 05:09
    static func clock(_ t: TimeInterval, forceHours: Bool = false) -> String {
        let total = max(0, Int(t.rounded(.up)))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        if h > 0 || forceHours { return String(format: "%d:%02d:%02d", h, m, s) }
        return String(format: "%02d:%02d", m, s)
    }

    /// ["05", "59", "49"] or ["04", "59"]
    static func parts(_ t: TimeInterval, forceHours: Bool) -> [String] {
        let total = max(0, Int(t.rounded(.up)))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        if h > 0 || forceHours { return [String(format: "%02d", h), String(format: "%02d", m), String(format: "%02d", s)] }
        return [String(format: "%02d", m), String(format: "%02d", s)]
    }

    /// 01:05.42 (stopwatch)
    static func precise(_ t: TimeInterval) -> String {
        let cs = Int((max(0, t) * 100).rounded(.down))
        let h = cs / 360_000, m = (cs % 360_000) / 6000, s = (cs % 6000) / 100, c = cs % 100
        if h > 0 { return String(format: "%d:%02d:%02d.%02d", h, m, s, c) }
        return String(format: "%02d:%02d.%02d", m, s, c)
    }
}

struct WelcomeYear: Identifiable {
    let year: Int
    var id: Int { year }
}
