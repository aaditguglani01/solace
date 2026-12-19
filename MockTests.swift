import SwiftUI
import Charts

struct MockTestsView: View {
    @EnvironmentObject private var year: YearStore
    @EnvironmentObject private var syllabus: SyllabusStore
    private let filter = State<UUID?>(initialValue: nil)
    private let name = State(initialValue: "")
    private let subject = State<UUID?>(initialValue: nil)
    private let date = State(initialValue: Date())
    private let score = State(initialValue: "")
    private let outOf = State(initialValue: "100")

    private func subjectName(_ id: UUID?) -> String {
        guard let id else { return "General" }
        return syllabus.subjects.first { $0.id == id }.map { $0.name.isEmpty ? "Untitled" : $0.name } ?? "General"
    }

    var body: some View {
        let all = year.data.tests
        let shown = all.filter { filter.wrappedValue == nil || $0.subjectID == filter.wrappedValue }
        let avg = shown.isEmpty ? 0 : shown.map(\.percent).reduce(0, +) / Double(shown.count)
        let best = shown.map(\.percent).max() ?? 0
        let latest = shown.last?.percent ?? 0
        let trend: Double = shown.count >= 2 ? shown[shown.count - 1].percent - shown[shown.count - 2].percent : 0

        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .lastTextBaseline) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Mock tests").font(.system(size: 28, weight: .bold))
                        Text(all.isEmpty ? "Log every test to see your trend" : "\(all.count) test\(all.count == 1 ? "" : "s") logged")
                            .font(.system(size: 13)).foregroundStyle(Ink.label)
                    }
                    Spacer()
                    Picker("", selection: filter.projectedValue) {
                        Text("All subjects").tag(UUID?.none)
                        ForEach(syllabus.subjects) { s in Text(s.name.isEmpty ? "Untitled" : s.name).tag(UUID?.some(s.id)) }
                    }
                    .labelsHidden().fixedSize()
                }

                HStack(spacing: 12) {
                    tile("LATEST", shown.isEmpty ? "–" : pct(latest),
                         shown.count >= 2 ? (trend >= 0 ? "▲ \(pct(trend)) vs last" : "▼ \(pct(-trend)) vs last") : " ",
                         trend >= 0 ? tickGreen : missRed)
                    tile("AVERAGE", shown.isEmpty ? "–" : pct(avg), "\(shown.count) tests", Ink.label)
                    tile("BEST", shown.isEmpty ? "–" : pct(best), shown.max { $0.percent < $1.percent }?.name ?? " ", Ink.label)
                }

                if shown.count >= 2 {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("TREND").font(.system(size: 10, weight: .semibold)).kerning(1.4).foregroundStyle(Ink.label)
                        Chart(shown) { t in
                            LineMark(x: .value("Date", t.date), y: .value("%", t.percent))
                                .foregroundStyle(by: .value("Subject", subjectName(t.subjectID)))
                                .interpolationMethod(.catmullRom)
                                .lineStyle(StrokeStyle(lineWidth: 2.5))
                            PointMark(x: .value("Date", t.date), y: .value("%", t.percent))
                                .foregroundStyle(by: .value("Subject", subjectName(t.subjectID)))
                        }
                        .chartYScale(domain: 0...100)
                        .chartYAxis {
                            AxisMarks(values: [0, 25, 50, 75, 100]) { _ in
                                AxisGridLine().foregroundStyle(Color.white.opacity(0.08))
                                AxisValueLabel()
                            }
                        }
                        .frame(height: 200)
                    }
                    .padding(20)
                    .depthCard()
                }

                addCard

                if !shown.isEmpty {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(shown.reversed()) { t in
                            HStack(spacing: 12) {
                                Text(t.date.formatted(.dateTime.day().month(.abbreviated).year()))
                                    .font(.system(size: 12).monospacedDigit()).foregroundStyle(Ink.label).frame(width: 100, alignment: .leading)
                                Text(t.name).font(.system(size: 13, weight: .medium)).lineLimit(1)
                                Text(subjectName(t.subjectID)).font(.system(size: 10, weight: .medium))
                                    .padding(.horizontal, 7).padding(.vertical, 2)
                                    .background(Capsule().fill(Color.white.opacity(0.08)))
                                Spacer()
                                Text("\(fmt(t.score)) / \(fmt(t.outOf))").font(.system(size: 12).monospacedDigit()).foregroundStyle(Ink.label)
                                Text(pct(t.percent)).font(.system(size: 14, weight: .semibold).monospacedDigit()).frame(width: 56, alignment: .trailing)
                            }
                            .padding(.vertical, 9)
                            .overlay(alignment: .top) { Rectangle().fill(Color.white.opacity(0.06)).frame(height: 1) }
                            .contentShape(Rectangle())
                            .contextMenu { Button("Delete Test", role: .destructive) { withAnimation(.snappy) { year.deleteTest(t.id) } } }
                        }
                    }
                    .padding(.horizontal, 20).padding(.vertical, 10)
                    .depthCard()
                }
            }
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24)
            .padding(.vertical, 8)
        }
        .scrollIndicators(.never)
    }

    private var addCard: some View {
        HStack(spacing: 10) {
            TextField("Test name, e.g. Pre-board 1", text: name.projectedValue)
                .textFieldStyle(.plain).font(.system(size: 13))
            Picker("", selection: subject.projectedValue) {
                Text("General").tag(UUID?.none)
                ForEach(syllabus.subjects) { s in Text(s.name.isEmpty ? "Untitled" : s.name).tag(UUID?.some(s.id)) }
            }
            .labelsHidden().fixedSize()
            DatePicker("", selection: date.projectedValue, displayedComponents: .date).datePickerStyle(.field).labelsHidden().fixedSize()
            TextField("Score", text: score.projectedValue).textFieldStyle(.roundedBorder).frame(width: 60)
            Text("/").foregroundStyle(Ink.label)
            TextField("Out of", text: outOf.projectedValue).textFieldStyle(.roundedBorder).frame(width: 60)
            Button("Add", action: add)
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .semibold)).foregroundStyle(.black)
                .padding(.horizontal, 14).padding(.vertical, 5)
                .background(Capsule().fill(Color.white))
                .opacity(canAdd ? 1 : 0.4)
                .disabled(!canAdd)
        }
        .padding(16)
        .depthCard(radius: 16)
    }

    private var canAdd: Bool {
        Double(score.wrappedValue) != nil && (Double(outOf.wrappedValue) ?? 0) > 0
    }

    private func add() {
        guard let s = Double(score.wrappedValue), let o = Double(outOf.wrappedValue), o > 0 else { return }
        let n = name.wrappedValue.trimmingCharacters(in: .whitespaces)
        withAnimation(.snappy) {
            year.addTest(MockTest(name: n.isEmpty ? "Mock test" : n, subjectID: subject.wrappedValue, date: date.wrappedValue, score: s, outOf: o))
        }
        name.wrappedValue = ""
        score.wrappedValue = ""
    }

    private func tile(_ t: String, _ v: String, _ sub: String, _ subColor: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(t).font(.system(size: 9, weight: .semibold)).kerning(1.3).foregroundStyle(Ink.label)
            Text(v).font(.system(size: 30, weight: .semibold).monospacedDigit())
            Text(sub).font(.system(size: 11)).foregroundStyle(subColor).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .depthCard(radius: 16)
    }

    private func pct(_ v: Double) -> String { "\(Int(v.rounded()))%" }
    private func fmt(_ v: Double) -> String { v == v.rounded() ? "\(Int(v))" : String(format: "%.1f", v) }
}
