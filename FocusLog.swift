import Foundation

/// One block of focused time from the Timer, Stopwatch or a Pomodoro focus phase.
struct FocusSession: Identifiable, Codable, Equatable {
    var id = UUID()
    var start: Date
    var seconds: Double
    var subjectID: UUID?
    var kind: String
}

@MainActor
final class FocusLog: ObservableObject {
    static let shared = FocusLog()

    /// Sessions shorter than this are ignored (accidental starts).
    static let minimumSeconds: Double = 30

    @Published private(set) var sessions: [FocusSession] {
        didSet { rebuildDayTotals() }
    }

    /// Seconds studied per calendar day (key = start of day). Rebuilt whenever sessions change.
    private(set) var dayTotals: [Date: Double] = [:]

    /// Shown briefly at the bottom of the window with an Undo button.
    enum Event: Equatable {
        case logged(FocusSession)
        case deleted(FocusSession)
    }
    @Published var lastEvent: Event?
    private var eventToken = 0

    /// Optional: what the user is studying right now (a Syllabus subject). nil = general.
    @Published var currentSubjectID: UUID? {
        didSet { UserDefaults.standard.set(currentSubjectID?.uuidString, forKey: "focus.subject") }
    }

    init() {
        sessions = Storage.load([FocusSession].self, "focus.json") ?? []
        currentSubjectID = UserDefaults.standard.string(forKey: "focus.subject").flatMap { UUID(uuidString: $0) }
        rebuildDayTotals()
    }

    private func rebuildDayTotals() {
        let cal = Calendar.current
        var t: [Date: Double] = [:]
        for s in sessions { t[cal.startOfDay(for: s.start), default: 0] += s.seconds }
        dayTotals = t
    }

    private func show(_ event: Event) {
        lastEvent = event
        eventToken += 1
        let token = eventToken
        DispatchQueue.main.asyncAfter(deadline: .now() + 7) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.eventToken == token else { return }
                self.lastEvent = nil
            }
        }
    }

    func dismissEvent() { lastEvent = nil }

    /// Removes a session (e.g. an accidental one). Can be undone from the toast.
    func delete(_ id: UUID) {
        guard let i = sessions.firstIndex(where: { $0.id == id }) else { return }
        let removed = sessions.remove(at: i)
        Storage.save(sessions, "focus.json")
        show(.deleted(removed))
    }

    func undoLastEvent() {
        switch lastEvent {
        case .logged(let s):
            sessions.removeAll { $0.id == s.id }
        case .deleted(let s):
            if !sessions.contains(where: { $0.id == s.id }) {
                sessions.append(s)
                sessions.sort { $0.start < $1.start }
            }
        case nil:
            return
        }
        Storage.save(sessions, "focus.json")
        lastEvent = nil
    }

    /// Sessions that started on the given day, oldest first.
    func daySessions(_ day: Date) -> [FocusSession] {
        guard let interval = Calendar.current.dateInterval(of: .day, for: day) else { return [] }
        return sessions.filter { interval.contains($0.start) }.sorted { $0.start < $1.start }
    }

    func seconds(on day: Date) -> Double { dayTotals[Calendar.current.startOfDay(for: day)] ?? 0 }

    func thisMonth(_ now: Date = Date()) -> Double {
        total(in: Calendar.current.dateInterval(of: .month, for: now))
    }

    var firstDay: Date? { dayTotals.keys.min() }

    var bestDay: (day: Date, seconds: Double)? {
        dayTotals.max { $0.value < $1.value }.map { (day: $0.key, seconds: $0.value) }
    }

    /// Average per day since the first session (days with no study count as zero).
    func dailyAverage(now: Date = Date()) -> Double {
        guard let first = firstDay else { return 0 }
        let cal = Calendar.current
        let days = (cal.dateComponents([.day], from: first, to: cal.startOfDay(for: now)).day ?? 0) + 1
        return allTime / Double(max(1, days))
    }

    /// Longest run of consecutive days with at least 1 minute of study.
    var longestStreak: Int {
        let cal = Calendar.current
        let days = dayTotals.filter { $0.value >= 60 }.keys.sorted()
        var best = 0, run = 0
        var prev: Date?
        for d in days {
            if let p = prev, let next = cal.date(byAdding: .day, value: 1, to: p), cal.isDate(next, inSameDayAs: d) {
                run += 1
            } else {
                run = 1
            }
            best = max(best, run)
            prev = d
        }
        return best
    }

    func log(seconds: Double, kind: String, endingAt end: Date = Date()) {
        guard seconds >= Self.minimumSeconds else { return }
        let subject = currentSubjectID.flatMap { id in SyllabusStore.shared.subjects.contains { $0.id == id } ? id : nil }
        let session = FocusSession(start: end.addingTimeInterval(-seconds), seconds: seconds, subjectID: subject, kind: kind)
        sessions.append(session)
        Storage.save(sessions, "focus.json")
        show(.logged(session))
    }

    func replaceAll(_ new: [FocusSession]) {
        sessions = new
        Storage.save(sessions, "focus.json")
    }

    // MARK: Stats

    func total(in interval: DateInterval?) -> Double {
        guard let interval else { return sessions.reduce(0) { $0 + $1.seconds } }
        return sessions.filter { interval.contains($0.start) }.reduce(0) { $0 + $1.seconds }
    }

    func today(_ now: Date = Date()) -> Double {
        total(in: Calendar.current.dateInterval(of: .day, for: now))
    }

    func thisWeek(_ now: Date = Date()) -> Double {
        total(in: Calendar.current.dateInterval(of: .weekOfYear, for: now))
    }

    var allTime: Double { total(in: nil) }

    /// Seconds per day for the last `days` days, oldest first.
    func perDay(last days: Int, now: Date = Date()) -> [(day: Date, seconds: Double)] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        return (0..<days).reversed().compactMap { offset -> (day: Date, seconds: Double)? in
            guard let day = cal.date(byAdding: .day, value: -offset, to: today) else { return nil }
            return (day, seconds(on: day))
        }
    }

    /// Consecutive days (ending today, or yesterday if nothing yet today) with at least 1 minute of focus.
    func streak(now: Date = Date()) -> Int {
        let cal = Calendar.current
        var day = cal.startOfDay(for: now)
        if seconds(on: now) < 60, let y = cal.date(byAdding: .day, value: -1, to: day) { day = y }
        var count = 0
        while seconds(on: day) >= 60 {
            count += 1
            guard let prev = cal.date(byAdding: .day, value: -1, to: day) else { break }
            day = prev
        }
        return count
    }

    /// This week's time per subject (only sessions tagged with a subject).
    func weekBySubject(now: Date = Date()) -> [(name: String, seconds: Double)] {
        guard let week = Calendar.current.dateInterval(of: .weekOfYear, for: now) else { return [] }
        var totals: [UUID: Double] = [:]
        for s in sessions where week.contains(s.start) {
            if let id = s.subjectID { totals[id, default: 0] += s.seconds }
        }
        let subjects = SyllabusStore.shared.subjects
        var rows: [(name: String, seconds: Double)] = []
        for (id, secs) in totals {
            if let subject = subjects.first(where: { $0.id == id }) {
                rows.append((name: subject.name.isEmpty ? "Untitled" : subject.name, seconds: secs))
            }
        }
        return rows.sorted { $0.seconds > $1.seconds }
    }

    static func hm(_ seconds: Double) -> String {
        let m = Int(seconds / 60)
        let h = m / 60, mm = m % 60
        if h > 0 { return mm > 0 ? "\(h)h \(mm)m" : "\(h)h" }
        return "\(mm)m"
    }
}
