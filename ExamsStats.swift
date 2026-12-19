import SwiftUI

// MARK: - Exams

struct Exam: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var date: Date
}

@MainActor
final class ExamStore: ObservableObject {
    static let shared = ExamStore()

    @Published var exams: [Exam] {
        didSet { Storage.save(exams, "exams.json") }
    }

    init() {
        exams = Storage.load([Exam].self, "exams.json") ?? []
    }

    func add(name: String, date: Date) {
        let t = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        exams.append(Exam(name: t, date: Calendar.current.startOfDay(for: date)))
    }

    func delete(_ id: UUID) { exams.removeAll { $0.id == id } }

    /// Today and later, soonest first.
    func upcoming(_ now: Date) -> [Exam] {
        let today = Calendar.current.startOfDay(for: now)
        return exams.filter { $0.date >= today }.sorted { $0.date < $1.date }
    }

    static func daysUntil(_ date: Date, from now: Date) -> Int {
        let cal = Calendar.current
        return cal.dateComponents([.day], from: cal.startOfDay(for: now), to: cal.startOfDay(for: date)).day ?? 0
    }
}

struct ExamsView: View {
    @EnvironmentObject private var store: ExamStore
    private let name = State(initialValue: "")
    private let date = State(initialValue: Calendar.current.date(byAdding: .day, value: 30, to: Date()) ?? Date())

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { ctx in
            let upcoming = store.upcoming(ctx.date)
            VStack(spacing: 0) {
                Spacer(minLength: 8)
                if let next = upcoming.first {
                    let days = ExamStore.daysUntil(next.date, from: ctx.date)
                    if days > 0 && ThemeManager.dotsOn {
                        BigNumber(text: "\(days)", size: 140)
                    } else {
                    Text(days == 0 ? "Today" : "\(days)")
                        .font(.system(size: 140, weight: .regular).monospacedDigit())
                        .foregroundStyle(.white)
                        .minimumScaleFactor(0.4)
                        .lineLimit(1)
                        .contentTransition(.numericText(countsDown: true))
                    }
                    Text(days == 0 ? next.name : "\(days == 1 ? "day" : "days") until \(next.name)")
                        .font(.system(size: 20))
                        .foregroundStyle(Color(white: 0.75))
                    Text(next.date.formatted(.dateTime.weekday(.wide).day().month(.wide).year()))
                        .font(.system(size: 13))
                        .foregroundStyle(Ink.label)
                        .padding(.top, 6)
                } else {
                    Image(systemName: "calendar")
                        .font(.system(size: 34, weight: .light))
                        .foregroundStyle(Ink.label)
                    Text("No exams yet")
                        .font(.system(size: 20, weight: .medium))
                        .padding(.top, 10)
                    Text("Add one below to start a countdown.")
                        .font(.system(size: 13))
                        .foregroundStyle(Ink.label)
                        .padding(.top, 2)
                }
                Spacer(minLength: 8)

                if upcoming.count > 1 {
                    VStack(spacing: 0) {
                        ForEach(upcoming.dropFirst()) { exam in
                            examRow(exam, now: ctx.date)
                        }
                    }
                    .frame(maxWidth: 460)
                    .padding(.bottom, 14)
                }
                if let next = upcoming.first, upcoming.count == 1 {
                    Button("Remove \(next.name)") { withAnimation(.snappy) { store.delete(next.id) } }
                        .buttonStyle(.plain)
                        .font(.system(size: 11))
                        .foregroundStyle(Ink.label)
                        .padding(.bottom, 12)
                }
                addRow
            }
        }
    }

    private func examRow(_ exam: Exam, now: Date) -> some View {
        let days = ExamStore.daysUntil(exam.date, from: now)
        return VStack(spacing: 0) {
            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
            HStack {
                Text(exam.name).font(.system(size: 14))
                Spacer()
                Text(exam.date.formatted(.dateTime.day().month(.abbreviated).year()))
                    .font(.system(size: 13))
                    .foregroundStyle(Ink.label)
                Text("\(days)d")
                    .font(.system(size: 14).monospacedDigit())
                    .frame(width: 54, alignment: .trailing)
                Button { withAnimation(.snappy) { store.delete(exam.id) } } label: {
                    Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(Ink.label)
                }
                .buttonStyle(.plain)
                .padding(.leading, 8)
                .help("Remove")
            }
            .padding(.vertical, 9)
        }
    }

    private var addRow: some View {
        HStack(spacing: 10) {
            TextField("Exam name, e.g. Boards", text: name.projectedValue)
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .onSubmit(add)
            DatePicker("", selection: date.projectedValue, in: Calendar.current.startOfDay(for: Date())..., displayedComponents: .date)
                .datePickerStyle(.field)
                .labelsHidden()
                .fixedSize()
            Button(action: add) {
                Image(systemName: "plus")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.black)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(Color.white))
            }
            .buttonStyle(.plain)
            .opacity(name.wrappedValue.trimmingCharacters(in: .whitespaces).isEmpty ? 0.4 : 1)
            .help("Add exam")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: 460)
        .background(Capsule().fill(Ink.surface))
        .overlay(Capsule().strokeBorder(Ink.stroke, lineWidth: 1))
    }

    private func add() {
        withAnimation(.snappy) { store.add(name: name.wrappedValue, date: date.wrappedValue) }
        name.wrappedValue = ""
    }
}

// MARK: - Stats

struct StatsView: View {
    @EnvironmentObject private var log: FocusLog
    private let selectedDay = State<Date?>(initialValue: nil)

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { ctx in
            let now = ctx.date
            let cal = Calendar.current
            let days = log.perDay(last: 7, now: now)
            let peak = max(days.map(\.seconds).max() ?? 0, 1)
            let bySubject = log.weekBySubject(now: now)
            let day = selectedDay.wrappedValue ?? cal.startOfDay(for: now)

            ScrollView {
                VStack(spacing: 30) {
                    // Totals
                    HStack(spacing: 0) {
                        statBlock("Today", FocusLog.hm(log.today(now)))
                        statBlock("This week", FocusLog.hm(log.thisWeek(now)))
                        statBlock("This month", FocusLog.hm(log.thisMonth(now)))
                        statBlock("All time", FocusLog.hm(log.allTime))
                    }
                    .padding(.top, 14)

                    HStack(spacing: 10) {
                        chip("flame", "Streak", "\(log.streak(now: now))d")
                        chip("trophy", "Longest", "\(log.longestStreak)d")
                        chip("star", "Best day", log.bestDay.map { "\(FocusLog.hm($0.seconds)) · \($0.day.formatted(.dateTime.day().month(.abbreviated)))" } ?? "–")
                        chip("chart.line.flattrend.xyaxis", "Daily avg", FocusLog.hm(log.dailyAverage(now: now)))
                    }

                    // Lifetime heatmap
                    VStack(alignment: .leading, spacing: 10) {
                        sectionTitle("LIFETIME")
                        Heatmap(now: now, selected: day) { selectedDay.wrappedValue = $0 }
                    }

                    // Selected day
                    DayDetail(day: day)

                    // Last 7 days
                    VStack(alignment: .leading, spacing: 10) {
                        sectionTitle("LAST 7 DAYS")
                        HStack(alignment: .bottom, spacing: 14) {
                            ForEach(days, id: \.day) { d in
                                let isSel = cal.isDate(d.day, inSameDayAs: day)
                                VStack(spacing: 6) {
                                    Text(d.seconds >= 60 ? FocusLog.hm(d.seconds) : "")
                                        .font(.system(size: 10).monospacedDigit())
                                        .foregroundStyle(Ink.label)
                                        .lineLimit(1)
                                        .fixedSize()
                                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                                        .fill(isSel ? Color.white : Color.white.opacity(0.3))
                                        .frame(width: 26, height: max(3, 110 * d.seconds / peak))
                                    Text(d.day.formatted(.dateTime.weekday(.narrow)))
                                        .font(.system(size: 11, weight: isSel ? .semibold : .regular))
                                        .foregroundStyle(isSel ? Color.white : Ink.label)
                                }
                                .contentShape(Rectangle())
                                .onTapGesture { selectedDay.wrappedValue = d.day }
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 160, alignment: .bottom)
                    }

                    if !bySubject.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            sectionTitle("THIS WEEK BY SUBJECT")
                            let top = bySubject.first?.seconds ?? 1
                            ForEach(bySubject, id: \.name) { row in
                                HStack(spacing: 12) {
                                    Text(row.name).font(.system(size: 13)).frame(width: 120, alignment: .leading).lineLimit(1)
                                    ProgressLine(progress: row.seconds / max(top, 1), height: 4)
                                    Text(FocusLog.hm(row.seconds))
                                        .font(.system(size: 13).monospacedDigit())
                                        .frame(width: 64, alignment: .trailing)
                                }
                            }
                        }
                    }

                    Text("Counts time from the Timer, Stopwatch and Pomodoro focus sessions (30 seconds or longer).")
                        .font(.system(size: 11))
                        .foregroundStyle(Ink.dim)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
                .padding(.bottom, 10)
            }
            .scrollIndicators(.never)
        }
    }

    private func sectionTitle(_ t: String) -> some View {
        Text(t)
            .font(.system(size: 10, weight: .semibold))
            .kerning(1.2)
            .foregroundStyle(Ink.label)
    }

    private func statBlock(_ title: String, _ value: String) -> some View {
        VStack(spacing: 6) {
            Text(value)
                .font(.system(size: 34, weight: .regular).monospacedDigit())
                .foregroundStyle(.white)
                .minimumScaleFactor(0.5)
                .lineLimit(1)
            Text(title.uppercased())
                .font(.system(size: 10, weight: .medium))
                .kerning(1.6)
                .foregroundStyle(Ink.label)
        }
        .frame(maxWidth: .infinity)
    }

    private func chip(_ icon: String, _ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: icon)
                .font(.system(size: 11))
                .foregroundStyle(Ink.label)
            Text(value)
                .font(.system(size: 14, weight: .semibold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Ink.surface))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Ink.stroke, lineWidth: 1))
    }
}

/// GitHub-style grid: one column per week, one square per day, brighter = more study.
struct Heatmap: View {
    @EnvironmentObject private var log: FocusLog
    let now: Date
    let selected: Date
    var onSelect: (Date) -> Void

    private let cell: CGFloat = 12
    private let gap: CGFloat = 3

    var body: some View {
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        // Show at least 26 weeks, or everything since the first session (up to ~2 years).
        let firstWeeks = log.firstDay.map { (cal.dateComponents([.day], from: $0, to: today).day ?? 0) / 7 + 2 } ?? 0
        let weeks = min(106, max(26, firstWeeks))
        let weekdayToday = (cal.component(.weekday, from: today) - cal.firstWeekday + 7) % 7
        let start = cal.date(byAdding: .day, value: -(weeks - 1) * 7 - weekdayToday, to: today) ?? today
        let peak = max(log.dayTotals.values.max() ?? 0, 3600)

        VStack(alignment: .leading, spacing: 8) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: gap) {
                        ForEach(0..<weeks, id: \.self) { w in
                            VStack(spacing: gap) {
                                ForEach(0..<7, id: \.self) { d in
                                    let date = cal.date(byAdding: .day, value: w * 7 + d, to: start) ?? start
                                    if date > today {
                                        Color.clear.frame(width: cell, height: cell)
                                    } else {
                                        let secs = log.seconds(on: date)
                                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                                            .fill(color(secs, peak: peak))
                                            .frame(width: cell, height: cell)
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                                    .strokeBorder(Color.white, lineWidth: cal.isDate(date, inSameDayAs: selected) ? 1.5 : 0)
                                            )
                                            .help("\(date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).year())) · \(secs >= 60 ? FocusLog.hm(secs) : "no study")")
                                            .onTapGesture { onSelect(date) }
                                    }
                                }
                            }
                            .id(w)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .onAppear { proxy.scrollTo(weeks - 1, anchor: .trailing) }
            }
            HStack(spacing: 6) {
                Spacer()
                Text("Less").font(.system(size: 10)).foregroundStyle(Ink.label)
                ForEach([0.0, 0.2, 0.45, 0.7, 1.0], id: \.self) { f in
                    RoundedRectangle(cornerRadius: 3).fill(color(f * peak, peak: peak)).frame(width: 10, height: 10)
                }
                Text("More").font(.system(size: 10)).foregroundStyle(Ink.label)
            }
        }
    }

    private func color(_ secs: Double, peak: Double) -> Color {
        if secs < 60 { return Color.white.opacity(0.07) }
        let f = min(1, secs / peak)
        return Color.white.opacity(0.28 + 0.72 * f)
    }
}

/// One day's total and its sessions, each removable.
struct DayDetail: View {
    @EnvironmentObject private var log: FocusLog
    @EnvironmentObject private var syllabus: SyllabusStore
    let day: Date

    var body: some View {
        let sessions = log.daySessions(day)
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(Calendar.current.isDateInToday(day) ? "Today" : day.formatted(.dateTime.weekday(.wide).day().month(.wide).year()))
                    .font(.system(size: 15, weight: .semibold))
                Spacer()
                Text(FocusLog.hm(log.seconds(on: day)))
                    .font(.system(size: 15, weight: .semibold).monospacedDigit())
            }
            .padding(.bottom, 8)

            if sessions.isEmpty {
                Text("No study sessions this day.")
                    .font(.system(size: 13))
                    .foregroundStyle(Ink.label)
                    .padding(.vertical, 6)
            } else {
                ForEach(sessions) { s in
                    SessionRow(session: s, subject: syllabus.subjects.first { $0.id == s.subjectID }?.name)
                }
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Ink.surface))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Ink.stroke, lineWidth: 1))
    }
}

struct SessionRow: View {
    @EnvironmentObject private var log: FocusLog
    let session: FocusSession
    let subject: String?
    private let hovering = State(initialValue: false)

    var body: some View {
        let end = session.start.addingTimeInterval(session.seconds)
        VStack(spacing: 0) {
            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
            HStack(spacing: 10) {
                Text("\(session.start.formatted(date: .omitted, time: .shortened)) – \(end.formatted(date: .omitted, time: .shortened))")
                    .font(.system(size: 13).monospacedDigit())
                    .frame(width: 150, alignment: .leading)
                Text(session.kind.capitalized)
                    .font(.system(size: 12))
                    .foregroundStyle(Ink.label)
                if let subject, !subject.isEmpty {
                    Text(subject)
                        .font(.system(size: 11, weight: .medium))
                        .padding(.horizontal, 8).padding(.vertical, 2)
                        .background(Capsule().fill(Color.white.opacity(0.08)))
                }
                Spacer()
                Text(FocusLog.hm(session.seconds))
                    .font(.system(size: 13, weight: .medium).monospacedDigit())
                Button { withAnimation(.snappy) { log.delete(session.id) } } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Ink.label)
                        .frame(width: 20, height: 20)
                        .background(Circle().fill(Color.white.opacity(0.07)))
                }
                .buttonStyle(.plain)
                .opacity(hovering.wrappedValue ? 1 : 0)
                .help("Delete this session")
            }
            .padding(.vertical, 8)
        }
        .contentShape(Rectangle())
        .onHover { hovering.wrappedValue = $0 }
        .contextMenu {
            Button("Delete Session", role: .destructive) { log.delete(session.id) }
        }
    }
}

/// "Logged 47m · Undo" / "Session deleted · Undo", shown for a few seconds.
struct FocusEventToast: View {
    @EnvironmentObject private var log: FocusLog

    var body: some View {
        ZStack { toast }
            .animation(.snappy, value: log.lastEvent)
    }

    @ViewBuilder
    private var toast: some View {
        if let event = log.lastEvent {
            HStack(spacing: 12) {
                Image(systemName: icon(event))
                    .font(.system(size: 12, weight: .semibold))
                Text(text(event))
                    .font(.system(size: 13, weight: .medium))
                Button("Undo") { withAnimation(.snappy) { log.undoLastEvent() } }
                    .buttonStyle(.plain)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Capsule().fill(Color.white))
                Button { withAnimation(.snappy) { log.dismissEvent() } } label: {
                    Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(Ink.label)
                }
                .buttonStyle(.plain)
            }
            .padding(.leading, 16).padding(.trailing, 12).padding(.vertical, 9)
            .background(Capsule().fill(Color(white: 0.12)))
            .overlay(Capsule().strokeBorder(Ink.stroke, lineWidth: 1))
            .shadow(color: .black.opacity(0.5), radius: 14, y: 6)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    private func icon(_ e: FocusLog.Event) -> String {
        if case .logged = e { return "checkmark.circle" }
        return "trash"
    }

    private func text(_ e: FocusLog.Event) -> String {
        switch e {
        case .logged(let s): return "Logged \(FocusLog.hm(s.seconds)) of study"
        case .deleted(let s): return "Deleted \(FocusLog.hm(s.seconds)) session"
        }
    }
}

/// Small control to tag focus time with a Syllabus subject. Hidden if there are no subjects.
struct StudyingPicker: View {
    @EnvironmentObject private var log: FocusLog
    @EnvironmentObject private var syllabus: SyllabusStore
    private let open = State(initialValue: false)

    var body: some View {
        if !syllabus.subjects.isEmpty {
            let current = syllabus.subjects.first { $0.id == log.currentSubjectID }
            Button { open.wrappedValue.toggle() } label: {
                HStack(spacing: 6) {
                    Text("Studying").foregroundStyle(Ink.label)
                    Text(current.map { $0.name.isEmpty ? "Untitled" : $0.name } ?? "General").foregroundStyle(Color.white)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Ink.label)
                }
                .font(.system(size: 13, weight: .medium))
                .padding(.horizontal, 12).padding(.vertical, 5)
                .background(Capsule().fill(Ink.surface))
                .overlay(Capsule().strokeBorder(Ink.stroke, lineWidth: 1))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .popover(isPresented: open.projectedValue, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    option("General (no subject)", selected: log.currentSubjectID == nil) { log.currentSubjectID = nil }
                    Divider().padding(.vertical, 4)
                    ForEach(syllabus.subjects) { s in
                        option(s.name.isEmpty ? "Untitled" : s.name, selected: log.currentSubjectID == s.id) { log.currentSubjectID = s.id }
                    }
                }
                .padding(8)
                .frame(minWidth: 200)
                .preferredColorScheme(.dark)
            }
        }
    }

    private func option(_ title: String, selected: Bool, _ action: @escaping () -> Void) -> some View {
        Button {
            action()
            open.wrappedValue = false
        } label: {
            HStack {
                Text(title).font(.system(size: 13))
                Spacer()
                if selected { Image(systemName: "checkmark").font(.system(size: 11, weight: .semibold)) }
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
