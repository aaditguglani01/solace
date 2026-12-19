import SwiftUI
import Charts

// MARK: - Model

struct Habit: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var icon: String = "checkmark"
    var colorHex: String = "7C9CFF"
    /// 1 = a simple tick. More than 1 = a counter (e.g. 8 glasses of water).
    var target: Int = 1
    /// Calendar weekdays it's scheduled on (1 = Sunday … 7 = Saturday). Empty = every day.
    var weekdays: [Int] = []
    var createdAt: Date = Calendar.current.startOfDay(for: Date())
    /// Months this habit is part of ("yyyy-MM"). From `activeFrom` (inclusive) up to `activeUntil` (exclusive).
    /// nil = no limit. Changing habits in one month only affects that month and later ones.
    var activeFrom: String?
    var activeUntil: String?

    func isActive(inMonth key: String) -> Bool {
        if let f = activeFrom, key < f { return false }
        if let u = activeUntil, key >= u { return false }
        return true
    }

    var color: Color { Color(nsColor: NSColor(hex: colorHex)) }

    func isScheduled(on day: Date) -> Bool {
        let cal = Calendar.current
        guard isActive(inMonth: MonthKey.of(day)) else { return false }
        return weekdays.isEmpty || weekdays.contains(cal.component(.weekday, from: day))
    }
}

/// What makes a day a "Pass". A day passes if ANY enabled rule is met.
struct PassRules: Codable, Equatable {
    /// At least `minDone` of the day's scheduled habits are done.
    var countEnabled = true
    var minDone = 5
    /// All of these specific habits are done.
    var specificEnabled = false
    var specificHabits: [UUID] = []
    /// Studied at least this many hours (from Stats). Counts toward a pass only; never ticks a habit.
    var studyEnabled = false
    var studyHours: Double = 8
    /// Lets you mark a day as a pass by hand.
    var manualEnabled = false

    var anyEnabled: Bool { countEnabled || specificEnabled || studyEnabled || manualEnabled }
}

struct HabitData: Codable, Equatable {
    var habits: [Habit] = []
    /// "yyyy-MM-dd" → habit id → count done that day.
    var log: [String: [String: Int]] = [:]
    var rules = PassRules()
    /// Days marked as a pass by hand.
    var manualPasses: [String] = []
}

enum MonthKey {
    static func of(_ d: Date) -> String { String(DayKey.of(d).prefix(7)) }
}

enum DayKey {
    private static let f: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
    static func of(_ d: Date) -> String { f.string(from: d) }
    static func date(_ k: String) -> Date? { f.date(from: k) }
}

enum PassReason: Equatable {
    case count, specific, study, manual
    var text: String {
        switch self {
        case .count: return "habit goal"
        case .specific: return "key habits"
        case .study: return "study hours"
        case .manual: return "marked by you"
        }
    }
}

@MainActor
final class HabitStore: ObservableObject {
    static let shared = HabitStore()

    @Published var data: HabitData {
        didSet { saver.schedule(data) }
    }
    private let saver = DebouncedSaver<HabitData>("habits.json")
    func flush() { saver.flush() }

    init() {
        data = Storage.load(HabitData.self, "habits.json") ?? HabitData()
    }

    var habits: [Habit] { data.habits }
    var rules: PassRules {
        get { data.rules }
        set { data.rules = newValue }
    }

    // Editing
    func save(_ h: Habit) {
        if let i = data.habits.firstIndex(where: { $0.id == h.id }) { data.habits[i] = h } else { data.habits.append(h) }
    }

    func delete(_ id: UUID) {
        data.habits.removeAll { $0.id == id }
        data.rules.specificHabits.removeAll { $0 == id }
    }

    func habits(inMonth d: Date) -> [Habit] {
        let k = MonthKey.of(d)
        return data.habits.filter { $0.isActive(inMonth: k) }
    }

    /// Drops a habit from this month onwards; earlier months keep it and its ticks.
    /// If it never existed before this month, it's removed completely.
    func remove(_ id: UUID, fromMonthOf d: Date) {
        guard let i = data.habits.firstIndex(where: { $0.id == id }) else { return }
        let k = MonthKey.of(d)
        let h = data.habits[i]
        let startedBefore: Bool = {
            if let f = h.activeFrom { return f < k }
            let firstTick = data.log.filter { $0.value[h.id.uuidString] != nil }.keys.min().map { String($0.prefix(7)) }
            let created = MonthKey.of(h.createdAt)
            return min(firstTick ?? created, created) < k
        }()
        if startedBefore {
            data.habits[i].activeUntil = k
            // Clear any ticks from this month onwards so they don't count.
            for key in data.log.keys where key >= k + "-01" {
                data.log[key]?.removeValue(forKey: h.id.uuidString)
                if data.log[key]?.isEmpty == true { data.log.removeValue(forKey: key) }
            }
        } else {
            delete(id)
        }
    }

    func move(from: IndexSet, to: Int) { data.habits.move(fromOffsets: from, toOffset: to) }

    // Logging (always by hand)
    func count(_ h: Habit, on day: Date) -> Int { data.log[DayKey.of(day)]?[h.id.uuidString] ?? 0 }
    func isDone(_ h: Habit, on day: Date) -> Bool { count(h, on: day) >= max(1, h.target) }

    func setCount(_ h: Habit, on day: Date, _ n: Int) {
        let key = DayKey.of(day)
        var dayLog = data.log[key] ?? [:]
        let v = max(0, min(n, max(1, h.target)))
        if v == 0 { dayLog.removeValue(forKey: h.id.uuidString) } else { dayLog[h.id.uuidString] = v }
        if dayLog.isEmpty { data.log.removeValue(forKey: key) } else { data.log[key] = dayLog }
    }

    /// Tick / untick, or +1 for a counter (wrapping to 0 after the target).
    func tap(_ h: Habit, on day: Date) {
        let c = count(h, on: day), t = max(1, h.target)
        setCount(h, on: day, t == 1 ? (c >= 1 ? 0 : 1) : (c >= t ? 0 : c + 1))
    }

    func toggleManualPass(_ day: Date) {
        let k = DayKey.of(day)
        if let i = data.manualPasses.firstIndex(of: k) { data.manualPasses.remove(at: i) } else { data.manualPasses.append(k) }
    }

    /// First day the tracker counts: the earliest habit creation or the earliest tick, whichever is first.
    var trackingStart: Date? {
        let cal = Calendar.current
        var dates = habits.map { cal.startOfDay(for: $0.createdAt) }
        if let k = data.log.keys.min(), let d = DayKey.date(k) { dates.append(d) }
        return dates.min()
    }

    /// Past or today, and on/after tracking started. Only these days are judged pass / not pass.
    func isTracked(_ day: Date) -> Bool {
        let cal = Calendar.current
        let d = cal.startOfDay(for: day)
        guard let start = trackingStart, !habits.isEmpty else { return false }
        return d >= start && d <= cal.startOfDay(for: Date())
    }

    // Day summaries
    func scheduled(on day: Date) -> [Habit] { habits.filter { $0.isScheduled(on: day) } }
    func doneCount(on day: Date) -> Int { scheduled(on: day).filter { isDone($0, on: day) }.count }

    func completion(on day: Date) -> Double {
        let s = scheduled(on: day)
        return s.isEmpty ? 0 : Double(s.filter { isDone($0, on: day) }.count) / Double(s.count)
    }

    func passReasons(on day: Date) -> [PassReason] {
        let r = data.rules
        var out: [PassReason] = []
        let done = doneCount(on: day)
        if r.countEnabled, r.minDone > 0, done >= min(r.minDone, max(1, scheduled(on: day).count)), done > 0 { out.append(.count) }
        if r.specificEnabled, !r.specificHabits.isEmpty {
            let req = habits.filter { r.specificHabits.contains($0.id) }
            if !req.isEmpty, req.allSatisfy({ isDone($0, on: day) }) { out.append(.specific) }
        }
        if r.studyEnabled, FocusLog.shared.seconds(on: day) >= r.studyHours * 3600 { out.append(.study) }
        if r.manualEnabled, data.manualPasses.contains(DayKey.of(day)) { out.append(.manual) }
        return out
    }

    func isPass(_ day: Date) -> Bool { !passReasons(on: day).isEmpty }

    /// Habit-specific streak of consecutive scheduled days done (ending today or yesterday).
    func streak(_ h: Habit, now: Date = Date()) -> Int {
        let cal = Calendar.current
        var day = cal.startOfDay(for: now)
        if !isDone(h, on: day), let y = cal.date(byAdding: .day, value: -1, to: day) { day = y }
        var n = 0
        for _ in 0..<1000 {
            if h.isScheduled(on: day) {
                guard isDone(h, on: day) else { break }
                n += 1
            } else if day < (trackingStart ?? day) { break }
            guard let p = cal.date(byAdding: .day, value: -1, to: day) else { break }
            day = p
        }
        return n
    }

    func passStreak(now: Date = Date()) -> Int {
        let cal = Calendar.current
        var day = cal.startOfDay(for: now)
        if !isPass(day), let y = cal.date(byAdding: .day, value: -1, to: day) { day = y }
        var n = 0
        while isTracked(day), isPass(day), n < 3650 {
            n += 1
            guard let p = cal.date(byAdding: .day, value: -1, to: day) else { break }
            day = p
        }
        return n
    }

    /// Days of a month, up to `limit` (e.g. today).
    static func days(inMonthOf date: Date) -> [Date] {
        let cal = Calendar.current
        guard let interval = cal.dateInterval(of: .month, for: date),
              let n = cal.range(of: .day, in: .month, for: date)?.count else { return [] }
        return (0..<n).compactMap { cal.date(byAdding: .day, value: $0, to: interval.start) }
    }
}

// MARK: - Palette helpers

enum HabitPalette {
    static let colors = ["FF6B6B", "FF9F43", "FECA57", "1DD1A1", "48DBFB", "7C9CFF", "A55EEA", "FF6FB5", "C8D6E5", "FFFFFF"]
    static let icons = ["checkmark", "book.fill", "figure.run", "dumbbell.fill", "drop.fill", "bed.double.fill",
                        "fork.knife", "brain.head.profile", "iphone.slash", "sun.max.fill", "moon.fill", "leaf.fill",
                        "pencil", "graduationcap.fill", "music.note", "heart.fill", "figure.walk", "cup.and.saucer.fill",
                        "pills.fill", "flame.fill", "star.fill", "clock.fill", "globe", "camera.fill"]
}

let passGold = Color(red: 1.0, green: 0.78, blue: 0.28)

private func isFuture(_ d: Date) -> Bool { Calendar.current.startOfDay(for: d) > Calendar.current.startOfDay(for: Date()) }

// MARK: - Sheet (the whole Habits tab)

let tickGreen = Color(red: 0.20, green: 0.78, blue: 0.45)
let missRed = Color(red: 0.85, green: 0.30, blue: 0.30)

struct HabitsView: View {
    @EnvironmentObject private var store: HabitStore
    @EnvironmentObject private var focus: FocusLog
    private let month = State(initialValue: Date())
    private let editing = State<Habit?>(initialValue: nil)
    private let showRules = State(initialValue: false)
    private let hoverDay = State<Date?>(initialValue: nil)

    private let numW: CGFloat = 28
    private let nameW: CGFloat = 170
    private let pctW: CGFloat = 50
    private let barW: CGFloat = 96
    private var leadW: CGFloat { numW + nameW }

    var body: some View {
        let m = month.wrappedValue
        let days = HabitStore.days(inMonthOf: m)
        let tracked = days.filter { store.isTracked($0) }
        let rulesOn = store.rules.anyEnabled
        let passDays = tracked.filter { store.isPass($0) }.count
        let avg = tracked.isEmpty ? 0 : tracked.map { store.completion(on: $0) }.reduce(0, +) / Double(tracked.count)

        VStack(spacing: 16) {
            // Title bar
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Habit tracker").font(.system(size: 26, weight: .bold))
                    Text(m.formatted(.dateTime.month(.wide).year())).font(.system(size: 13)).foregroundStyle(Ink.label)
                }
                Spacer()
                arrow("chevron.left") { shift(-1) }
                Button("This month") { month.wrappedValue = Date() }
                    .buttonStyle(.plain).font(.system(size: 12, weight: .medium)).foregroundStyle(Ink.label)
                arrow("chevron.right") { shift(1) }
                Button { showRules.wrappedValue = true } label: {
                    Label("Pass rules", systemImage: "checkmark.seal")
                        .font(.system(size: 12, weight: .medium))
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(Capsule().fill(Color.white.opacity(0.07)))
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .popover(isPresented: showRules.projectedValue, arrowEdge: .bottom) {
                    PassRulesView().environmentObject(store).frame(width: 440, height: 520)
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 10)

            HStack(spacing: 12) {
                summary("Pass days", rulesOn ? "\(passDays)" : "–", rulesOn ? "of \(tracked.count) day\(tracked.count == 1 ? "" : "s")" : "set pass rules")
                summary("Habits done", "\(Int(avg * 100))%", "daily average")
                summary("Studied", FocusLog.hm(days.filter { !isFuture($0) }.map { focus.seconds(on: $0) }.reduce(0, +)), "this month")
                summary("Pass streak", rulesOn ? "\(store.passStreak())" : "–", "days in a row")
            }
            .padding(.horizontal, 24)

            GeometryReader { geo in
                let avail = geo.size.width - 48 - 32 - leadW - pctW - barW
                let cell = max(22, min(36, avail / CGFloat(max(1, days.count))))
                ScrollView([.horizontal, .vertical]) {
                    VStack(alignment: .leading, spacing: 14) {
                        // Grid card
                        VStack(alignment: .leading, spacing: 0) {
                            headerRows(days, cell: cell, rulesOn: rulesOn)
                            ForEach(Array(store.habits(inMonth: m).enumerated()), id: \.element.id) { i, h in
                                habitRow(i + 1, h, days, cell: cell, striped: i % 2 == 1)
                            }
                            addRow(m)
                        }
                        .padding(16)
                        .background(alignment: .topLeading) { columnBand(days, cell: cell) }
                        .depthCard()

                        // Daily summary card, columns aligned with the grid above
                        VStack(alignment: .leading, spacing: 0) {
                            chartRow(days, cell: cell, rulesOn: rulesOn)
                            footRow("Completed", days, cell: cell) { "\(store.doneCount(on: $0))" }
                            footRow("Done %", days, cell: cell) { "\(Int((store.completion(on: $0) * 100).rounded()))" }
                            footRow("Studied (h)", days, cell: cell, always: true) {
                                let h = focus.seconds(on: $0) / 3600
                                return h < 0.05 ? "" : (h >= 10 ? "\(Int(h))" : String(format: "%.1f", h))
                            }
                            if rulesOn { passRow(days, cell: cell) }
                        }
                        .padding(16)
                        .depthCard()
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 20)
                }
                .scrollIndicators(.never)
            }
        }
        .sheet(item: editing.projectedValue) { h in
            HabitEditor(habit: h, isNew: !store.habits.contains { $0.id == h.id }, month: month.wrappedValue)
        }
    }

    // MARK: Grid

    private func headerRows(_ days: [Date], cell: CGFloat, rulesOn: Bool) -> some View {
        let cal = Calendar.current
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Color.clear.frame(width: leadW, height: 16)
                ForEach(days, id: \.self) { d in
                    Text(String(d.formatted(.dateTime.weekday(.abbreviated)).prefix(2)))
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(cal.isDateInWeekend(d) ? Color(white: 0.7) : Ink.label)
                        .frame(width: cell, height: 16)
                }
            }
            HStack(spacing: 0) {
                Text("#").font(.system(size: 11, weight: .semibold)).foregroundStyle(Ink.label).frame(width: numW, alignment: .leading)
                Text("Habit").font(.system(size: 11, weight: .semibold)).foregroundStyle(Ink.label).frame(width: nameW, alignment: .leading)
                ForEach(days, id: \.self) { d in
                    dayNumber(d, cell: cell, rulesOn: rulesOn)
                }
                Text("%").font(.system(size: 11, weight: .semibold)).foregroundStyle(Ink.label).frame(width: pctW, alignment: .trailing)
                Color.clear.frame(width: barW, height: 1)
            }
            .padding(.bottom, 8)
            Rectangle().fill(Color.white.opacity(0.09)).frame(height: 1)
        }
    }

    private func dayNumber(_ d: Date, cell: CGFloat, rulesOn: Bool) -> some View {
        let cal = Calendar.current
        let tracked = store.isTracked(d)
        let pass = tracked && rulesOn && store.isPass(d)
        let fail = tracked && rulesOn && !pass && !cal.isDateInToday(d)
        let marked = pass || fail
        let today = cal.isDateInToday(d)
        let future = isFuture(d)
        let tint: Color = pass ? tickGreen : (fail ? missRed : Color.white)
        let textColor: Color = marked ? tint : (future ? Color(white: 0.35) : Color(white: 0.85))
        let fillColor: Color = marked ? tint.opacity(0.16) : Color.white.opacity(future ? 0.02 : 0.05)
        let edgeColor: Color = today ? Color.white.opacity(0.9) : (marked ? tint.opacity(0.35) : Color.clear)
        let tip: String = pass ? "Pass day: " + store.passReasons(on: d).map(\.text).joined(separator: ", ") : (fail ? "Not a pass" : "")
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        return Text("\(cal.component(.day, from: d))")
            .font(.system(size: 11, weight: .bold).monospacedDigit())
            .foregroundStyle(textColor)
            .frame(width: cell - 4, height: 24)
            .background(shape.fill(fillColor))
            .overlay(shape.strokeBorder(edgeColor, lineWidth: 1))
            .frame(width: cell)
            .help(tip)
    }

    /// Subtle vertical band behind today's column and the hovered column.
    private func columnBand(_ days: [Date], cell: CGFloat) -> some View {
        let cal = Calendar.current
        return HStack(spacing: 0) {
            Color.clear.frame(width: 16 + leadW)
            ForEach(days, id: \.self) { d in
                let today = cal.isDateInToday(d)
                let hover = hoverDay.wrappedValue.map { cal.isDate($0, inSameDayAs: d) } ?? false
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.white.opacity(hover ? 0.06 : (today ? 0.045 : 0)))
                    .frame(width: cell)
            }
        }
        .padding(.vertical, 10)
    }

    private func habitRow(_ n: Int, _ h: Habit, _ days: [Date], cell: CGFloat, striped: Bool) -> some View {
        let tracked = days.filter { store.isTracked($0) && h.isScheduled(on: $0) }
        let pct = tracked.isEmpty ? 0 : Double(tracked.filter { store.isDone(h, on: $0) }.count) / Double(tracked.count)
        return HStack(spacing: 0) {
            Text("\(n)").font(.system(size: 11).monospacedDigit()).foregroundStyle(Ink.label).frame(width: numW, alignment: .leading)
            Button { editing.wrappedValue = h } label: {
                Text(h.name + (h.target > 1 ? "  ·  \(h.target)" : ""))
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                    .frame(width: nameW - 8, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .frame(width: nameW, alignment: .leading)
            .help("Click to edit")
            ForEach(days, id: \.self) { d in
                tickBox(h, d, cell: cell)
                    .onHover { inside in if inside { hoverDay.wrappedValue = d } else if hoverDay.wrappedValue == d { hoverDay.wrappedValue = nil } }
            }
            Text("\(Int((pct * 100).rounded()))%")
                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                .frame(width: pctW, alignment: .trailing)
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.07))
                Capsule()
                    .fill(LinearGradient(colors: [Color.white.opacity(0.55), .white], startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(0, (barW - 16) * pct))
                    .shadow(color: .white.opacity(0.25), radius: 4)
            }
            .frame(width: barW - 16, height: 7)
            .padding(.leading, 16)
        }
        .frame(height: max(34, cell + 8))
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(striped ? 0.025 : 0)))
        .contextMenu {
            Button("Edit Habit…") { editing.wrappedValue = h }
            Divider()
            Button("Remove from \(month.wrappedValue.formatted(.dateTime.month(.wide))) onwards") {
                store.remove(h.id, fromMonthOf: month.wrappedValue)
            }
            Button("Delete from All Months", role: .destructive) { store.delete(h.id) }
        }
    }

    @ViewBuilder
    private func tickBox(_ h: Habit, _ d: Date, cell: CGFloat) -> some View {
        let size = min(cell - 6, 22)
        Group {
            if !h.isScheduled(on: d) {
                Circle().fill(Color.white.opacity(0.12)).frame(width: 3, height: 3)
            } else if isFuture(d) {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.07), lineWidth: 1)
                    .frame(width: size, height: size)
            } else {
                let c = store.count(h, on: d)
                let done = store.isDone(h, on: d)
                Button { withAnimation(.snappy(duration: 0.18)) { store.tap(h, on: d) } } label: {
                    ZStack {
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(done
                                  ? AnyShapeStyle(LinearGradient(colors: [.white, Color(white: 0.82)], startPoint: .top, endPoint: .bottom))
                                  : AnyShapeStyle(Color.white.opacity(c > 0 ? 0.28 : 0.03)))
                            .shadow(color: done ? .white.opacity(0.35) : .clear, radius: 5)
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .strokeBorder(done ? Color.clear : Color.white.opacity(0.22), lineWidth: 1)
                        if done {
                            Image(systemName: "checkmark").font(.system(size: size * 0.52, weight: .heavy)).foregroundStyle(.black)
                        } else if c > 0 {
                            Text("\(c)").font(.system(size: size * 0.45, weight: .bold)).foregroundStyle(.white)
                        }
                    }
                    .frame(width: size, height: size)
                    .scaleEffect(done ? 1 : 0.94)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(h.target > 1 ? "\(c) of \(h.target) · click to add one" : d.formatted(.dateTime.day().month(.abbreviated)))
            }
        }
        .frame(width: cell, height: cell)
    }

    private func addRow(_ m: Date) -> some View {
        HStack(spacing: 0) {
            Color.clear.frame(width: numW, height: 1)
            Button { editing.wrappedValue = Habit(name: "", activeFrom: MonthKey.of(m)) } label: {
                Label(store.habits(inMonth: m).isEmpty ? "Add a habit for \(m.formatted(.dateTime.month(.wide)))" : "Add habit", systemImage: "plus")
                    .font(.system(size: 13))
                    .foregroundStyle(Ink.label)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Spacer(minLength: 0)
            Text("Adding or removing a habit changes this month and the ones after it. Earlier months stay as they were.")
                .font(.system(size: 10)).foregroundStyle(Ink.dim)
        }
        .frame(height: 38)
    }

    // MARK: Daily summary (same column widths as the grid)

    private func chartRow(_ days: [Date], cell: CGFloat, rulesOn: Bool) -> some View {
        let maxDone = max(1, store.habits.count)
        let h: CGFloat = 90
        return HStack(alignment: .bottom, spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Habits done").font(.system(size: 13, weight: .semibold))
                Text("per day").font(.system(size: 11)).foregroundStyle(Ink.label)
            }
            .frame(width: leadW, height: h, alignment: .bottomLeading)
            ForEach(days, id: \.self) { d in
                let tracked = store.isTracked(d)
                let n = tracked ? store.doneCount(on: d) : 0
                let frac = CGFloat(n) / CGFloat(maxDone)
                let pass = rulesOn && tracked && store.isPass(d)
                ZStack(alignment: .bottom) {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(Color.white.opacity(isFuture(d) ? 0.015 : 0.04))
                        .frame(width: max(6, cell - 10), height: h)
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(LinearGradient(colors: [Color.white.opacity(0.35), .white], startPoint: .bottom, endPoint: .top))
                        .frame(width: max(6, cell - 10), height: n == 0 ? 0 : max(4, h * frac))
                        .shadow(color: .white.opacity(pass ? 0.45 : 0.12), radius: pass ? 6 : 2)
                }
                .frame(width: cell, height: h)
                .help("\(n) of \(maxDone) habits")
            }
            Color.clear.frame(width: pctW + barW, height: 1)
        }
        .padding(.bottom, 10)
    }

    private func footRow(_ title: String, _ days: [Date], cell: CGFloat, always: Bool = false, _ value: @escaping (Date) -> String) -> some View {
        VStack(spacing: 0) {
            Rectangle().fill(Color.white.opacity(0.06)).frame(height: 1)
            HStack(spacing: 0) {
                Text(title).font(.system(size: 11)).foregroundStyle(Ink.label).frame(width: leadW, alignment: .leading)
                ForEach(days, id: \.self) { d in
                    let show = always ? !isFuture(d) : store.isTracked(d)
                    Text(show ? value(d) : "")
                        .font(.system(size: 10).monospacedDigit())
                        .foregroundStyle(Color(white: 0.82))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(width: cell, height: 24)
                }
                Color.clear.frame(width: pctW + barW, height: 1)
            }
        }
    }

    private func passRow(_ days: [Date], cell: CGFloat) -> some View {
        VStack(spacing: 0) {
            Rectangle().fill(Color.white.opacity(0.06)).frame(height: 1)
            HStack(spacing: 0) {
                Text("Pass").font(.system(size: 11, weight: .semibold)).frame(width: leadW, alignment: .leading)
                ForEach(days, id: \.self) { d in
                    Group {
                        if !store.isTracked(d) || (Calendar.current.isDateInToday(d) && !store.isPass(d)) {
                            Text("")
                        } else if store.isPass(d) {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(tickGreen)
                        } else {
                            Image(systemName: "xmark").foregroundStyle(missRed.opacity(0.8))
                        }
                    }
                    .font(.system(size: min(13, cell - 8), weight: .semibold))
                    .frame(width: cell, height: 26)
                    .help(store.passReasons(on: d).map(\.text).joined(separator: ", "))
                }
                Color.clear.frame(width: pctW + barW, height: 1)
            }
        }
    }

    // MARK: Bits

    private func shift(_ n: Int) {
        if let nm = Calendar.current.date(byAdding: .month, value: n, to: month.wrappedValue) { month.wrappedValue = nm }
    }

    private func arrow(_ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 12, weight: .semibold)).foregroundStyle(Color(white: 0.75))
                .frame(width: 30, height: 30)
                .background(Circle().fill(Color.white.opacity(0.07)))
                .overlay(Circle().strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func summary(_ title: String, _ value: String, _ sub: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title.uppercased()).font(.system(size: 9, weight: .semibold)).kerning(1.3).foregroundStyle(Ink.label)
            Text(value).font(.system(size: 26, weight: .semibold).monospacedDigit())
            Text(sub).font(.system(size: 10)).foregroundStyle(Ink.label)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .depthCard(radius: 16)
    }
}

extension View {
    /// Raised surface: soft top highlight, hairline edge and a drop shadow for depth.
    func depthCard(radius: CGFloat = 20) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return self
            .background {
                if ThemeManager.glassOn {
                    shape.fill(.ultraThinMaterial)
                        .overlay(shape.fill(LinearGradient(colors: [Color.white.opacity(0.10), Color.white.opacity(0.02)], startPoint: .top, endPoint: .bottom)))
                        .shadow(color: .black.opacity(0.35), radius: 22, y: 12)
                } else {
                    shape.fill(LinearGradient(colors: [Color.white.opacity(0.085), Color.white.opacity(0.035)], startPoint: .top, endPoint: .bottom))
                        .shadow(color: .black.opacity(0.55), radius: 18, y: 10)
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [Color.white.opacity(0.14), Color.white.opacity(0.04)], startPoint: .top, endPoint: .bottom), lineWidth: 1)
            )
    }
}

// MARK: - Dot ring (the "day rings" look)

struct DotRing: View {
    var fraction: Double
    var color: Color
    var label: String
    var caption: String
    var dots = 36

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let r = side / 2 - 6
            ZStack {
                ForEach(0..<dots, id: \.self) { i in
                    let a = Double(i) / Double(dots) * 2 * .pi - .pi / 2
                    let on = Double(i) < fraction * Double(dots) - 0.001
                    Circle()
                        .fill(on ? color : Color.white.opacity(0.1))
                        .frame(width: side * 0.06, height: side * 0.06)
                        .position(x: side / 2 + r * cos(a), y: side / 2 + r * sin(a))
                }
                VStack(spacing: 2) {
                    Text(label).font(.system(size: side * 0.2, weight: .semibold).monospacedDigit())
                    Text(caption).font(.system(size: 9, weight: .semibold)).kerning(1.3).foregroundStyle(Ink.label)
                }
                .position(x: side / 2, y: side / 2)
            }
            .frame(width: side, height: side)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(.snappy(duration: 0.35), value: fraction)
        }
    }
}

// MARK: - Pass rules

struct PassRulesView: View {
    @EnvironmentObject private var store: HabitStore

    var body: some View {
        let rules = Binding(get: { store.rules }, set: { store.rules = $0 })
        Form {
            Section {
                Toggle("At least a number of habits done", isOn: rules.countEnabled)
                if store.rules.countEnabled {
                    Stepper("At least \(store.rules.minDone) habit\(store.rules.minDone == 1 ? "" : "s")",
                            value: rules.minDone, in: 1...max(1, max(store.habits.count, store.rules.minDone)))
                    Text("e.g. 6 of 7. If fewer habits are scheduled that day, all of them are needed.")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                }
            } header: { Text("A day is a Pass if ANY of these is true") }

            Section {
                Toggle("Specific habits all done", isOn: rules.specificEnabled)
                if store.rules.specificEnabled {
                    if store.habits.isEmpty {
                        Text("Add habits first.").foregroundStyle(.secondary)
                    }
                    ForEach(store.habits) { h in
                        Toggle(isOn: Binding(
                            get: { store.rules.specificHabits.contains(h.id) },
                            set: { on in
                                var r = store.rules
                                if on { if !r.specificHabits.contains(h.id) { r.specificHabits.append(h.id) } }
                                else { r.specificHabits.removeAll { $0 == h.id } }
                                store.rules = r
                            })) {
                            Label(h.name, systemImage: h.icon)
                        }
                    }
                }
            }

            Section {
                Toggle("Studied enough hours", isOn: rules.studyEnabled)
                if store.rules.studyEnabled {
                    Stepper(String(format: "At least %g hours", store.rules.studyHours), value: rules.studyHours, in: 0.5...16, step: 0.5)
                    Text("Uses time from the Timer, Stopwatch and Pomodoro. It only counts toward a pass and never ticks a habit for you.")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }

            Section {
                Toggle("Let me mark a pass by hand", isOn: rules.manualEnabled)
            } footer: {
                Text("Off by default so passes stay honest.").font(.system(size: 11)).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .frame(maxWidth: 620)
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Habit editor

struct HabitEditor: View {
    @EnvironmentObject private var store: HabitStore
    @Environment(\.dismiss) private var dismiss
    private let draft: State<Habit>
    let isNew: Bool
    let month: Date

    init(habit: Habit, isNew: Bool, month: Date = Date()) {
        draft = State(initialValue: habit)
        self.isNew = isNew
        self.month = month
    }

    var body: some View {
        let h = draft.projectedValue
        VStack(alignment: .leading, spacing: 16) {
            Text(isNew ? "New habit" : "Edit habit").font(.system(size: 18, weight: .semibold))

            TextField("Habit, e.g. Study 6 hours", text: h.name)
                .textFieldStyle(.plain).font(.system(size: 16))
                .padding(10).background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.06)))

            label("TYPE")
            HStack {
                Picker("", selection: Binding(
                    get: { draft.wrappedValue.target > 1 },
                    set: { draft.wrappedValue.target = $0 ? max(2, draft.wrappedValue.target) : 1 })) {
                    Text("Tick").tag(false)
                    Text("Counter").tag(true)
                }
                .pickerStyle(.segmented).labelsHidden().frame(width: 180)
                if draft.wrappedValue.target > 1 {
                    Stepper("Goal: \(draft.wrappedValue.target) a day", value: h.target, in: 2...30)
                }
            }

            label("DAYS")
            HStack(spacing: 6) {
                let symbols = Calendar.current.veryShortWeekdaySymbols
                ForEach(1...7, id: \.self) { wd in
                    let on = draft.wrappedValue.weekdays.isEmpty || draft.wrappedValue.weekdays.contains(wd)
                    Text(symbols[wd - 1]).font(.system(size: 12, weight: .semibold))
                        .frame(width: 30, height: 30)
                        .foregroundStyle(on ? Color.black : Ink.label)
                        .background(Circle().fill(on ? Color.white : Color.white.opacity(0.06)))
                        .onTapGesture { toggleDay(wd) }
                }
                Text(draft.wrappedValue.weekdays.isEmpty ? "Every day" : "").font(.system(size: 11)).foregroundStyle(Ink.label)
            }

            HStack {
                if !isNew {
                    Button("Remove from \(month.formatted(.dateTime.month(.abbreviated))) on") {
                        store.remove(draft.wrappedValue.id, fromMonthOf: month); dismiss()
                    }
                    .help("Earlier months keep this habit and its ticks")
                }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(isNew ? "Add Habit" : "Save") {
                    var x = draft.wrappedValue
                    x.name = x.name.trimmingCharacters(in: .whitespaces)
                    store.save(x)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(draft.wrappedValue.name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(22)
        .frame(width: 480)
        .preferredColorScheme(.dark)
    }

    private func label(_ t: String) -> some View {
        Text(t).font(.system(size: 10, weight: .semibold)).kerning(1.2).foregroundStyle(Ink.label)
    }

    private func toggleDay(_ wd: Int) {
        var days = draft.wrappedValue.weekdays.isEmpty ? Array(1...7) : draft.wrappedValue.weekdays
        if let i = days.firstIndex(of: wd) { days.remove(at: i) } else { days.append(wd) }
        if days.isEmpty { return }               // at least one day
        draft.wrappedValue.weekdays = days.count == 7 ? [] : days.sorted()
    }
}

// MARK: - Card style

extension View {
    /// Rounded surface used across Habits; a tint gives it a soft coloured glow.
    func card(tint: Color? = nil) -> some View {
        self
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Ink.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(LinearGradient(colors: [(tint ?? .clear).opacity(0.16), .clear], startPoint: .topLeading, endPoint: .bottomTrailing))
                    )
            )
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder((tint ?? Ink.stroke).opacity(tint == nil ? 1 : 0.45), lineWidth: 1))
    }
}
