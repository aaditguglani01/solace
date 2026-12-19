import SwiftUI

// MARK: - Data

struct CheckIn: Codable, Equatable {
    /// 1 rough … 5 great
    var mood: Int
    /// 0…100
    var energy: Int
}

enum GoalKind: String, Codable, CaseIterable, Identifiable {
    case manual, studyHours, passDays, chapters, mockAverage
    var id: Self { self }
    var title: String {
        switch self {
        case .manual: return "I'll update it myself"
        case .studyHours: return "Hours studied (automatic)"
        case .passDays: return "Pass days (automatic)"
        case .chapters: return "Chapters finished (automatic)"
        case .mockAverage: return "Mock test average % (automatic)"
        }
    }
    var unit: String {
        switch self {
        case .manual: return ""
        case .studyHours: return "h"
        case .passDays: return " days"
        case .chapters: return " chapters"
        case .mockAverage: return "%"
        }
    }
}

struct YearGoal: Identifiable, Codable, Equatable {
    var id = UUID()
    var year: Int
    var title: String
    var kind: GoalKind = .manual
    var target: Double = 1
    var manualProgress: Double = 0
}

struct WeekReview: Codable, Equatable {
    var good = ""
    var fix = ""
}

struct MockTest: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var subjectID: UUID?
    var date: Date
    var score: Double
    var outOf: Double
    var percent: Double { outOf > 0 ? score / outOf * 100 : 0 }
}

struct YearData: Codable, Equatable {
    var visions: [String: String] = [:]          // "2027" → line
    var goals: [YearGoal] = []
    var checkins: [String: CheckIn] = [:]       // day key
    var reviews: [String: WeekReview] = [:]     // week-start day key
    var tests: [MockTest] = []
    var welcomedYears: [Int] = []
    /// nil until first edited; then your own list.
    var milestones: [MilestoneDef]?
}

@MainActor
final class YearStore: ObservableObject {
    static let shared = YearStore()

    @Published var data: YearData { didSet { saver.schedule(data) } }
    private let saver = DebouncedSaver<YearData>("year.json")
    func flush() { saver.flush() }

    init() { data = Storage.load(YearData.self, "year.json") ?? YearData() }

    // Vision
    func vision(_ year: Int) -> String { data.visions[String(year)] ?? "" }
    func setVision(_ year: Int, _ text: String) { data.visions[String(year)] = text }

    // Check-ins
    func checkIn(on day: Date) -> CheckIn? { data.checkins[DayKey.of(day)] }
    func setCheckIn(_ c: CheckIn, on day: Date) { data.checkins[DayKey.of(day)] = c }
    func clearCheckIn(on day: Date) { data.checkins.removeValue(forKey: DayKey.of(day)) }

    // Goals
    func goals(_ year: Int) -> [YearGoal] { data.goals.filter { $0.year == year } }
    func saveGoal(_ g: YearGoal) {
        if let i = data.goals.firstIndex(where: { $0.id == g.id }) { data.goals[i] = g } else { data.goals.append(g) }
    }
    func deleteGoal(_ id: UUID) { data.goals.removeAll { $0.id == id } }

    func progress(of g: YearGoal) -> Double {
        let cal = Calendar.current
        guard let interval = cal.date(from: DateComponents(year: g.year, month: 1, day: 1))
            .flatMap({ cal.dateInterval(of: .year, for: $0) }) else { return 0 }
        switch g.kind {
        case .manual: return g.manualProgress
        case .studyHours: return FocusLog.shared.total(in: interval) / 3600
        case .passDays:
            let hs = HabitStore.shared
            guard hs.rules.anyEnabled else { return 0 }
            var n = 0
            var d = interval.start
            let end = min(interval.end, Date())
            while d < end {
                if hs.isTracked(d) && hs.isPass(d) { n += 1 }
                d = cal.date(byAdding: .day, value: 1, to: d) ?? end
            }
            return Double(n)
        case .chapters:
            return Double(SyllabusStore.shared.subjects.flatMap(\.chapters).filter {
                $0.done && ($0.doneAt.map { interval.contains($0) } ?? false)
            }.count)
        case .mockAverage:
            let t = data.tests.filter { interval.contains($0.date) }
            return t.isEmpty ? 0 : t.map(\.percent).reduce(0, +) / Double(t.count)
        }
    }

    // Weekly reviews
    static func weekStart(_ d: Date) -> Date {
        Calendar.current.dateInterval(of: .weekOfYear, for: d)?.start ?? Calendar.current.startOfDay(for: d)
    }
    func review(weekOf d: Date) -> WeekReview { data.reviews[DayKey.of(Self.weekStart(d))] ?? WeekReview() }
    func setReview(_ r: WeekReview, weekOf d: Date) { data.reviews[DayKey.of(Self.weekStart(d))] = r }

    // Mock tests
    func addTest(_ t: MockTest) { data.tests.append(t); data.tests.sort { $0.date < $1.date } }
    func deleteTest(_ id: UUID) { data.tests.removeAll { $0.id == id } }

    var milestones: [MilestoneDef] { data.milestones ?? MilestoneDef.defaults }
    func saveMilestone(_ m: MilestoneDef) {
        var list = milestones
        if let i = list.firstIndex(where: { $0.id == m.id }) { list[i] = m } else { list.append(m) }
        data.milestones = list
    }
    func deleteMilestone(_ id: UUID) { data.milestones = milestones.filter { $0.id != id } }

    func markWelcomed(_ year: Int) { if !data.welcomedYears.contains(year) { data.welcomedYears.append(year) } }
}

// MARK: - Milestones (editable)

enum MilestoneKind: String, Codable, CaseIterable, Identifiable {
    case studyHours, streak, passDays, syllabus, mockTests, manual
    var id: Self { self }
    var title: String {
        switch self {
        case .studyHours: return "Hours studied (all time)"
        case .streak: return "Longest study streak (days)"
        case .passDays: return "Pass days (all time)"
        case .syllabus: return "Syllabus done (%)"
        case .mockTests: return "Mock tests logged"
        case .manual: return "I'll mark it myself"
        }
    }
    var defaultIcon: String {
        switch self {
        case .studyHours: return "hourglass"
        case .streak: return "flame.fill"
        case .passDays: return "checkmark.seal.fill"
        case .syllabus: return "book.closed.fill"
        case .mockTests: return "doc.text.fill"
        case .manual: return "star.fill"
        }
    }
}

struct MilestoneDef: Identifiable, Codable, Equatable {
    var id = UUID()
    var title: String
    var icon: String
    var kind: MilestoneKind
    var target: Double = 1
    var done = false            // for manual milestones

    static var defaults: [MilestoneDef] {
        var out: [MilestoneDef] = []
        for h in [50, 100, 250, 500] { out.append(MilestoneDef(title: "\(h) hours", icon: "hourglass", kind: .studyHours, target: Double(h))) }
        for s in [7, 30] { out.append(MilestoneDef(title: "\(s)-day streak", icon: "flame.fill", kind: .streak, target: Double(s))) }
        for p in [25, 100] { out.append(MilestoneDef(title: "\(p) pass days", icon: "checkmark.seal.fill", kind: .passDays, target: Double(p))) }
        for q in [50, 100] { out.append(MilestoneDef(title: q == 100 ? "Syllabus done" : "Syllabus \(q)%", icon: "book.closed.fill", kind: .syllabus, target: Double(q))) }
        out.append(MilestoneDef(title: "10 mock tests", icon: "doc.text.fill", kind: .mockTests, target: 10))
        return out
    }
}

@MainActor
enum Milestones {
    static func passDaysAllTime() -> Int {
        let hs = HabitStore.shared
        guard hs.rules.anyEnabled, let start = hs.trackingStart else { return 0 }
        let cal = Calendar.current
        var n = 0
        var d = start
        while d <= Date() {
            if hs.isPass(d) { n += 1 }
            d = cal.date(byAdding: .day, value: 1, to: d) ?? .distantFuture
        }
        return n
    }

    /// Current value toward a milestone.
    static func value(_ m: MilestoneDef, passDays: Int) -> Double {
        switch m.kind {
        case .studyHours: return FocusLog.shared.allTime / 3600
        case .streak: return Double(FocusLog.shared.longestStreak)
        case .passDays: return Double(passDays)
        case .syllabus: return SyllabusStore.shared.overall * 100
        case .mockTests: return Double(YearStore.shared.data.tests.count)
        case .manual: return m.done ? 1 : 0
        }
    }

    static func reached(_ m: MilestoneDef, passDays: Int) -> Bool {
        m.kind == .manual ? m.done : value(m, passDays: passDays) >= m.target
    }
}
