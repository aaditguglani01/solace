import SwiftUI

// MARK: - Home

struct HomeView: View {
    @EnvironmentObject private var planner: PlannerStore
    @EnvironmentObject private var habits: HabitStore
    @EnvironmentObject private var focus: FocusLog
    @EnvironmentObject private var syllabus: SyllabusStore
    @EnvironmentObject private var exams: ExamStore
    @AppStorage("goal.studyHours") private var goalHours = 6.0

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { ctx in
            let now = ctx.date
            let today = planner.occurrences(on: now)
            let planDone = today.filter(\.done).count
            let sched = habits.scheduled(on: now)
            let habitsDone = sched.filter { habits.isDone($0, on: now) }.count
            let studied = focus.seconds(on: now)
            let rings: [RingSpec] = [
                RingSpec(name: "Study", detail: "\(FocusLog.hm(studied)) of \(fmtHours(goalHours))",
                         fraction: studied / max(60, goalHours * 3600), color: Color(nsColor: NSColor(hex: "FF6B6B"))),
                RingSpec(name: "Habits", detail: "\(habitsDone) of \(sched.count) done",
                         fraction: sched.isEmpty ? 0 : Double(habitsDone) / Double(sched.count), color: tickGreen),
                RingSpec(name: "Plan", detail: "\(planDone) of \(today.count) done",
                         fraction: today.isEmpty ? 0 : Double(planDone) / Double(today.count), color: Color(nsColor: NSColor(hex: "4DA8FF"))),
                RingSpec(name: "Syllabus", detail: "\(syllabus.totalDone) of \(syllabus.totalChapters) chapters",
                         fraction: syllabus.overall, color: Color(nsColor: NSColor(hex: "FECA57"))),
            ]

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(now.formatted(.dateTime.weekday(.wide))).font(.system(size: 30, weight: .bold))
                        Text(now.formatted(.dateTime.day().month(.wide).year())).font(.system(size: 13)).foregroundStyle(Ink.label)
                    }
                    .padding(.top, 8)

                    HStack(alignment: .top, spacing: 16) {
                        // Day rings
                        VStack(alignment: .leading, spacing: 14) {
                            label("DAY RINGS")
                            HStack(spacing: 18) {
                                ConcentricDotRings(rings: rings).frame(width: 170, height: 170)
                                VStack(alignment: .leading, spacing: 12) {
                                    ForEach(rings) { r in
                                        HStack(alignment: .top, spacing: 8) {
                                            Circle().fill(r.color).frame(width: 8, height: 8).padding(.top, 4)
                                            VStack(alignment: .leading, spacing: 1) {
                                                HStack {
                                                    Text(r.name).font(.system(size: 13, weight: .semibold))
                                                    Spacer(minLength: 6)
                                                    Text("\(Int(min(1, r.fraction) * 100))%").font(.system(size: 12).monospacedDigit()).foregroundStyle(Ink.label)
                                                }
                                                Text(r.detail).font(.system(size: 11)).foregroundStyle(Ink.label)
                                            }
                                        }
                                    }
                                }
                                .frame(minWidth: 150)
                            }
                        }
                        .padding(18)
                        .depthCard()

                        TodayPlanCard()
                            .frame(maxWidth: .infinity)
                    }

                    HStack(spacing: 14) {
                        examCard(now)
                        statCard("STUDIED TODAY", FocusLog.hm(studied), "goal \(fmtHours(goalHours))")
                        statCard("STUDY STREAK", "\(focus.streak(now: now))", "days in a row")
                        passCard(now)
                    }

                    weekCard(now)
                }
                .frame(maxWidth: 980)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 24)
                .padding(.bottom, 16)
            }
            .scrollIndicators(.never)
        }
    }

    private func fmtHours(_ h: Double) -> String { h == h.rounded() ? "\(Int(h))h" : String(format: "%.1fh", h) }

    private func label(_ t: String) -> some View {
        Text(t).font(.system(size: 10, weight: .semibold)).kerning(1.4).foregroundStyle(Ink.label)
    }

    private func examCard(_ now: Date) -> some View {
        let next = exams.upcoming(now).first
        return VStack(alignment: .leading, spacing: 4) {
            label("NEXT EXAM")
            if let e = next {
                BigNumber(text: "\(ExamStore.daysUntil(e.date, from: now))", size: 40)
                Text("days until \(e.name)").font(.system(size: 11)).foregroundStyle(Ink.label).lineLimit(1)
            } else {
                Text("–").font(.system(size: 40))
                Text("add one in Time › Exams").font(.system(size: 11)).foregroundStyle(Ink.label)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .depthCard(radius: 18)
    }

    private func statCard(_ title: String, _ value: String, _ sub: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            label(title)
            if value.allSatisfy({ $0.isNumber }) {
                BigNumber(text: value, size: 40)
            } else {
                Text(value).font(.system(size: 32, weight: .regular).monospacedDigit()).frame(height: 48)
            }
            Text(sub).font(.system(size: 11)).foregroundStyle(Ink.label)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .depthCard(radius: 18)
    }

    private func passCard(_ now: Date) -> some View {
        let on = habits.rules.anyEnabled
        let pass = on && habits.isPass(now)
        return VStack(alignment: .leading, spacing: 4) {
            label("PASS TODAY")
            HStack(spacing: 8) {
                Image(systemName: pass ? "checkmark.seal.fill" : "seal")
                    .font(.system(size: 26)).foregroundStyle(pass ? tickGreen : Ink.label)
                Text(on ? (pass ? "Pass" : "Not yet") : "–").font(.system(size: 26, weight: .semibold))
            }
            .frame(height: 48, alignment: .leading)
            Text(on ? "\(habits.passStreak(now: now))-day pass streak" : "set rules in Habits").font(.system(size: 11)).foregroundStyle(Ink.label)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .depthCard(radius: 18)
    }

    private func weekCard(_ now: Date) -> some View {
        let days = focus.perDay(last: 7, now: now)
        let peak = max(days.map(\.seconds).max() ?? 0, goalHours * 3600, 3600)
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                label("THIS WEEK")
                Spacer()
                Text(FocusLog.hm(days.map(\.seconds).reduce(0, +))).font(.system(size: 13, weight: .semibold).monospacedDigit())
            }
            HStack(alignment: .bottom, spacing: 12) {
                ForEach(days, id: \.day) { d in
                    let isToday = Calendar.current.isDate(d.day, inSameDayAs: now)
                    let hitGoal = d.seconds >= goalHours * 3600
                    VStack(spacing: 6) {
                        ZStack(alignment: .bottom) {
                            Capsule().fill(Color.white.opacity(0.05)).frame(height: 90)
                            Capsule()
                                .fill(LinearGradient(colors: [Color.white.opacity(0.4), .white], startPoint: .bottom, endPoint: .top))
                                .frame(height: d.seconds < 60 ? 0 : max(8, 90 * d.seconds / peak))
                                .shadow(color: .white.opacity(hitGoal ? 0.45 : 0.1), radius: hitGoal ? 6 : 2)
                        }
                        .frame(maxWidth: 34)
                        Text(d.day.formatted(.dateTime.weekday(.abbreviated)))
                            .font(.system(size: 11, weight: isToday ? .semibold : .regular))
                            .foregroundStyle(isToday ? Color.white : Ink.label)
                    }
                    .frame(maxWidth: .infinity)
                    .help(FocusLog.hm(d.seconds))
                }
            }
        }
        .padding(18)
        .depthCard()
    }
}

// MARK: - Today card (from the Planner)

struct TodayPlanCard: View {
    @EnvironmentObject private var planner: PlannerStore
    @EnvironmentObject private var exams: ExamStore

    var body: some View {
        let cal = Calendar.current
        let today = planner.occurrences(on: Date())
        let overdue = planner.overdue
        let upcoming: [(day: Date, occ: PlanOccurrence)] = (1...7).flatMap { n -> [(day: Date, occ: PlanOccurrence)] in
            guard let d = cal.date(byAdding: .day, value: n, to: cal.startOfDay(for: Date())) else { return [] }
            return planner.occurrences(on: d).filter { !$0.done }.map { (day: d, occ: $0) }
        }
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("TODAY").font(.system(size: 10, weight: .semibold)).kerning(1.4).foregroundStyle(Ink.label)
                Spacer()
                Button { WindowOpener.open(tab: .planner) } label: {
                    Label("Planner", systemImage: "arrow.up.right").font(.system(size: 11, weight: .medium)).foregroundStyle(Ink.label)
                }
                .buttonStyle(.plain)
            }
            if !overdue.isEmpty {
                Text("\(overdue.count) unfinished from earlier · open Planner to move them")
                    .font(.system(size: 11)).foregroundStyle(missRed.opacity(0.9))
            }
            if today.isEmpty {
                Text("Nothing planned for today.").font(.system(size: 12)).foregroundStyle(Ink.dim)
            }
            ForEach(today) { o in PlanRowView(occ: o) }

            if !upcoming.isEmpty {
                Text("COMING UP").font(.system(size: 10, weight: .semibold)).kerning(1.4).foregroundStyle(Ink.label).padding(.top, 6)
                ForEach(Array(upcoming.prefix(5).enumerated()), id: \.offset) { _, u in
                    HStack(spacing: 8) {
                        Text(u.day.formatted(.dateTime.weekday(.abbreviated)))
                            .font(.system(size: 10, weight: .semibold)).foregroundStyle(Ink.label).frame(width: 30, alignment: .leading)
                        if let t = u.occ.entry.time {
                            Text(PlannerStore.timeText(t)).font(.system(size: 10).monospacedDigit()).foregroundStyle(Color.white.opacity(0.7))
                        }
                        Text(u.occ.entry.text).font(.system(size: 12)).lineLimit(1)
                    }
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .depthCard()
    }
}

// MARK: - Concentric dot rings

struct RingSpec: Identifiable {
    var id: String { name }
    let name: String
    let detail: String
    let fraction: Double
    let color: Color
}

struct ConcentricDotRings: View {
    let rings: [RingSpec]

    var body: some View {
        Canvas { ctx, size in
            let side = min(size.width, size.height)
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let gap = side / 2 / CGFloat(rings.count + 1)
            for (i, ring) in rings.enumerated() {
                let r = side / 2 - CGFloat(i) * gap - gap * 0.45
                let dotsCount = max(12, Int(2 * .pi * r / (gap * 0.62)))
                let dot = gap * 0.42
                let lit = Int((min(1, max(0, ring.fraction)) * Double(dotsCount)).rounded())
                for k in 0..<dotsCount {
                    let a = Double(k) / Double(dotsCount) * 2 * .pi - .pi / 2
                    let p = CGPoint(x: center.x + r * cos(a), y: center.y + r * sin(a))
                    let rect = CGRect(x: p.x - dot / 2, y: p.y - dot / 2, width: dot, height: dot)
                    ctx.fill(Path(ellipseIn: rect), with: .color(k < lit ? ring.color : Color.white.opacity(0.08)))
                }
            }
        }
    }
}
