import SwiftUI
import UniformTypeIdentifiers

// MARK: - Model

/// Something planned for a day: "2 chapters of Chem", "5:00 pm Tuition".
/// With `repeatDays` it repeats on those weekdays from `day` onwards.
struct PlanEntry: Identifiable, Codable, Equatable {
    var id = UUID()
    var text: String
    /// "yyyy-MM-dd": the day, or the first day for a repeating entry.
    var day: String
    /// Minutes after midnight, if it has a time.
    var time: Int?
    /// How long it takes (used by ▶ to start a timer).
    var minutes: Int?
    var subjectID: UUID?
    var done = false
    /// Weekdays (1 = Sunday … 7 = Saturday). Empty = one-off.
    var repeatDays: [Int] = []
    var doneDays: [String] = []
    var skipDays: [String] = []

    var repeats: Bool { !repeatDays.isEmpty }
}

/// One appearance of an entry on a given day.
struct PlanOccurrence: Identifiable, Equatable {
    let entry: PlanEntry
    let dayKey: String
    var id: String { entry.id.uuidString + dayKey }
    var done: Bool { entry.repeats ? entry.doneDays.contains(dayKey) : entry.done }
}

@MainActor
final class PlannerStore: ObservableObject {
    static let shared = PlannerStore()

    @Published var entries: [PlanEntry] { didSet { saver.schedule(entries) } }
    private let saver = DebouncedSaver<[PlanEntry]>("plans.json")
    func flush() { saver.flush() }

    init() { entries = Storage.load([PlanEntry].self, "plans.json") ?? [] }

    // Reading

    func occurrences(on day: Date) -> [PlanOccurrence] {
        let key = DayKey.of(day)
        let wd = Calendar.current.component(.weekday, from: day)
        let list = entries.filter { e in
            if e.repeats { return key >= e.day && e.repeatDays.contains(wd) && !e.skipDays.contains(key) }
            return e.day == key
        }
        // Untimed first (in the order added), then by time.
        let untimed = list.filter { $0.time == nil }
        let timed = list.filter { $0.time != nil }.sorted { ($0.time ?? 0) < ($1.time ?? 0) }
        return (untimed + timed).map { PlanOccurrence(entry: $0, dayKey: key) }
    }

    /// Unfinished one-off items from days before today.
    var overdue: [PlanOccurrence] {
        let today = DayKey.of(Date())
        return entries.filter { !$0.repeats && !$0.done && $0.day < today }
            .sorted { $0.day < $1.day }
            .map { PlanOccurrence(entry: $0, dayKey: $0.day) }
    }

    // Editing

    func add(_ text: String, on day: Date, time: Int?, minutes: Int?, subject: UUID?, repeatDays: [Int]) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        entries.append(PlanEntry(text: t, day: DayKey.of(day), time: time, minutes: minutes, subjectID: subject, repeatDays: repeatDays))
    }

    private func index(_ id: UUID) -> Int? { entries.firstIndex { $0.id == id } }

    func toggle(_ o: PlanOccurrence) {
        guard let i = index(o.entry.id) else { return }
        if entries[i].repeats {
            if let j = entries[i].doneDays.firstIndex(of: o.dayKey) { entries[i].doneDays.remove(at: j) }
            else { entries[i].doneDays.append(o.dayKey) }
        } else {
            entries[i].done.toggle()
        }
    }

    /// Removes one appearance (for a repeating entry) or the whole entry.
    func delete(_ o: PlanOccurrence, all: Bool = false) {
        guard let i = index(o.entry.id) else { return }
        if entries[i].repeats && !all { entries[i].skipDays.append(o.dayKey) } else { entries.remove(at: i) }
    }

    /// Moves to another day. A repeating entry moves just this one appearance.
    func move(_ id: UUID, from dayKey: String, to day: Date) {
        guard let i = index(id) else { return }
        let target = DayKey.of(day)
        guard target != dayKey else { return }
        if entries[i].repeats {
            var copy = entries[i]
            copy.id = UUID(); copy.day = target; copy.repeatDays = []; copy.doneDays = []; copy.skipDays = []
            copy.done = false
            entries[i].skipDays.append(dayKey)
            entries.append(copy)
        } else {
            entries[i].day = target
        }
    }

    func moveToToday(_ o: PlanOccurrence) { move(o.entry.id, from: o.dayKey, to: Date()) }

    /// ▶: starts a focus timer for this item, tagged with its subject, and opens the Time tab.
    func start(_ o: PlanOccurrence) {
        if let s = o.entry.subjectID { FocusLog.shared.currentSubjectID = s }
        let timer = CountdownModel.shared
        if !timer.isActive {
            if let m = o.entry.minutes { timer.duration = TimeInterval(m * 60) }
            timer.start()
        }
        UserDefaults.standard.set(TimeMode.timer.rawValue, forKey: "timeMode")
        WindowOpener.open(tab: .time)
    }

    static func timeText(_ minutes: Int) -> String {
        var c = DateComponents(); c.hour = minutes / 60; c.minute = minutes % 60
        let d = Calendar.current.date(from: c) ?? Date()
        return d.formatted(date: .omitted, time: .shortened)
    }
}

// MARK: - Planner tab

enum PlannerMode: String, CaseIterable, Identifiable {
    case month = "Month", week = "Week"
    var id: Self { self }
}

struct PlannerView: View {
    @EnvironmentObject private var store: PlannerStore
    @AppStorage("plannerMode") private var mode: PlannerMode = .month
    private let selected = State(initialValue: Calendar.current.startOfDay(for: Date()))
    /// Any day inside the month / week being shown.
    private let anchor = State(initialValue: Date())

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Planner").font(.system(size: 26, weight: .bold))
                    Text(title).font(.system(size: 13)).foregroundStyle(Ink.label)
                }
                Spacer()
                TextSwitcher(items: PlannerMode.allCases, selection: $mode) { $0.rawValue }
                    .padding(.trailing, 10)
                navButton("chevron.left") { shift(-1) }
                Button("Today") {
                    anchor.wrappedValue = Date()
                    selected.wrappedValue = Calendar.current.startOfDay(for: Date())
                }
                .buttonStyle(.plain).font(.system(size: 12, weight: .medium)).foregroundStyle(Ink.label)
                navButton("chevron.right") { shift(1) }
            }
            .padding(.horizontal, 24)
            .padding(.top, 10)

            switch mode {
            case .month:
                HStack(alignment: .top, spacing: 16) {
                    MonthGrid(anchor: anchor.wrappedValue, selected: selected.projectedValue)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    ScrollView {
                        DayPanel(day: selected.wrappedValue)
                    }
                    .scrollIndicators(.never)
                    .frame(width: 330)
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 12)
            case .week:
                WeekBoard(anchor: anchor.wrappedValue)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 12)
            }
        }
    }

    private var title: String {
        let a = anchor.wrappedValue
        switch mode {
        case .month: return a.formatted(.dateTime.month(.wide).year())
        case .week:
            let days = WeekBoard.days(of: a)
            guard let f = days.first, let l = days.last else { return "" }
            return "\(f.formatted(.dateTime.day().month(.abbreviated))) – \(l.formatted(.dateTime.day().month(.abbreviated).year()))"
        }
    }

    private func shift(_ n: Int) {
        let comp: Calendar.Component = mode == .month ? .month : .weekOfYear
        if let d = Calendar.current.date(byAdding: comp, value: n, to: anchor.wrappedValue) { anchor.wrappedValue = d }
    }

    private func navButton(_ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.white.opacity(0.75))
                .frame(width: 30, height: 30)
                .background(Circle().fill(Color.white.opacity(0.07)))
                .overlay(Circle().strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Month grid

struct MonthGrid: View {
    @EnvironmentObject private var store: PlannerStore
    @EnvironmentObject private var exams: ExamStore
    let anchor: Date
    @Binding var selected: Date

    var body: some View {
        let cal = Calendar.current
        let days = HabitStore.days(inMonthOf: anchor)
        let lead = ((days.first.map { cal.component(.weekday, from: $0) } ?? 1) - cal.firstWeekday + 7) % 7
        let cells: [Date?] = Array(repeating: nil, count: lead) + days.map { Optional($0) }
        let rows = Int((Double(cells.count) / 7).rounded(.up))
        let symbols = (0..<7).map { cal.shortWeekdaySymbols[(cal.firstWeekday - 1 + $0) % 7] }

        VStack(spacing: 6) {
            HStack(spacing: 6) {
                ForEach(symbols, id: \.self) { s in
                    Text(s.uppercased()).font(.system(size: 10, weight: .semibold)).kerning(1).foregroundStyle(Ink.label)
                        .frame(maxWidth: .infinity)
                }
            }
            GeometryReader { geo in
                let h = (geo.size.height - CGFloat(rows - 1) * 6) / CGFloat(max(1, rows))
                VStack(spacing: 6) {
                    ForEach(0..<rows, id: \.self) { r in
                        HStack(spacing: 6) {
                            ForEach(0..<7, id: \.self) { c in
                                let i = r * 7 + c
                                if i < cells.count, let d = cells[i] {
                                    dayCell(d, height: h)
                                } else {
                                    Color.clear.frame(maxWidth: .infinity, minHeight: h, maxHeight: h)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func dayCell(_ d: Date, height: CGFloat) -> some View {
        let cal = Calendar.current
        let items = store.occurrences(on: d)
        let dayExams = exams.exams.filter { cal.isDate($0.date, inSameDayAs: d) }
        let isSel = cal.isDate(d, inSameDayAs: selected)
        let isToday = cal.isDateInToday(d)
        let maxLines = max(0, Int((height - 30) / 16))
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text("\(cal.component(.day, from: d))")
                    .font(.system(size: 13, weight: isToday ? .bold : .semibold).monospacedDigit())
                    .foregroundStyle(isToday ? Color.black : Color.white.opacity(cal.startOfDay(for: d) < cal.startOfDay(for: Date()) ? 0.5 : 0.95))
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(isToday ? Color.white : .clear))
                Spacer()
                if items.count > 0 {
                    Text("\(items.filter(\.done).count)/\(items.count)").font(.system(size: 9).monospacedDigit()).foregroundStyle(Ink.label)
                }
            }
            ForEach(dayExams.prefix(1)) { e in
                Text(e.name).font(.system(size: 10, weight: .semibold)).lineLimit(1)
                    .padding(.horizontal, 5).padding(.vertical, 1)
                    .background(Capsule().fill(missRed.opacity(0.85)))
            }
            ForEach(items.prefix(max(0, maxLines - dayExams.prefix(1).count))) { o in
                HStack(spacing: 4) {
                    Circle().fill(o.done ? Color.white.opacity(0.3) : Color.white).frame(width: 4, height: 4)
                    Text(o.entry.text).font(.system(size: 10)).lineLimit(1)
                        .strikethrough(o.done).foregroundStyle(o.done ? Ink.label : Color.white.opacity(0.9))
                }
            }
            let hidden = items.count - max(0, maxLines - dayExams.prefix(1).count)
            if hidden > 0 {
                Text("+\(hidden) more").font(.system(size: 9)).foregroundStyle(Ink.label)
            }
            Spacer(minLength: 0)
        }
        .padding(7)
        .frame(maxWidth: .infinity, minHeight: height, maxHeight: height, alignment: .topLeading)
        .background(shape.fill(Color.white.opacity(isSel ? 0.12 : 0.04)))
        .overlay(shape.strokeBorder(Color.white.opacity(isSel ? 0.5 : 0.08), lineWidth: 1))
        .contentShape(shape)
        .onTapGesture { selected = cal.startOfDay(for: d) }
        .dropDestination(for: String.self) { ids, _ in
            for s in ids { dropped(s, on: d) }
            return true
        }
    }

    private func dropped(_ payload: String, on d: Date) {
        let parts = payload.split(separator: "|").map(String.init)
        guard parts.count == 2, let id = UUID(uuidString: parts[0]) else { return }
        withAnimation(.snappy) { store.move(id, from: parts[1], to: d) }
    }
}

// MARK: - Week board

struct WeekBoard: View {
    @EnvironmentObject private var store: PlannerStore
    let anchor: Date

    static func days(of date: Date) -> [Date] {
        let cal = Calendar.current
        guard let start = cal.dateInterval(of: .weekOfYear, for: date)?.start else { return [] }
        return (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: start) }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            ForEach(Self.days(of: anchor), id: \.self) { d in
                ScrollView {
                    DayPanel(day: d, compact: true)
                }
                .scrollIndicators(.never)
                .frame(maxWidth: .infinity)
                .dropDestination(for: String.self) { ids, _ in
                    for s in ids {
                        let parts = s.split(separator: "|").map(String.init)
                        if parts.count == 2, let id = UUID(uuidString: parts[0]) {
                            withAnimation(.snappy) { store.move(id, from: parts[1], to: d) }
                        }
                    }
                    return true
                }
            }
        }
    }
}

// MARK: - Day panel (list for one day + add)

struct DayPanel: View {
    @EnvironmentObject private var store: PlannerStore
    @EnvironmentObject private var exams: ExamStore
    @EnvironmentObject private var syllabus: SyllabusStore
    let day: Date
    var compact = false

    private let draft = State(initialValue: "")
    private let hasTime = State(initialValue: false)
    private let time = State(initialValue: Calendar.current.date(bySettingHour: 17, minute: 0, second: 0, of: Date()) ?? Date())
    private let minutes = State<Int?>(initialValue: nil)
    private let subject = State<UUID?>(initialValue: nil)
    private let repeatMode = State(initialValue: 0) // 0 never, 1 daily, 2 weekdays, 3 weekly

    var body: some View {
        let cal = Calendar.current
        let items = store.occurrences(on: day)
        let isToday = cal.isDateInToday(day)
        let dayExams = exams.exams.filter { cal.isDate($0.date, inSameDayAs: day) }

        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(compact ? day.formatted(.dateTime.weekday(.abbreviated)).uppercased()
                                 : (isToday ? "Today" : day.formatted(.dateTime.weekday(.wide))))
                        .font(.system(size: compact ? 11 : 20, weight: .bold))
                        .kerning(compact ? 1.2 : 0)
                        .foregroundStyle(compact ? (isToday ? Color.white : Ink.label) : Color.white)
                    Text(compact ? "\(cal.component(.day, from: day))" : day.formatted(.dateTime.day().month(.wide).year()))
                        .font(.system(size: compact ? 22 : 12, weight: compact ? .semibold : .regular))
                        .foregroundStyle(compact ? Color.white : Ink.label)
                }
                Spacer()
                if isToday && compact {
                    Text("TODAY").font(.system(size: 8, weight: .heavy)).kerning(1)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill(Color.white.opacity(0.2)))
                }
            }

            ForEach(dayExams) { e in
                Label(e.name, systemImage: "graduationcap.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 8).fill(missRed.opacity(0.3)))
            }

            if isToday && !compact && !store.overdue.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("FROM EARLIER").font(.system(size: 9, weight: .semibold)).kerning(1.2).foregroundStyle(missRed.opacity(0.9))
                    ForEach(store.overdue) { o in
                        PlanRowView(occ: o, compact: false, overdue: true)
                    }
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 10).fill(missRed.opacity(0.08)))
            }

            if items.isEmpty && dayExams.isEmpty {
                Text(compact ? "–" : "Nothing planned yet.").font(.system(size: 12)).foregroundStyle(Ink.dim)
            }
            ForEach(items) { o in PlanRowView(occ: o, compact: compact) }

            addArea
        }
        .padding(compact ? 12 : 18)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .depthCard(radius: compact ? 14 : 18)
        .overlay {
            if compact && isToday {
                RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.5), lineWidth: 1)
            }
        }
    }

    @ViewBuilder
    private var addArea: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "plus").font(.system(size: 11, weight: .semibold)).foregroundStyle(Ink.label)
                TextField(compact ? "Add" : "Add a plan, e.g. 2 chapters of Chem", text: draft.projectedValue)
                    .textFieldStyle(.plain)
                    .font(.system(size: compact ? 12 : 13))
                    .onSubmit(add)
            }
            if !compact {
                HStack(spacing: 6) {
                    Button { hasTime.wrappedValue.toggle() } label: {
                        chip(hasTime.wrappedValue ? "Time ✓" : "Time", on: hasTime.wrappedValue)
                    }.buttonStyle(.plain)
                    if hasTime.wrappedValue {
                        DatePicker("", selection: time.projectedValue, displayedComponents: .hourAndMinute)
                            .datePickerStyle(.field).labelsHidden().fixedSize()
                    }
                    Menu {
                        Button("No length") { minutes.wrappedValue = nil }
                        ForEach([15, 25, 30, 45, 60, 90, 120], id: \.self) { m in Button("\(m) min") { minutes.wrappedValue = m } }
                    } label: { chip(minutes.wrappedValue.map { "\($0)m" } ?? "Length", on: minutes.wrappedValue != nil) }
                        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                }
                HStack(spacing: 6) {
                    if !syllabus.subjects.isEmpty {
                        Menu {
                            Button("No subject") { subject.wrappedValue = nil }
                            ForEach(syllabus.subjects) { s in Button(s.name.isEmpty ? "Untitled" : s.name) { subject.wrappedValue = s.id } }
                        } label: {
                            chip(syllabus.subjects.first { $0.id == subject.wrappedValue }?.name ?? "Subject", on: subject.wrappedValue != nil)
                        }
                        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    }
                    Menu {
                        Button("Doesn't repeat") { repeatMode.wrappedValue = 0 }
                        Button("Every day") { repeatMode.wrappedValue = 1 }
                        Button("Weekdays (Mon–Fri)") { repeatMode.wrappedValue = 2 }
                        Button("Every \(day.formatted(.dateTime.weekday(.wide)))") { repeatMode.wrappedValue = 3 }
                    } label: { chip(repeatLabel, on: repeatMode.wrappedValue != 0) }
                        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    Spacer()
                    Button("Add", action: add)
                        .buttonStyle(.plain)
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(.black)
                        .padding(.horizontal, 12).padding(.vertical, 4)
                        .background(Capsule().fill(Color.white))
                        .opacity(draft.wrappedValue.trimmingCharacters(in: .whitespaces).isEmpty ? 0.4 : 1)
                }
            }
        }
        .padding(.top, 4)
    }

    private var repeatLabel: String {
        ["Repeat", "Daily", "Weekdays", "Weekly"][repeatMode.wrappedValue]
    }

    private func chip(_ t: String, on: Bool) -> some View {
        Text(t).font(.system(size: 11, weight: .medium))
            .foregroundStyle(on ? Color.black : Color.white.opacity(0.8))
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(Capsule().fill(on ? Color.white : Color.white.opacity(0.08)))
    }

    private func add() {
        let cal = Calendar.current
        var t: Int? = nil
        if hasTime.wrappedValue {
            let c = cal.dateComponents([.hour, .minute], from: time.wrappedValue)
            t = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        }
        let repeatDays: [Int]
        switch repeatMode.wrappedValue {
        case 1: repeatDays = Array(1...7)
        case 2: repeatDays = [2, 3, 4, 5, 6]
        case 3: repeatDays = [cal.component(.weekday, from: day)]
        default: repeatDays = []
        }
        withAnimation(.snappy) {
            store.add(draft.wrappedValue, on: day, time: t, minutes: minutes.wrappedValue, subject: subject.wrappedValue, repeatDays: repeatDays)
        }
        draft.wrappedValue = ""
    }
}

struct PlanRowView: View {
    @EnvironmentObject private var store: PlannerStore
    @EnvironmentObject private var syllabus: SyllabusStore
    let occ: PlanOccurrence
    var compact = false
    var overdue = false
    private let hovering = State(initialValue: false)

    var body: some View {
        let e = occ.entry
        HStack(alignment: .top, spacing: 8) {
            Button { withAnimation(.snappy) { store.toggle(occ) } } label: {
                ZStack {
                    Circle()
                        .fill(occ.done ? AnyShapeStyle(LinearGradient(colors: [.white, Color(white: 0.82)], startPoint: .top, endPoint: .bottom))
                                       : AnyShapeStyle(Color.white.opacity(0.04)))
                    Circle().strokeBorder(occ.done ? Color.clear : Color.white.opacity(0.35), lineWidth: 1.2)
                    if occ.done { Image(systemName: "checkmark").font(.system(size: 8, weight: .heavy)).foregroundStyle(.black) }
                }
                .frame(width: 16, height: 16)
                .padding(.top, 1)
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    if let t = e.time {
                        Text(PlannerStore.timeText(t)).font(.system(size: compact ? 10 : 11, weight: .semibold).monospacedDigit())
                            .foregroundStyle(Color.white.opacity(0.7))
                    }
                    if e.repeats { Image(systemName: "repeat").font(.system(size: 9)).foregroundStyle(Ink.label) }
                }
                .frame(height: e.time == nil && !e.repeats ? 0 : nil)
                Text(e.text).font(.system(size: compact ? 12 : 13))
                    .strikethrough(occ.done, color: Ink.label)
                    .foregroundStyle(occ.done ? Ink.label : Color.white)
                    .fixedSize(horizontal: false, vertical: true)
                let meta = metaText
                if !meta.isEmpty {
                    Text(meta).font(.system(size: 10)).foregroundStyle(Ink.label)
                }
            }
            Spacer(minLength: 0)
            if !compact || hovering.wrappedValue {
                if overdue {
                    Button("Today") { withAnimation(.snappy) { store.moveToToday(occ) } }
                        .buttonStyle(.plain).font(.system(size: 10, weight: .semibold))
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(Capsule().fill(Color.white.opacity(0.12)))
                } else if !occ.done && (e.subjectID != nil || e.minutes != nil) {
                    Button { store.start(occ) } label: {
                        Image(systemName: "play.fill").font(.system(size: 8, weight: .bold)).foregroundStyle(.black)
                            .frame(width: 20, height: 20).background(Circle().fill(Color.white))
                    }
                    .buttonStyle(.plain)
                    .opacity(hovering.wrappedValue ? 1 : 0.45)
                    .help(e.minutes.map { "Start a \($0)-minute timer" } ?? "Start the timer")
                }
            }
        }
        .padding(.vertical, 5)
        .padding(.horizontal, 6)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(hovering.wrappedValue ? 0.06 : 0)))
        .contentShape(Rectangle())
        .onHover { hovering.wrappedValue = $0 }
        .draggable("\(e.id.uuidString)|\(occ.dayKey)")
        .contextMenu {
            Button(occ.done ? "Mark as Not Done" : "Mark as Done") { store.toggle(occ) }
            if !Calendar.current.isDateInToday(DayKey.date(occ.dayKey) ?? Date()) {
                Button("Move to Today") { store.moveToToday(occ) }
            }
            if let d = DayKey.date(occ.dayKey), let next = Calendar.current.date(byAdding: .day, value: 1, to: d) {
                Button("Move to Next Day") { store.move(e.id, from: occ.dayKey, to: next) }
            }
            Divider()
            if e.repeats {
                Button("Delete This One", role: .destructive) { store.delete(occ) }
                Button("Delete All Repeats", role: .destructive) { store.delete(occ, all: true) }
            } else {
                Button("Delete", role: .destructive) { store.delete(occ) }
            }
        }
    }

    private var metaText: String {
        var parts: [String] = []
        if let m = occ.entry.minutes { parts.append("\(m) min") }
        if let id = occ.entry.subjectID, let s = syllabus.subjects.first(where: { $0.id == id }) { parts.append(s.name) }
        if overdue, let d = DayKey.date(occ.dayKey) { parts.append("planned \(d.formatted(.dateTime.day().month(.abbreviated)))") }
        return parts.joined(separator: " · ")
    }
}
