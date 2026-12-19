import SwiftUI

struct YearView: View {
    @EnvironmentObject private var year: YearStore
    @EnvironmentObject private var focus: FocusLog
    @EnvironmentObject private var habits: HabitStore
    @EnvironmentObject private var syllabus: SyllabusStore
    private let shown = State(initialValue: YearView.defaultYear())
    private let editingGoal = State<YearGoal?>(initialValue: nil)
    private let editingVision = State(initialValue: false)
    private let visionDraft = State(initialValue: "")
    private let editingMilestone = State<MilestoneDef?>(initialValue: nil)

    /// In December, start on next year so you can set it up.
    static func defaultYear() -> Int {
        let cal = Calendar.current
        let y = cal.component(.year, from: Date())
        return cal.component(.month, from: Date()) == 12 ? y + 1 : y
    }

    var body: some View {
        let y = shown.wrappedValue
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .lastTextBaseline) {
                    Text(String(y)).font(.system(size: 54, weight: .bold).monospacedDigit())
                    Text(isFutureYear ? "is coming" : "your year").font(.system(size: 15)).foregroundStyle(Ink.label)
                    Spacer()
                    arrow("chevron.left") { shown.wrappedValue -= 1 }
                    arrow("chevron.right") { shown.wrappedValue += 1 }
                }
                .padding(.top, 8)

                visionCard(y)
                goalsCard(y)
                numbersCard(y)
                YearPixels(year: y)
                WeeklyReviewCard()
                milestonesCard
            }
            .frame(maxWidth: 980)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24)
            .padding(.bottom, 20)
        }
        .scrollIndicators(.never)
        .sheet(item: editingGoal.projectedValue) { g in GoalEditor(goal: g) }
        .sheet(item: editingMilestone.projectedValue) { m in MilestoneEditor(milestone: m) }
    }

    private var isFutureYear: Bool { shown.wrappedValue > Calendar.current.component(.year, from: Date()) }

    private func arrow(_ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.white.opacity(0.75))
                .frame(width: 30, height: 30)
                .background(Circle().fill(Color.white.opacity(0.07)))
                .overlay(Circle().strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func label(_ t: String) -> some View {
        Text(t).font(.system(size: 10, weight: .semibold)).kerning(1.4).foregroundStyle(Ink.label)
    }

    // MARK: Vision

    private func visionCard(_ y: Int) -> some View {
        let v = year.vision(y)
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                label("\(String(y)) · VISION")
                Spacer()
                if !editingVision.wrappedValue {
                    Button(v.isEmpty ? "Write it" : "Edit") {
                        visionDraft.wrappedValue = v
                        editingVision.wrappedValue = true
                    }
                    .buttonStyle(.plain).font(.system(size: 11, weight: .medium)).foregroundStyle(Ink.label)
                }
            }
            if editingVision.wrappedValue {
                TextField("One line for your year, in your own words", text: visionDraft.projectedValue, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.system(size: 24, weight: .regular, design: .serif))
                    .lineLimit(1...3)
                    .onSubmit { saveVision(y) }
                HStack {
                    Spacer()
                    Button("Cancel") { editingVision.wrappedValue = false }
                    Button("Save") { saveVision(y) }.keyboardShortcut(.defaultAction)
                }
            } else {
                Text(v.isEmpty ? "What do you want \(String(y)) to be about?" : v)
                    .font(.system(size: 26, weight: .regular, design: .serif))
                    .italic(v.isEmpty)
                    .foregroundStyle(v.isEmpty ? Ink.label : Color.white)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .depthCard()
    }

    private func saveVision(_ y: Int) {
        year.setVision(y, visionDraft.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines))
        editingVision.wrappedValue = false
    }

    // MARK: Goals

    private func goalsCard(_ y: Int) -> some View {
        let goals = year.goals(y)
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                label("GOALS OF THE YEAR")
                Spacer()
                Button { editingGoal.wrappedValue = YearGoal(year: y, title: "", kind: .studyHours, target: 500) } label: {
                    Label("Add goal", systemImage: "plus").font(.system(size: 11, weight: .medium)).foregroundStyle(Ink.label)
                }
                .buttonStyle(.plain)
            }
            if goals.isEmpty {
                Text("e.g. 95% in boards · 500 hours studied · 200 pass days · read 12 books")
                    .font(.system(size: 13)).foregroundStyle(Ink.label)
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)], spacing: 14) {
                ForEach(goals) { g in goalTile(g) }
            }
        }
        .padding(22)
        .depthCard()
    }

    private func goalTile(_ g: YearGoal) -> some View {
        let p = year.progress(of: g)
        let frac = g.target > 0 ? min(1, p / g.target) : 0
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                Text(g.title).font(.system(size: 15, weight: .semibold)).lineLimit(2)
                Spacer()
                Text("\(Int((frac * 100).rounded()))%").font(.system(size: 15, weight: .semibold).monospacedDigit())
                    .foregroundStyle(frac >= 1 ? tickGreen : Color.white)
            }
            ProgressLine(progress: frac, height: 5)
            HStack {
                Text("\(fmt(p))\(g.kind.unit) of \(fmt(g.target))\(g.kind.unit)")
                    .font(.system(size: 11).monospacedDigit()).foregroundStyle(Ink.label)
                Spacer()
                if g.kind == .manual {
                    Button { var x = g; x.manualProgress = max(0, x.manualProgress - 1); year.saveGoal(x) } label: { Image(systemName: "minus") }
                        .buttonStyle(.plain).foregroundStyle(Ink.label)
                    Button { var x = g; x.manualProgress += 1; year.saveGoal(x) } label: { Image(systemName: "plus") }
                        .buttonStyle(.plain)
                }
            }
            .font(.system(size: 11, weight: .bold))
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.05)))
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { editingGoal.wrappedValue = g }
        .contextMenu {
            Button("Edit Goal…") { editingGoal.wrappedValue = g }
            Button("Delete Goal", role: .destructive) { year.deleteGoal(g.id) }
        }
    }

    private func fmt(_ v: Double) -> String { v == v.rounded() ? "\(Int(v))" : String(format: "%.1f", v) }

    // MARK: Numbers

    private func numbersCard(_ y: Int) -> some View {
        let cal = Calendar.current
        let interval = cal.date(from: DateComponents(year: y, month: 1, day: 1)).flatMap { cal.dateInterval(of: .year, for: $0) }
        let hours = interval.map { focus.total(in: $0) } ?? 0
        let chapters = syllabus.subjects.flatMap(\.chapters).filter { c in c.done && (c.doneAt.map { d in interval?.contains(d) ?? false } ?? false) }.count
        let tests = year.data.tests.filter { t in interval?.contains(t.date) ?? false }
        var passDays = 0
        if habits.rules.anyEnabled, let iv = interval {
            var d = iv.start
            while d < min(iv.end, Date()) {
                if habits.isTracked(d) && habits.isPass(d) { passDays += 1 }
                d = cal.date(byAdding: .day, value: 1, to: d) ?? iv.end
            }
        }
        return VStack(alignment: .leading, spacing: 12) {
            label("\(String(y)) IN NUMBERS")
            HStack(spacing: 12) {
                numberTile(FocusLog.hm(hours), "studied")
                numberTile("\(chapters)", "chapters done")
                numberTile("\(tests.count)", "mock tests")
                numberTile(habits.rules.anyEnabled ? "\(passDays)" : "–", "pass days")
            }
        }
        .padding(22)
        .depthCard()
    }

    private func numberTile(_ v: String, _ t: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(v).font(.system(size: 26, weight: .semibold).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.6)
            Text(t).font(.system(size: 11)).foregroundStyle(Ink.label)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.05)))
    }

    // MARK: Milestones

    private var milestonesCard: some View {
        let ms = year.milestones
        let pd = Milestones.passDaysAllTime()
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                label("MILESTONES")
                Spacer()
                Text("\(ms.filter { Milestones.reached($0, passDays: pd) }.count) of \(ms.count)")
                    .font(.system(size: 11).monospacedDigit()).foregroundStyle(Ink.label)
                Button { editingMilestone.wrappedValue = MilestoneDef(title: "", icon: "star.fill", kind: .manual) } label: {
                    Label("Add", systemImage: "plus").font(.system(size: 11, weight: .medium)).foregroundStyle(Ink.label)
                }
                .buttonStyle(.plain)
                .padding(.leading, 8)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 6), spacing: 10) {
                ForEach(ms) { m in
                    let reached = Milestones.reached(m, passDays: pd)
                    let v = Milestones.value(m, passDays: pd)
                    VStack(spacing: 6) {
                        Image(systemName: m.icon)
                            .font(.system(size: 18))
                            .foregroundStyle(reached ? Color.white : Color.white.opacity(0.25))
                            .frame(width: 44, height: 44)
                            .background(Circle().fill(Color.white.opacity(reached ? 0.14 : 0.04)))
                            .overlay(
                                Circle().trim(from: 0, to: m.kind == .manual ? 0 : min(1, v / max(1, m.target)))
                                    .stroke(Color.white.opacity(reached ? 0 : 0.5), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                                    .rotationEffect(.degrees(-90))
                            )
                            .shadow(color: .white.opacity(reached ? 0.3 : 0), radius: 6)
                        Text(m.title).font(.system(size: 11, weight: .semibold)).multilineTextAlignment(.center)
                            .foregroundStyle(reached ? Color.white : Ink.label)
                            .lineLimit(2)
                        Text(m.kind == .manual ? (reached ? "done" : "tap to mark")
                                               : (reached ? "reached" : "\(Int(v)) / \(Int(m.target))"))
                            .font(.system(size: 9).monospacedDigit()).foregroundStyle(Ink.dim)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if m.kind == .manual { var x = m; x.done.toggle(); year.saveMilestone(x) }
                    }
                    .contextMenu {
                        Button("Edit Milestone…") { editingMilestone.wrappedValue = m }
                        Button("Delete Milestone", role: .destructive) { year.deleteMilestone(m.id) }
                    }
                }
            }
            Text("Right-click a milestone to edit or delete it. Add your own with +, e.g. \"Score 95 in Physics\".")
                .font(.system(size: 10)).foregroundStyle(Ink.dim)
        }
        .padding(22)
        .depthCard()
    }
}

// MARK: - Year in pixels

struct YearPixels: View {
    @EnvironmentObject private var year: YearStore
    @EnvironmentObject private var focus: FocusLog
    @EnvironmentObject private var habits: HabitStore
    let year_: Int
    @AppStorage("pixels.view") private var mode = 0 // 0 study, 1 habits, 2 pass

    init(year: Int) { year_ = year }

    var body: some View {
        let cal = Calendar.current
        let months: [Date] = (1...12).compactMap { cal.date(from: DateComponents(year: year_, month: $0, day: 1)) }
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("YEAR IN PIXELS").font(.system(size: 10, weight: .semibold)).kerning(1.4).foregroundStyle(Ink.label)
                Spacer()
                Picker("", selection: $mode) {
                    Text("Study").tag(0); Text("Habits").tag(1); Text("Pass").tag(2)
                }
                .pickerStyle(.segmented).labelsHidden().frame(width: 220)
            }
            HStack(alignment: .top, spacing: 4) {
                VStack(spacing: 3) {
                    Text("").frame(height: 14)
                    ForEach(1...31, id: \.self) { d in
                        Text("\(d)").font(.system(size: 8).monospacedDigit()).foregroundStyle(Ink.dim).frame(height: 12)
                    }
                }
                .frame(width: 16)
                ForEach(months, id: \.self) { m in
                    let days = HabitStore.days(inMonthOf: m)
                    VStack(spacing: 3) {
                        Text(m.formatted(.dateTime.month(.narrow))).font(.system(size: 10, weight: .semibold)).foregroundStyle(Ink.label).frame(height: 14)
                        ForEach(days, id: \.self) { d in
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .fill(color(d))
                                .frame(height: 12)
                                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Color.white, lineWidth: cal.isDateInToday(d) ? 1 : 0))
                                .help(tip(d))
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            legend
        }
        .padding(22)
        .depthCard()
    }

    private func color(_ d: Date) -> Color {
        let future = Calendar.current.startOfDay(for: d) > Calendar.current.startOfDay(for: Date())
        let empty = Color.white.opacity(future ? 0.03 : 0.07)
        switch mode {
        case 0:
            let s = focus.seconds(on: d)
            return s < 60 ? empty : Color.white.opacity(0.2 + 0.8 * min(1, s / (8 * 3600)))
        case 1:
            guard habits.isTracked(d), !habits.scheduled(on: d).isEmpty else { return empty }
            let f = habits.completion(on: d)
            return f == 0 ? Color.white.opacity(0.1) : Color.white.opacity(0.2 + 0.8 * f)
        default:
            guard habits.rules.anyEnabled, habits.isTracked(d) else { return empty }
            return habits.isPass(d) ? tickGreen : missRed.opacity(0.55)
        }
    }

    private func tip(_ d: Date) -> String {
        var parts = [d.formatted(.dateTime.day().month(.abbreviated))]
        if habits.isTracked(d), !habits.scheduled(on: d).isEmpty {
            parts.append("\(habits.doneCount(on: d))/\(habits.scheduled(on: d).count) habits")
        }
        let s = focus.seconds(on: d)
        if s >= 60 { parts.append(FocusLog.hm(s) + " studied") }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private var legend: some View {
        HStack(spacing: 10) {
            switch mode {
            case 0: Text("Brighter = more study (8h+ is full)").font(.system(size: 10)).foregroundStyle(Ink.label)
            case 1: Text("Brighter = more of that day's habits done").font(.system(size: 10)).foregroundStyle(Ink.label)
            default:
                HStack(spacing: 4) { RoundedRectangle(cornerRadius: 2).fill(tickGreen).frame(width: 10, height: 10); Text("Pass").font(.system(size: 10)).foregroundStyle(Ink.label) }
                HStack(spacing: 4) { RoundedRectangle(cornerRadius: 2).fill(missRed.opacity(0.55)).frame(width: 10, height: 10); Text("Not a pass").font(.system(size: 10)).foregroundStyle(Ink.label) }
            }
        }
    }
}

// MARK: - Weekly review

struct WeeklyReviewCard: View {
    @EnvironmentObject private var year: YearStore
    @EnvironmentObject private var focus: FocusLog
    @EnvironmentObject private var habits: HabitStore
    @EnvironmentObject private var syllabus: SyllabusStore
    private let week = State(initialValue: Date())

    var body: some View {
        let cal = Calendar.current
        let start = YearStore.weekStart(week.wrappedValue)
        let days = (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: start) }
        let interval = DateInterval(start: start, duration: 7 * 86400)
        let hours = focus.total(in: interval)
        let best = days.max { focus.seconds(on: $0) < focus.seconds(on: $1) }
        let passDays = habits.rules.anyEnabled ? days.filter { habits.isTracked($0) && habits.isPass($0) }.count : 0
        let chapters = syllabus.subjects.flatMap(\.chapters).filter { c in c.doneAt.map { interval.contains($0) } ?? false }.count
        let tests = year.data.tests.filter { interval.contains($0.date) }.count
        let review = year.review(weekOf: start)
        let isThisWeek = cal.isDate(start, equalTo: Date(), toGranularity: .weekOfYear)

        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("WEEKLY REVIEW").font(.system(size: 10, weight: .semibold)).kerning(1.4).foregroundStyle(Ink.label)
                Spacer()
                Button { shift(-1) } label: { Image(systemName: "chevron.left") }.buttonStyle(.plain).foregroundStyle(Ink.label)
                Text(isThisWeek ? "This week" : "\(start.formatted(.dateTime.day().month(.abbreviated))) – \(days.last!.formatted(.dateTime.day().month(.abbreviated)))")
                    .font(.system(size: 12, weight: .medium)).frame(width: 130)
                Button { shift(1) } label: { Image(systemName: "chevron.right") }.buttonStyle(.plain)
                    .foregroundStyle(isThisWeek ? Ink.dim : Ink.label).disabled(isThisWeek)
            }
            HStack(spacing: 12) {
                stat(FocusLog.hm(hours), "studied")
                stat(habits.rules.anyEnabled ? "\(passDays)/7" : "–", "pass days")
                stat("\(chapters)", "chapters done")
                stat("\(tests)", "mock tests")
                stat(best.map { focus.seconds(on: $0) >= 60 ? $0.formatted(.dateTime.weekday(.abbreviated)) : "–" } ?? "–", "best day")
            }
            HStack(alignment: .top, spacing: 12) {
                box("What went well", review.good) { t in var r = year.review(weekOf: start); r.good = t; year.setReview(r, weekOf: start) }
                box("What to fix next week", review.fix) { t in var r = year.review(weekOf: start); r.fix = t; year.setReview(r, weekOf: start) }
            }
        }
        .padding(22)
        .depthCard()
    }

    private func shift(_ n: Int) {
        if let d = Calendar.current.date(byAdding: .weekOfYear, value: n, to: week.wrappedValue) { week.wrappedValue = d }
    }

    private func stat(_ v: String, _ t: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(v).font(.system(size: 20, weight: .semibold).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.6)
            Text(t).font(.system(size: 10)).foregroundStyle(Ink.label)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.05)))
    }

    private func box(_ title: String, _ text: String, _ save: @escaping (String) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(Ink.label)
            TextField("Write a line or two…", text: Binding(get: { text }, set: save), axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .lineLimit(3...6)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.05)))
    }
}

// MARK: - Goal editor

struct GoalEditor: View {
    @EnvironmentObject private var year: YearStore
    @Environment(\.dismiss) private var dismiss
    private let draft: State<YearGoal>

    init(goal: YearGoal) { draft = State(initialValue: goal) }

    var body: some View {
        let g = draft.projectedValue
        VStack(alignment: .leading, spacing: 14) {
            Text(year.data.goals.contains { $0.id == draft.wrappedValue.id } ? "Edit goal" : "New goal for \(String(draft.wrappedValue.year))")
                .font(.system(size: 18, weight: .semibold))
            TextField("Goal, e.g. Study 500 hours", text: g.title)
                .textFieldStyle(.plain).font(.system(size: 15))
                .padding(10).background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.06)))
            Picker("Progress", selection: g.kind) {
                ForEach(GoalKind.allCases) { k in Text(k.title).tag(k) }
            }
            HStack {
                Text("Target")
                TextField("", value: g.target, format: .number)
                    .textFieldStyle(.roundedBorder).frame(width: 90)
                Text(draft.wrappedValue.kind.unit.trimmingCharacters(in: .whitespaces)).foregroundStyle(.secondary)
                Spacer()
            }
            if draft.wrappedValue.kind == .manual {
                Text("Use + and − on the goal to update your progress, e.g. books read.")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    var x = draft.wrappedValue
                    x.title = x.title.trimmingCharacters(in: .whitespaces)
                    if x.title.isEmpty { x.title = x.kind.title.replacingOccurrences(of: " (automatic)", with: "") }
                    x.target = max(1, x.target)
                    year.saveGoal(x)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 440)
        .preferredColorScheme(.dark)
    }
}

// MARK: - New-year moment

struct NewYearSheet: View {
    @EnvironmentObject private var year: YearStore
    @Environment(\.dismiss) private var dismiss
    let y: Int
    private let vision = State(initialValue: "")
    private let goals = State(initialValue: ["", ""])

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("\(String(y)) starts now.").font(.system(size: 34, weight: .bold, design: .serif))
            Text("A fresh year. Write one line for it and your goals. You can change them any time in the Year tab.")
                .font(.system(size: 13)).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 6) {
                Text("YOUR LINE FOR \(String(y))").font(.system(size: 10, weight: .semibold)).kerning(1.3).foregroundStyle(.secondary)
                TextField("e.g. This is the year I show up every day.", text: vision.projectedValue)
                    .textFieldStyle(.plain).font(.system(size: 18, design: .serif))
                    .padding(12).background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.06)))
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("GOALS (AS MANY AS YOU WANT)").font(.system(size: 10, weight: .semibold)).kerning(1.3).foregroundStyle(.secondary)
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(goals.wrappedValue.indices, id: \.self) { i in
                            TextField(i == 0 ? "e.g. 95% in boards" : (i == 1 ? "e.g. Read 12 books" : "Another goal"),
                                      text: Binding(get: { goals.wrappedValue.indices.contains(i) ? goals.wrappedValue[i] : "" },
                                                    set: { if goals.wrappedValue.indices.contains(i) { goals.wrappedValue[i] = $0 } }))
                                .textFieldStyle(.plain).font(.system(size: 14))
                                .padding(10).background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.06)))
                        }
                    }
                }
                .frame(maxHeight: 240)
                Button { goals.wrappedValue.append("") } label: {
                    Label("Add another goal", systemImage: "plus").font(.system(size: 12))
                }
                .buttonStyle(.plain).foregroundStyle(.secondary)
            }
            HStack {
                Button("Later") { year.markWelcomed(y); dismiss() }
                Spacer()
                Button("Start \(String(y))") {
                    let v = vision.wrappedValue.trimmingCharacters(in: .whitespaces)
                    if !v.isEmpty { year.setVision(y, v) }
                    for g in goals.wrappedValue {
                        let t = g.trimmingCharacters(in: .whitespaces)
                        if !t.isEmpty { year.saveGoal(YearGoal(year: y, title: t, kind: .manual, target: 1)) }
                    }
                    year.markWelcomed(y)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(28)
        .frame(width: 520)
        .preferredColorScheme(.dark)
    }
}

// MARK: - Milestone editor

struct MilestoneEditor: View {
    @EnvironmentObject private var year: YearStore
    @Environment(\.dismiss) private var dismiss
    private let draft: State<MilestoneDef>

    init(milestone: MilestoneDef) { draft = State(initialValue: milestone) }

    private let icons = ["star.fill", "hourglass", "flame.fill", "checkmark.seal.fill", "book.closed.fill", "doc.text.fill",
                         "trophy.fill", "medal.fill", "graduationcap.fill", "brain.head.profile", "bolt.fill", "heart.fill",
                         "figure.run", "dumbbell.fill", "moon.stars.fill", "sun.max.fill", "target", "crown.fill"]

    var body: some View {
        let m = draft.projectedValue
        let isNew = !year.milestones.contains { $0.id == draft.wrappedValue.id }
        VStack(alignment: .leading, spacing: 14) {
            Text(isNew ? "New milestone" : "Edit milestone").font(.system(size: 18, weight: .semibold))
            TextField("Name, e.g. Score 95 in Physics", text: m.title)
                .textFieldStyle(.plain).font(.system(size: 15))
                .padding(10).background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.06)))
            Picker("Counts", selection: m.kind) {
                ForEach(MilestoneKind.allCases) { k in Text(k.title).tag(k) }
            }
            .onChange(of: draft.wrappedValue.kind) { _, k in draft.wrappedValue.icon = k.defaultIcon }
            if draft.wrappedValue.kind != .manual {
                HStack {
                    Text("Reached at")
                    TextField("", value: m.target, format: .number).textFieldStyle(.roundedBorder).frame(width: 90)
                    Spacer()
                }
            } else {
                Text("You'll tap it on the Year page when you've done it.").font(.system(size: 11)).foregroundStyle(.secondary)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(32), spacing: 6), count: 9), spacing: 6) {
                ForEach(icons, id: \.self) { ic in
                    Image(systemName: ic).font(.system(size: 13))
                        .frame(width: 32, height: 32)
                        .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(draft.wrappedValue.icon == ic ? 0.2 : 0.05)))
                        .onTapGesture { draft.wrappedValue.icon = ic }
                }
            }
            HStack {
                if !isNew {
                    Button("Delete", role: .destructive) { year.deleteMilestone(draft.wrappedValue.id); dismiss() }
                }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    var x = draft.wrappedValue
                    x.title = x.title.trimmingCharacters(in: .whitespaces)
                    if x.title.isEmpty { x.title = x.kind == .manual ? "My milestone" : "\(Int(x.target)) \(x.kind.title.lowercased())" }
                    x.target = max(1, x.target)
                    year.saveMilestone(x)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 440)
        .preferredColorScheme(.dark)
    }
}
