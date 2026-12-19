import AppKit
import SwiftUI
import Combine

/// A small black pill beside the MacBook notch. It shows the running timer, the song playing in
/// Apple Music or Spotify, or (when nothing else is going on) the days until your next exam.
/// Hovering widens it into a mini control panel.
@MainActor
final class NotchController {
    static let shared = NotchController()

    private var panel: NotchPanel?
    private let state = NotchState()
    private var cancellables: Set<AnyCancellable> = []
    private var hoverTimer: Timer?
    private var geometry = NotchGeometry.current()
    private var tick = 0

    private var d: UserDefaults { .standard }
    var enabled: Bool { d.object(forKey: "notch.enabled") as? Bool ?? true }
    var musicEnabled: Bool { d.object(forKey: "notch.music") as? Bool ?? true }
    var examEnabled: Bool { d.object(forKey: "notch.exam") as? Bool ?? true }

    static var timerActive: Bool {
        CountdownModel.shared.isActive || PomodoroModel.shared.isActive || StopwatchModel.shared.hasTime
    }

    /// Music shows while playing, and for 10 minutes after pausing.
    static var musicVisible: Bool {
        guard UserDefaults.standard.object(forKey: "notch.music") as? Bool ?? true else { return false }
        let m = AmbientController.shared.music
        guard m.hasTrack else { return false }
        if m.isPlaying { return true }
        return Date().timeIntervalSince(m.pausedSince ?? .distantPast) < 600
    }

    static var nextExam: Exam? {
        guard UserDefaults.standard.object(forKey: "notch.exam") as? Bool ?? true else { return nil }
        return ExamStore.shared.upcoming(Date()).first
    }

    private var shouldShow: Bool {
        enabled && (Self.timerActive || Self.musicVisible || Self.nextExam != nil)
    }

    func start() {
        Publishers.MergeMany(
            CountdownModel.shared.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            PomodoroModel.shared.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            StopwatchModel.shared.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            AmbientController.shared.music.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            ExamStore.shared.objectWillChange.map { _ in () }.eraseToAnyPublisher()
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] in self?.refresh() }
        .store(in: &cancellables)

        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.relayout() }
            .store(in: &cancellables)

        // Some full-screen apps and Spaces put their windows above ours: bring the pill back to the front
        // whenever the active Space or the frontmost app changes.
        let ws = NSWorkspace.shared.notificationCenter
        Publishers.Merge(ws.publisher(for: NSWorkspace.activeSpaceDidChangeNotification),
                         ws.publisher(for: NSWorkspace.didActivateApplicationNotification))
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.bringToFront() }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
            .debounce(for: .milliseconds(200), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &cancellables)

        refresh()
    }

    func refresh() {
        state.expandedHeight = Self.expandedHeight()
        if shouldShow { show() } else { hide() }
    }

    static func expandedHeight() -> CGFloat {
        var h: CGFloat = 40
        if musicVisible { h += 74 }
        if timerActive { h += 76 }
        if !musicVisible && !timerActive && nextExam != nil { h += 46 }
        return min(NotchGeometry.panelHeight, h + 10)
    }

    private func show() {
        if panel == nil {
            let p = NotchPanel()
            let host = FirstMouseHostingView(rootView: NotchView(state: state))
            p.contentView = host
            panel = p
            relayout()
        }
        guard let panel else { return }
        panel.orderFrontRegardless()
        startHoverTracking()
    }

    private func bringToFront() {
        guard let panel, panel.isVisible else { return }
        panel.orderFrontRegardless()
    }

    private func hide() {
        panel?.orderOut(nil)
        stopHoverTracking()
        state.expanded = false
    }

    private func relayout() {
        geometry = NotchGeometry.current()
        state.geometry = geometry
        panel?.setFrame(geometry.panelFrame, display: true)
    }

    // Polling the pointer 5×/s only while the pill is visible: simpler and more reliable than
    // event monitors over the menu bar, and negligible on battery.
    private func startHoverTracking() {
        guard hoverTimer == nil else { return }
        let t = Timer(timeInterval: 0.2, repeats: true) { _ in
            Task { @MainActor in NotchController.shared.checkHover() }
        }
        t.tolerance = 0.05
        RunLoop.main.add(t, forMode: .common)
        hoverTimer = t
    }

    private func stopHoverTracking() {
        hoverTimer?.invalidate()
        hoverTimer = nil
    }

    private func checkHover() {
        // Every ~5 s, re-check whether paused music should disappear.
        tick += 1
        if tick % 25 == 0 { refresh() }

        let p = NSEvent.mouseLocation
        let expandedRect = geometry.expandedFrame(height: state.expandedHeight)
        if !state.expanded, geometry.compactFrame.insetBy(dx: -6, dy: -6).contains(p) {
            setExpanded(true)
        } else if state.expanded, !expandedRect.insetBy(dx: -14, dy: -14).contains(p) {
            setExpanded(false)
        }
    }

    private func setExpanded(_ on: Bool) {
        withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) { state.expanded = on }
        panel?.ignoresMouseEvents = !on
    }
}

@MainActor
final class NotchState: ObservableObject {
    @Published var expanded = false
    @Published var geometry = NotchGeometry.current()
    @Published var expandedHeight: CGFloat = 120
}

struct NotchGeometry {
    var hasNotch: Bool
    var notchWidth: CGFloat
    var barHeight: CGFloat
    var centerX: CGFloat
    var topY: CGFloat

    static let side: CGFloat = 78          // width of each wing next to the notch
    static let expandedWidth: CGFloat = 390
    static let panelHeight: CGFloat = 250  // the transparent window; the black shape inside is smaller

    var compactWidth: CGFloat { hasNotch ? notchWidth + 2 * Self.side : 170 }
    var compactHeight: CGFloat { hasNotch ? barHeight : 28 }
    var expandedWidth: CGFloat { max(Self.expandedWidth, compactWidth + 40) }

    var panelFrame: CGRect {
        CGRect(x: centerX - expandedWidth / 2, y: topY - Self.panelHeight,
               width: expandedWidth, height: Self.panelHeight)
    }
    var compactFrame: CGRect {
        CGRect(x: centerX - compactWidth / 2, y: topY - compactHeight, width: compactWidth, height: compactHeight)
    }
    func expandedFrame(height: CGFloat) -> CGRect {
        CGRect(x: centerX - expandedWidth / 2, y: topY - height, width: expandedWidth, height: height)
    }

    @MainActor
    static func current() -> NotchGeometry {
        let screens = NSScreen.screens
        if let s = screens.first(where: { $0.safeAreaInsets.top > 0 }),
           let left = s.auxiliaryTopLeftArea, let right = s.auxiliaryTopRightArea {
            let notchW = s.frame.width - left.width - right.width
            return NotchGeometry(hasNotch: true, notchWidth: max(0, notchW), barHeight: s.safeAreaInsets.top,
                                 centerX: s.frame.minX + left.width + notchW / 2, topY: s.frame.maxY)
        }
        let s = NSScreen.main ?? screens.first
        let frame = s?.frame ?? .init(x: 0, y: 0, width: 1440, height: 900)
        let visibleTop = s?.visibleFrame.maxY ?? frame.maxY - 24
        return NotchGeometry(hasNotch: false, notchWidth: 0, barHeight: 0, centerX: frame.midX, topY: visibleTop - 6)
    }
}

final class NotchPanel: NSPanel {
    convenience init() {
        self.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        // Above the menu bar and ordinary/full-screen app windows, below system alerts.
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 2)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Lets buttons respond to the first click even though the app isn't active.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

// MARK: - View

struct NotchView: View {
    @ObservedObject var state: NotchState
    @ObservedObject private var countdown = CountdownModel.shared
    @ObservedObject private var pomodoro = PomodoroModel.shared
    @ObservedObject private var stopwatch = StopwatchModel.shared
    @ObservedObject private var music = AmbientController.shared.music

    private enum Source { case pomodoro, countdown, stopwatch }

    private var source: Source? {
        if pomodoro.isActive { return .pomodoro }
        if countdown.isActive { return .countdown }
        if stopwatch.hasTime { return .stopwatch }
        return nil
    }

    private var isRunning: Bool {
        switch source {
        case .pomodoro: return pomodoro.isRunning
        case .countdown: return countdown.isRunning
        case .stopwatch: return stopwatch.isRunning
        case nil: return false
        }
    }

    private var tint: Color {
        switch source {
        case .pomodoro: return pomodoro.phase == .focus ? Color(red: 1, green: 0.42, blue: 0.3) : Color(red: 0.2, green: 0.83, blue: 0.6)
        default: return .white
        }
    }

    private var title: String {
        switch source {
        case .pomodoro: return pomodoro.phase.title
        case .countdown: return "Timer"
        case .stopwatch: return "Stopwatch"
        case nil: return ""
        }
    }

    private func timeText(_ date: Date) -> String {
        switch source {
        case .pomodoro: return TimeFormat.clock(pomodoro.remaining(at: date))
        case .countdown: return TimeFormat.clock(countdown.remaining(at: date))
        case .stopwatch: return TimeFormat.clock(stopwatch.elapsed(at: date).rounded(.down))
        case nil: return ""
        }
    }

    private func progress(_ date: Date) -> Double {
        switch source {
        case .pomodoro: return pomodoro.remaining(at: date) / max(1, pomodoro.phaseLength)
        case .countdown: return countdown.total > 0 ? countdown.remaining(at: date) / countdown.total : 0
        default: return 1
        }
    }

    var body: some View {
        let g = state.geometry
        let expanded = state.expanded
        let width = expanded ? g.expandedWidth : g.compactWidth
        let height = expanded ? state.expandedHeight : g.compactHeight
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: g.hasNotch ? 0 : (expanded ? 22 : 14),
            bottomLeadingRadius: expanded ? 24 : (g.hasNotch ? 10 : 14),
            bottomTrailingRadius: expanded ? 24 : (g.hasNotch ? 10 : 14),
            topTrailingRadius: g.hasNotch ? 0 : (expanded ? 22 : 14),
            style: .continuous)

        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let showMusic = NotchController.musicVisible
            let showTimer = source != nil
            let exam = (!showMusic && !showTimer) ? NotchController.nextExam : nil
            ZStack(alignment: .top) {
                shape.fill(Color.black)
                    .overlay(shape.strokeBorder(Color.white.opacity(g.hasNotch ? 0 : 0.12), lineWidth: 1))
                    .frame(width: width, height: height)

                VStack(spacing: 0) {
                    compactRow(ctx.date, g, showMusic: showMusic, showTimer: showTimer, exam: exam)
                        .frame(width: g.compactWidth, height: g.compactHeight)
                    if expanded {
                        VStack(spacing: 12) {
                            if showMusic { musicRow(ctx.date) }
                            if showTimer { timerRow(ctx.date) }
                            if let exam { examRow(exam, ctx.date) }
                        }
                        .padding(.horizontal, 20)
                        .padding(.top, 10)
                        .padding(.bottom, 14)
                        .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
                    }
                }
                .frame(width: width, height: height, alignment: .top)
                .clipShape(shape)
            }
            .frame(width: g.expandedWidth, height: NotchGeometry.panelHeight, alignment: .top)
        }
        .preferredColorScheme(.dark)
    }

    // MARK: Collapsed

    private func compactRow(_ date: Date, _ g: NotchGeometry, showMusic: Bool, showTimer: Bool, exam: Exam?) -> some View {
        HStack(spacing: 0) {
            Group {
                if showMusic {
                    AlbumThumb(music: music, size: 18)
                } else if showTimer {
                    ZStack {
                        Circle().stroke(Color.white.opacity(0.18), lineWidth: 2)
                        Circle().trim(from: 0, to: max(0.001, progress(date)))
                            .stroke(tint, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                    }
                    .frame(width: 13, height: 13)
                } else if exam != nil {
                    Image(systemName: "graduationcap.fill").font(.system(size: 11)).foregroundStyle(Color.white.opacity(0.85))
                }
            }
            .frame(width: g.hasNotch ? NotchGeometry.side : 40)

            if g.hasNotch { Spacer(minLength: g.notchWidth) } else { Spacer(minLength: 0) }

            Group {
                if showTimer {
                    Text(timeText(date))
                        .font(.system(size: 13, weight: .semibold).monospacedDigit())
                        .foregroundStyle(isRunning ? Color.white : Color(white: 0.55))
                        .lineLimit(1)
                } else if showMusic {
                    EqualizerBars(playing: music.isPlaying)
                } else if let exam {
                    Text("\(ExamStore.daysUntil(exam.date, from: date))d")
                        .font(.system(size: 13, weight: .semibold).monospacedDigit())
                }
            }
            .frame(width: g.hasNotch ? NotchGeometry.side : 110, alignment: g.hasNotch ? .center : .leading)
        }
    }

    // MARK: Expanded rows

    private func musicRow(_ date: Date) -> some View {
        let pos = music.currentPosition(at: date)
        return HStack(spacing: 12) {
            AlbumThumb(music: music, size: 48)
            VStack(alignment: .leading, spacing: 5) {
                Text(music.title ?? "").font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Text((music.artist ?? "") + (music.source.map { " · \($0.title)" } ?? ""))
                    .font(.system(size: 11)).foregroundStyle(Color.white.opacity(0.6)).lineLimit(1)
                if music.duration > 0 {
                    HStack(spacing: 6) {
                        Text(TimeFormat.clock(pos)).font(.system(size: 9).monospacedDigit()).foregroundStyle(Color.white.opacity(0.5))
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.15))
                                Capsule().fill(Color.white).frame(width: geo.size.width * min(1, pos / max(1, music.duration)))
                            }
                        }
                        .frame(height: 3)
                        Text(TimeFormat.clock(music.duration)).font(.system(size: 9).monospacedDigit()).foregroundStyle(Color.white.opacity(0.5))
                    }
                }
            }
            Spacer(minLength: 4)
            HStack(spacing: 4) {
                plain("backward.fill", "Previous") { music.previous() }
                mini(music.isPlaying ? "pause.fill" : "play.fill", "Play / Pause") { music.playPause() }
                plain("forward.fill", "Next") { music.next() }
            }
        }
        .frame(height: 62)
    }

    private func timerRow(_ date: Date) -> some View {
        VStack(spacing: 8) {
            HStack(alignment: .lastTextBaseline) {
                Text(title.uppercased())
                    .font(.system(size: 10, weight: .semibold))
                    .kerning(1.5)
                    .foregroundStyle(tint == .white ? Color(white: 0.55) : tint)
                Spacer()
                Text(timeText(date))
                    .font(.system(size: 28, weight: .regular).monospacedDigit())
                    .foregroundStyle(.white)
            }
            HStack(spacing: 10) {
                mini(isRunning ? "pause.fill" : "play.fill", "Pause / Resume") { toggle() }
                switch source {
                case .countdown:
                    mini(nil, "Add 5 minutes", text: "+5") { countdown.add(300) }
                    mini("arrow.counterclockwise", "Reset") { countdown.reset() }
                case .pomodoro:
                    mini("forward.end.fill", "Skip") { pomodoro.skip() }
                    mini("arrow.counterclockwise", "Reset") { pomodoro.reset() }
                case .stopwatch:
                    if stopwatch.isRunning {
                        mini("flag", "Lap") { stopwatch.lap() }
                    } else {
                        mini("arrow.counterclockwise", "Reset") { stopwatch.reset() }
                    }
                case nil:
                    EmptyView()
                }
                Spacer()
                mini("arrow.up.forward.app", "Open Solace") { WindowOpener.open(tab: .time) }
            }
        }
        .frame(height: 66)
    }

    private func examRow(_ exam: Exam, _ date: Date) -> some View {
        let days = ExamStore.daysUntil(exam.date, from: date)
        return HStack(spacing: 12) {
            Text("\(days)").font(.system(size: 30, weight: .regular).monospacedDigit())
            VStack(alignment: .leading, spacing: 2) {
                Text(days == 1 ? "day until" : "days until").font(.system(size: 10)).foregroundStyle(Color.white.opacity(0.55))
                Text(exam.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
            }
            Spacer()
            mini("arrow.up.forward.app", "Open Solace") {
                UserDefaults.standard.set(TimeMode.exams.rawValue, forKey: "timeMode")
                WindowOpener.open(tab: .time)
            }
        }
        .frame(height: 38)
    }

    private func mini(_ icon: String?, _ help: String, text: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Group {
                if let icon { Image(systemName: icon).font(.system(size: 12, weight: .semibold)) }
                else { Text(text ?? "").font(.system(size: 11, weight: .semibold).monospacedDigit()) }
            }
            .foregroundStyle(.white)
            .frame(width: 32, height: 32)
            .background(Circle().fill(Color.white.opacity(0.1)))
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private func plain(_ icon: String, _ help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.white.opacity(0.85))
                .frame(width: 26, height: 32).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private func toggle() {
        switch source {
        case .pomodoro: pomodoro.toggle()
        case .countdown: countdown.toggle()
        case .stopwatch: stopwatch.toggle()
        case nil: break
        }
    }
}

/// Album cover for Apple Music; a coloured note for Spotify (no cover offline).
struct AlbumThumb: View {
    @ObservedObject var music: MusicMonitor
    let size: CGFloat

    var body: some View {
        Group {
            if let art = music.artwork {
                Image(nsImage: art).resizable().aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    LinearGradient(colors: music.source == .spotify
                                   ? [Color(red: 0.11, green: 0.73, blue: 0.33), Color(red: 0.05, green: 0.4, blue: 0.2)]
                                   : [Color(red: 0.98, green: 0.24, blue: 0.35), Color(red: 0.6, green: 0.1, blue: 0.3)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image(systemName: "music.note").font(.system(size: size * 0.5, weight: .semibold)).foregroundStyle(.white)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
    }
}

/// Four little bars that bounce while music plays.
struct EqualizerBars: View {
    let playing: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 12.0, paused: !playing)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(0..<4, id: \.self) { i in
                    let v = playing ? 0.35 + 0.65 * abs(sin(t * (2.2 + Double(i) * 0.7) + Double(i))) : 0.25
                    Capsule().fill(Color.white).frame(width: 2.5, height: 12 * v)
                }
            }
            .frame(height: 12, alignment: .bottom)
        }
    }
}
