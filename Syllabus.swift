import SwiftUI

struct Chapter: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var done = false
    /// One tick per revision column of the subject (may be shorter than the column count).
    var revisions: [Bool] = []
    /// When it was first marked done, and when you last tested yourself on it (for the revisit queue).
    var doneAt: Date?
    var lastTested: Date?

    func revised(_ i: Int) -> Bool { revisions.indices.contains(i) && revisions[i] }
}

struct Subject: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var revisionNames: [String] = []
    var chapters: [Chapter] = []
    var collapsed = false

    var doneCount: Int { chapters.filter(\.done).count }
    /// Percentage = chapters completed (revisions are tracked separately).
    var progress: Double { chapters.isEmpty ? 0 : Double(doneCount) / Double(chapters.count) }

    func revisionProgress(_ i: Int) -> Double {
        chapters.isEmpty ? 0 : Double(chapters.filter { $0.revised(i) }.count) / Double(chapters.count)
    }
}

@MainActor
final class SyllabusStore: ObservableObject {
    static let shared = SyllabusStore()
    static let maxRevisions = 6

    @Published var subjects: [Subject] {
        didSet { saver.schedule(subjects) }
    }
    private let saver = DebouncedSaver<[Subject]>("syllabus.json")
    func flush() { saver.flush() }

    init() {
        subjects = Storage.load([Subject].self, "syllabus.json") ?? []
    }

    var totalChapters: Int { subjects.reduce(0) { $0 + $1.chapters.count } }
    var totalDone: Int { subjects.reduce(0) { $0 + $1.doneCount } }
    /// Weighted by chapters, so a 30-chapter subject counts more than a 5-chapter one.
    var overall: Double { totalChapters == 0 ? 0 : Double(totalDone) / Double(totalChapters) }

    private func si(_ id: UUID) -> Int? { subjects.firstIndex { $0.id == id } }
    private func ci(_ s: Int, _ id: UUID) -> Int? { subjects[s].chapters.firstIndex { $0.id == id } }

    // Subjects
    func addSubject(_ name: String) {
        let t = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        subjects.append(Subject(name: t))
    }

    func deleteSubject(_ id: UUID) {
        subjects.removeAll { $0.id == id }
        if FocusLog.shared.currentSubjectID == id { FocusLog.shared.currentSubjectID = nil }
    }

    func toggleCollapsed(_ id: UUID) {
        guard let s = si(id) else { return }
        subjects[s].collapsed.toggle()
    }

    func moveSubjects(from source: IndexSet, to destination: Int) {
        subjects.move(fromOffsets: source, toOffset: destination)
    }

    // Chapters
    func addChapter(_ subjectID: UUID, _ name: String) {
        let t = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, let s = si(subjectID) else { return }
        subjects[s].chapters.append(Chapter(name: t))
    }

    /// One chapter per non-empty line.
    func addChapters(_ subjectID: UUID, lines: String) {
        guard let s = si(subjectID) else { return }
        let names = lines.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        subjects[s].chapters += names.map { Chapter(name: $0) }
    }

    func deleteChapter(_ subjectID: UUID, _ chapterID: UUID) {
        guard let s = si(subjectID) else { return }
        subjects[s].chapters.removeAll { $0.id == chapterID }
    }

    func toggleDone(_ subjectID: UUID, _ chapterID: UUID) {
        guard let s = si(subjectID), let c = ci(s, chapterID) else { return }
        subjects[s].chapters[c].done.toggle()
        if subjects[s].chapters[c].done && subjects[s].chapters[c].doneAt == nil { subjects[s].chapters[c].doneAt = Date() }
    }

    func markTested(_ subjectID: UUID, _ chapterID: UUID) {
        guard let s = si(subjectID), let c = ci(s, chapterID) else { return }
        subjects[s].chapters[c].lastTested = Date()
        if !subjects[s].chapters[c].done { subjects[s].chapters[c].done = true; subjects[s].chapters[c].doneAt = Date() }
    }

    struct RevisitItem: Identifiable {
        let subject: Subject
        let chapter: Chapter
        var id: UUID { chapter.id }
        /// Last tested, or when it was finished if never tested.
        var since: Date? { chapter.lastTested ?? chapter.doneAt }
    }

    /// Finished chapters not tested within `days`, oldest first.
    func revisitQueue(days: Int, now: Date = Date()) -> [RevisitItem] {
        let cutoff = now.addingTimeInterval(-Double(days) * 86400)
        var out: [RevisitItem] = []
        for s in subjects {
            for c in s.chapters where c.done {
                let since = c.lastTested ?? c.doneAt
                if since == nil || since! < cutoff { out.append(RevisitItem(subject: s, chapter: c)) }
            }
        }
        return out.sorted { ($0.since ?? .distantPast) < ($1.since ?? .distantPast) }
    }

    /// Untick chapters (and optionally revisions). Subjects, chapters and revision columns stay.
    /// Pass a subject id to reset just that subject, or nil for everything.
    func resetProgress(subject subjectID: UUID? = nil, includeRevisions: Bool) {
        for s in subjects.indices where subjectID == nil || subjects[s].id == subjectID {
            for c in subjects[s].chapters.indices {
                subjects[s].chapters[c].done = false
                if includeRevisions { subjects[s].chapters[c].revisions = [] }
            }
        }
    }

    var hasAnyTicks: Bool {
        subjects.contains { $0.chapters.contains { $0.done || $0.revisions.contains(true) } }
    }

    func toggleRevision(_ subjectID: UUID, _ chapterID: UUID, _ i: Int) {
        guard let s = si(subjectID), let c = ci(s, chapterID) else { return }
        var revs = subjects[s].chapters[c].revisions
        while revs.count <= i { revs.append(false) }
        revs[i].toggle()
        subjects[s].chapters[c].revisions = revs
    }

    // Revision columns
    func addRevision(_ subjectID: UUID) {
        guard let s = si(subjectID), subjects[s].revisionNames.count < Self.maxRevisions else { return }
        subjects[s].revisionNames.append("Revision \(subjects[s].revisionNames.count + 1)")
    }

    func renameRevision(_ subjectID: UUID, _ i: Int, _ name: String) {
        guard let s = si(subjectID), subjects[s].revisionNames.indices.contains(i) else { return }
        let t = name.trimmingCharacters(in: .whitespacesAndNewlines)
        subjects[s].revisionNames[i] = t.isEmpty ? "Revision \(i + 1)" : t
    }

    func removeRevision(_ subjectID: UUID, _ i: Int) {
        guard let s = si(subjectID), subjects[s].revisionNames.indices.contains(i) else { return }
        subjects[s].revisionNames.remove(at: i)
        for c in subjects[s].chapters.indices where subjects[s].chapters[c].revisions.indices.contains(i) {
            subjects[s].chapters[c].revisions.remove(at: i)
        }
    }

    // Bindings for inline editing
    func subjectName(_ id: UUID) -> Binding<String> {
        Binding(
            get: { [weak self] in self?.subjects.first { $0.id == id }?.name ?? "" },
            set: { [weak self] v in
                guard let self, let s = self.si(id) else { return }
                self.subjects[s].name = v
            }
        )
    }

    func chapterName(_ subjectID: UUID, _ chapterID: UUID) -> Binding<String> {
        Binding(
            get: { [weak self] in
                self?.subjects.first { $0.id == subjectID }?.chapters.first { $0.id == chapterID }?.name ?? ""
            },
            set: { [weak self] v in
                guard let self, let s = self.si(subjectID), let c = self.ci(s, chapterID) else { return }
                self.subjects[s].chapters[c].name = v
            }
        )
    }
}

// MARK: - Views

struct ProgressLine: View {
    var progress: Double
    var height: CGFloat = 3

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.1))
                Capsule()
                    .fill(LinearGradient(colors: [Color.white.opacity(0.6), .white], startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(0, min(1, progress)) * geo.size.width)
                    .shadow(color: .white.opacity(progress > 0 ? 0.35 : 0), radius: 4)
            }
        }
        .frame(height: height)
        .animation(.snappy(duration: 0.35), value: progress)
    }
}

struct CheckCircle: View {
    let on: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(on ? AnyShapeStyle(LinearGradient(colors: [.white, Color(white: 0.82)], startPoint: .top, endPoint: .bottom))
                             : AnyShapeStyle(Color.white.opacity(0.04)))
                    .shadow(color: on ? .white.opacity(0.35) : .clear, radius: 4)
                Circle().strokeBorder(on ? Color.clear : Color.white.opacity(0.3), lineWidth: 1.2)
                if on {
                    Image(systemName: "checkmark").font(.system(size: 9, weight: .heavy)).foregroundStyle(.black)
                }
            }
            .frame(width: 18, height: 18)
            .frame(width: 30, height: 28)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private func percent(_ v: Double) -> String { "\(Int((v * 100).rounded()))%" }

struct ChaptersView: View {
    @EnvironmentObject private var store: SyllabusStore
    private let newSubject = State(initialValue: "")
    private let confirmReset = State(initialValue: false)
    private let showPicker = State(initialValue: false)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .lastTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Syllabus").font(.system(size: 28, weight: .bold))
                    Text(store.totalChapters == 0 ? "Add your subjects and chapters"
                         : "\(store.totalDone) of \(store.totalChapters) chapters done")
                        .font(.system(size: 13))
                        .foregroundStyle(Ink.label)
                }
                Spacer()
                if store.totalChapters > 0 {
                    Button { showPicker.wrappedValue = true } label: {
                        Label("Pick for me", systemImage: "dice")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.85))
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(Capsule().fill(Color.white.opacity(0.08)))
                            .overlay(Capsule().strokeBorder(Ink.stroke, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .help("Pick a random chapter to study")
                    .padding(.trailing, 6)
                    .sheet(isPresented: showPicker.projectedValue) { ChapterPicker().environmentObject(store) }
                }
                if store.hasAnyTicks {
                    Button { confirmReset.wrappedValue = true } label: {
                        Label("Reset", systemImage: "arrow.counterclockwise")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Ink.label)
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(Capsule().fill(Ink.surface))
                            .overlay(Capsule().strokeBorder(Ink.stroke, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .help("Mark every chapter as not done")
                    .padding(.trailing, 10)
                }
                BigNumber(text: percent(store.overall), size: 48)
                    .contentTransition(.numericText())
                    .animation(.snappy, value: store.overall)
            }
            .padding(.horizontal, 28)
            .padding(.top, 8)

            ProgressLine(progress: store.overall)
                .padding(.horizontal, 28)
                .padding(.top, 12)
                .confirmationDialog("Reset your whole syllabus?", isPresented: confirmReset.projectedValue, titleVisibility: .visible) {
                    Button("Reset Done Ticks", role: .destructive) {
                        withAnimation(.snappy) { store.resetProgress(includeRevisions: false) }
                    }
                    Button("Reset Done and Revision Ticks", role: .destructive) {
                        withAnimation(.snappy) { store.resetProgress(includeRevisions: true) }
                    }
                } message: {
                    Text("Every chapter will be marked as not done. Your subjects, chapters and revision columns stay. This can't be undone.")
                }

            ScrollView {
                LazyVStack(spacing: 14) {
                    if store.totalDone > 0 { RevisitCard() }
                    ForEach(store.subjects) { subject in
                        SubjectCard(subject: subject)
                    }
                    addSubjectRow
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 18)
            }
            .scrollIndicators(.never)
        }
    }

    private var addSubjectRow: some View {
        HStack(spacing: 10) {
            Image(systemName: "plus.circle")
                .font(.system(size: 18, weight: .light))
                .foregroundStyle(Ink.label)
            TextField(store.subjects.isEmpty ? "Add your first subject, e.g. Physics" : "Add subject",
                      text: newSubject.projectedValue)
                .textFieldStyle(.plain)
                .font(.system(size: 15))
                .onSubmit {
                    withAnimation(.snappy) { store.addSubject(newSubject.wrappedValue) }
                    newSubject.wrappedValue = ""
                }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Ink.stroke, style: StrokeStyle(lineWidth: 1, dash: [4, 4])))
    }
}

struct SubjectCard: View {
    let subject: Subject
    @EnvironmentObject private var store: SyllabusStore

    private let newChapter = State(initialValue: "")
    private let showPaste = State(initialValue: false)
    private let pasteText = State(initialValue: "")
    private let renamingRevision = State<Int?>(initialValue: nil)
    private let revisionName = State(initialValue: "")
    private let confirmDelete = State(initialValue: false)
    private let confirmSubjectReset = State(initialValue: false)

    private let col: CGFloat = 64

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            ProgressLine(progress: subject.progress, height: 2)
            if !subject.collapsed {
                table
                if !subject.revisionNames.isEmpty && !subject.chapters.isEmpty {
                    Text(subject.revisionNames.indices.map { "\(subject.revisionNames[$0]) \(percent(subject.revisionProgress($0)))" }
                        .joined(separator: "   ·   "))
                        .font(.system(size: 11))
                        .foregroundStyle(Ink.label)
                }
            }
        }
        .padding(20)
        .depthCard(radius: 18)
        .sheet(isPresented: showPaste.projectedValue) { pasteSheet }
        .alert("Rename column", isPresented: Binding(get: { renamingRevision.wrappedValue != nil },
                                                     set: { if !$0 { renamingRevision.wrappedValue = nil } })) {
            TextField("Name", text: revisionName.projectedValue)
            Button("Save") {
                if let i = renamingRevision.wrappedValue { store.renameRevision(subject.id, i, revisionName.wrappedValue) }
                renamingRevision.wrappedValue = nil
            }
            Button("Cancel", role: .cancel) { renamingRevision.wrappedValue = nil }
        }
        .confirmationDialog("Reset \(subject.name.isEmpty ? "this subject" : subject.name)?",
                            isPresented: confirmSubjectReset.projectedValue, titleVisibility: .visible) {
            Button("Reset Done Ticks", role: .destructive) {
                withAnimation(.snappy) { store.resetProgress(subject: subject.id, includeRevisions: false) }
            }
            Button("Reset Done and Revision Ticks", role: .destructive) {
                withAnimation(.snappy) { store.resetProgress(subject: subject.id, includeRevisions: true) }
            }
        } message: {
            Text("Every chapter in this subject will be marked as not done. This can't be undone.")
        }
        .confirmationDialog("Delete \(subject.name.isEmpty ? "this subject" : subject.name)?",
                            isPresented: confirmDelete.projectedValue, titleVisibility: .visible) {
            Button("Delete Subject", role: .destructive) { withAnimation(.snappy) { store.deleteSubject(subject.id) } }
        } message: {
            Text("Its chapters and ticks will be removed.")
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Button { withAnimation(.snappy) { store.toggleCollapsed(subject.id) } } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Ink.label)
                    .rotationEffect(.degrees(subject.collapsed ? 0 : 90))
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            TextField("Subject", text: store.subjectName(subject.id))
                .textFieldStyle(.plain)
                .font(.system(size: 17, weight: .semibold))

            Text("\(subject.doneCount)/\(subject.chapters.count)")
                .font(.system(size: 12).monospacedDigit())
                .foregroundStyle(Ink.label)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(Capsule().fill(Color.white.opacity(0.07)))
            Text(percent(subject.progress))
                .font(.system(size: 17, weight: .semibold).monospacedDigit())
                .foregroundStyle(subject.progress >= 1 ? Color.white : Color.white.opacity(0.8))
                .contentTransition(.numericText())

            Menu {
                Button("Add Revision Column") { withAnimation(.snappy) { store.addRevision(subject.id) } }
                    .disabled(subject.revisionNames.count >= SyllabusStore.maxRevisions)
                Button("Paste Chapters…") { pasteText.wrappedValue = ""; showPaste.wrappedValue = true }
                Divider()
                Button("Reset Progress…") { confirmSubjectReset.wrappedValue = true }
                Button("Delete Subject…", role: .destructive) { confirmDelete.wrappedValue = true }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Ink.label)
                    .frame(width: 26, height: 22)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
    }

    private var table: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Text("CHAPTER").frame(maxWidth: .infinity, alignment: .leading)
                Text("DONE").frame(width: col)
                ForEach(subject.revisionNames.indices, id: \.self) { i in
                    Menu {
                        Button("Rename…") {
                            revisionName.wrappedValue = subject.revisionNames[i]
                            renamingRevision.wrappedValue = i
                        }
                        Button("Remove Column", role: .destructive) { withAnimation(.snappy) { store.removeRevision(subject.id, i) } }
                    } label: {
                        Text(shortName(subject.revisionNames[i], i))
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .frame(width: col)
                    .help(subject.revisionNames[i])
                }
                Button { withAnimation(.snappy) { store.addRevision(subject.id) } } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 10, weight: .bold))
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(Color.white.opacity(0.07)))
                }
                .buttonStyle(.plain)
                .help("Add a revision column")
                .disabled(subject.revisionNames.count >= SyllabusStore.maxRevisions)
                .frame(width: 34)
            }
            .font(.system(size: 10, weight: .semibold))
            .kerning(1.2)
            .foregroundStyle(Ink.label)
            .padding(.bottom, 6)

            ForEach(subject.chapters) { chapter in
                ChapterRow(subject: subject, chapter: chapter, col: col)
            }

            HStack(spacing: 8) {
                Image(systemName: "plus").font(.system(size: 11, weight: .semibold)).foregroundStyle(Ink.label)
                TextField("Add chapter", text: newChapter.projectedValue)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .onSubmit {
                        withAnimation(.snappy) { store.addChapter(subject.id, newChapter.wrappedValue) }
                        newChapter.wrappedValue = ""
                    }
                Button("Paste list") { pasteText.wrappedValue = ""; showPaste.wrappedValue = true }
                    .buttonStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundStyle(Ink.label)
            }
            .padding(.top, 10)
        }
    }

    /// "Revision 1" → "REV 1" so columns stay narrow; custom names are shown as typed.
    private func shortName(_ name: String, _ i: Int) -> String {
        name.lowercased().hasPrefix("revision ") ? "REV \(name.dropFirst(9))" : name.uppercased()
    }

    private var pasteSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Paste chapters").font(.system(size: 17, weight: .semibold))
            Text("One chapter per line. They'll be added to \(subject.name.isEmpty ? "this subject" : subject.name).")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            TextEditor(text: pasteText.projectedValue)
                .font(.system(size: 13))
                .frame(width: 380, height: 220)
                .scrollContentBackground(.hidden)
                .padding(6)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.06)))
            HStack {
                Spacer()
                Button("Cancel") { showPaste.wrappedValue = false }
                    .keyboardShortcut(.cancelAction)
                Button("Add Chapters") {
                    store.addChapters(subject.id, lines: pasteText.wrappedValue)
                    showPaste.wrappedValue = false
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .preferredColorScheme(.dark)
    }
}

struct ChapterRow: View {
    let subject: Subject
    let chapter: Chapter
    let col: CGFloat
    @EnvironmentObject private var store: SyllabusStore
    private let hovering = State(initialValue: false)

    var body: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
            HStack(spacing: 0) {
                TextField("Chapter", text: store.chapterName(subject.id, chapter.id))
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .foregroundStyle(chapter.done ? Color.white.opacity(0.55) : Color.white)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let t = chapter.lastTested {
                    Text("tested \(ago(t))")
                        .font(.system(size: 10))
                        .foregroundStyle(Ink.label)
                        .padding(.trailing, 8)
                        .help("Last tested \(t.formatted(date: .abbreviated, time: .omitted))")
                }
                CheckCircle(on: chapter.done) { withAnimation(.snappy) { store.toggleDone(subject.id, chapter.id) } }
                    .frame(width: col)
                ForEach(subject.revisionNames.indices, id: \.self) { i in
                    CheckCircle(on: chapter.revised(i)) { withAnimation(.snappy) { store.toggleRevision(subject.id, chapter.id, i) } }
                        .frame(width: col)
                }
                Button { withAnimation(.snappy) { store.deleteChapter(subject.id, chapter.id) } } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Ink.label)
                        .frame(width: 18, height: 18)
                }
                .buttonStyle(.plain)
                .opacity(hovering.wrappedValue ? 1 : 0)
                .frame(width: 34)
                .help("Delete chapter")
            }
            .padding(.vertical, 4)
            .padding(.horizontal, 6)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(hovering.wrappedValue ? 0.05 : 0)))
        }
        .contentShape(Rectangle())
        .onHover { hovering.wrappedValue = $0 }
        .contextMenu {
            Button("Mark Tested Today") { store.markTested(subject.id, chapter.id) }
            Divider()
            Button("Delete Chapter", role: .destructive) { store.deleteChapter(subject.id, chapter.id) }
        }
    }
}


func ago(_ d: Date, now: Date = Date()) -> String {
    let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: d), to: Calendar.current.startOfDay(for: now)).day ?? 0
    switch days {
    case ..<1: return "today"
    case 1: return "yesterday"
    default: return "\(days)d ago"
    }
}

// MARK: - Syllabus tab (chapters + mock tests)

enum SyllabusMode: String, CaseIterable, Identifiable {
    case chapters = "Chapters", tests = "Mock tests"
    var id: Self { self }
}

struct SyllabusView: View {
    @AppStorage("syllabusMode") private var mode: SyllabusMode = .chapters

    var body: some View {
        VStack(spacing: 0) {
            TextSwitcher(items: SyllabusMode.allCases, selection: $mode) { $0.rawValue }
                .padding(.top, 8)
            switch mode {
            case .chapters: ChaptersView()
            case .tests: MockTestsView()
            }
        }
    }
}

// MARK: - Revisit queue

struct RevisitCard: View {
    @EnvironmentObject private var store: SyllabusStore
    @AppStorage("revisit.days") private var days = 7
    @AppStorage("revisit.collapsed") private var collapsed = false

    var body: some View {
        let queue = store.revisitQueue(days: days)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Button { withAnimation(.snappy) { collapsed.toggle() } } label: {
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(Ink.label)
                        .rotationEffect(.degrees(collapsed ? 0 : 90)).frame(width: 18, height: 18).contentShape(Rectangle())
                }.buttonStyle(.plain)
                Image(systemName: "arrow.triangle.2.circlepath").foregroundStyle(Color.white.opacity(0.8))
                Text("Revisit").font(.system(size: 17, weight: .semibold))
                Text("\(queue.count)").font(.system(size: 12, weight: .semibold).monospacedDigit())
                    .padding(.horizontal, 8).padding(.vertical, 2)
                    .background(Capsule().fill(Color.white.opacity(queue.isEmpty ? 0.07 : 0.18)))
                Spacer()
                Menu {
                    ForEach([3, 5, 7, 10, 14, 21, 30], id: \.self) { n in Button("Every \(n) days") { days = n } }
                } label: {
                    Text("not tested in \(days) days").font(.system(size: 11)).foregroundStyle(Ink.label)
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            }
            if !collapsed {
                if queue.isEmpty {
                    Text("You're up to date. Chapters you've finished come back here when you haven't tested yourself on them for \(days) days.")
                        .font(.system(size: 12)).foregroundStyle(Ink.label)
                } else {
                    Text("Done doesn't mean remembered. Test yourself on these, then tap Tested.")
                        .font(.system(size: 11)).foregroundStyle(Ink.label)
                    ForEach(queue.prefix(6)) { item in
                        HStack(spacing: 10) {
                            Text(item.chapter.name).font(.system(size: 13)).lineLimit(1)
                            Text(item.subject.name).font(.system(size: 10, weight: .medium))
                                .padding(.horizontal, 7).padding(.vertical, 2)
                                .background(Capsule().fill(Color.white.opacity(0.08)))
                            Spacer()
                            Text(item.chapter.lastTested == nil ? "never tested" : "tested \(ago(item.chapter.lastTested!))")
                                .font(.system(size: 11)).foregroundStyle(Ink.label)
                            Button { withAnimation(.snappy) { store.markTested(item.subject.id, item.chapter.id) } } label: {
                                Label("Tested", systemImage: "checkmark")
                                    .font(.system(size: 11, weight: .semibold)).foregroundStyle(.black)
                                    .padding(.horizontal, 9).padding(.vertical, 3)
                                    .background(Capsule().fill(Color.white))
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.vertical, 2)
                    }
                    if queue.count > 6 {
                        Text("+\(queue.count - 6) more").font(.system(size: 11)).foregroundStyle(Ink.label)
                    }
                }
            }
        }
        .padding(20)
        .depthCard(radius: 18)
    }
}

// MARK: - Random chapter picker

struct ChapterPicker: View {
    @EnvironmentObject private var store: SyllabusStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage("revisit.days") private var revisitDays = 7

    private let subjectFilter = State<UUID?>(initialValue: nil)
    private let mode = State(initialValue: 0) // 0 not done, 1 due for revisit, 2 any
    private let pick = State<(UUID, UUID)?>(initialValue: nil)
    private let rolling = State(initialValue: false)

    private func pool() -> [(Subject, Chapter)] {
        var out: [(Subject, Chapter)] = []
        if mode.wrappedValue == 1 {
            for i in store.revisitQueue(days: revisitDays) where subjectFilter.wrappedValue == nil || i.subject.id == subjectFilter.wrappedValue {
                out.append((i.subject, i.chapter))
            }
            return out
        }
        for s in store.subjects where subjectFilter.wrappedValue == nil || s.id == subjectFilter.wrappedValue {
            for c in s.chapters where mode.wrappedValue == 2 || !c.done { out.append((s, c)) }
        }
        return out
    }

    private var current: (Subject, Chapter)? {
        guard let p = pick.wrappedValue,
              let s = store.subjects.first(where: { $0.id == p.0 }),
              let c = s.chapters.first(where: { $0.id == p.1 }) else { return nil }
        return (s, c)
    }

    var body: some View {
        let count = pool().count
        VStack(spacing: 18) {
            HStack {
                Text("Pick for me").font(.system(size: 18, weight: .semibold))
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark").foregroundStyle(Ink.label) }
                    .buttonStyle(.plain).keyboardShortcut(.cancelAction)
            }

            Picker("", selection: mode.projectedValue) {
                Text("Not done").tag(0)
                Text("Due to revisit").tag(1)
                Text("Any chapter").tag(2)
            }
            .pickerStyle(.segmented).labelsHidden()

            Picker("Subject", selection: subjectFilter.projectedValue) {
                Text("All subjects").tag(UUID?.none)
                ForEach(store.subjects) { s in Text(s.name.isEmpty ? "Untitled" : s.name).tag(UUID?.some(s.id)) }
            }

            VStack(spacing: 8) {
                if case let (s, c)? = current {
                    Text(c.name)
                        .font(.system(size: 26, weight: .semibold))
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                        .opacity(rolling.wrappedValue ? 0.6 : 1)
                    Text(s.name).font(.system(size: 13)).foregroundStyle(Ink.label)
                } else {
                    Image(systemName: "dice").font(.system(size: 34, weight: .light)).foregroundStyle(Ink.label)
                    Text(count == 0 ? "Nothing to pick from here." : "\(count) chapters to choose from")
                        .font(.system(size: 13)).foregroundStyle(Ink.label)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 130)
            .padding(16)
            .depthCard(radius: 16)

            HStack(spacing: 10) {
                Button(current == nil ? "Pick" : "Pick again") { roll() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(count == 0 || rolling.wrappedValue)
                Spacer()
                if case let (s, c)? = current, !rolling.wrappedValue {
                    Button("Add to today") {
                        PlannerStore.shared.add("\(c.name) (\(s.name))", on: Date(), time: nil, minutes: nil, subject: s.id, repeatDays: [])
                        dismiss()
                    }
                    if mode.wrappedValue == 1 {
                        Button("Tested") { store.markTested(s.id, c.id); pick.wrappedValue = nil }
                    }
                    Button("Start studying") {
                        FocusLog.shared.currentSubjectID = s.id
                        UserDefaults.standard.set(TimeMode.timer.rawValue, forKey: "timeMode")
                        dismiss()
                        WindowOpener.open(tab: .time)
                    }
                }
            }
        }
        .padding(22)
        .frame(width: 460)
        .preferredColorScheme(.dark)
        .onChange(of: mode.wrappedValue) { _, _ in pick.wrappedValue = nil }
        .onChange(of: subjectFilter.wrappedValue) { _, _ in pick.wrappedValue = nil }
    }

    /// Flicks through a few random chapters, then lands on one.
    private func roll() {
        let options = pool()
        guard !options.isEmpty else { return }
        rolling.wrappedValue = true
        Task { @MainActor in
            let steps = min(12, max(4, options.count * 2))
            for i in 0..<steps {
                let o = options.randomElement()!
                pick.wrappedValue = (o.0.id, o.1.id)
                try? await Task.sleep(nanoseconds: UInt64(50_000_000 + i * 12_000_000))
            }
            let final = options.randomElement()!
            withAnimation(.snappy) { pick.wrappedValue = (final.0.id, final.1.id) }
            rolling.wrappedValue = false
        }
    }
}
