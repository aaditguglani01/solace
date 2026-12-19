import SwiftUI
import AVFoundation

// MARK: - Noise (generated on the fly, no audio files)

enum NoiseKind: String, CaseIterable, Identifiable {
    case off, brown, pink, white
    var id: Self { self }
    var title: String { self == .off ? "Off" : rawValue.capitalized }
}

final class NoisePlayer {
    static let shared = NoisePlayer()

    private let engine = AVAudioEngine()
    private var node: AVAudioSourceNode?
    private(set) var kind: NoiseKind = .off

    var volume: Float {
        get { engine.mainMixerNode.outputVolume }
        set { engine.mainMixerNode.outputVolume = newValue }
    }

    func play(_ k: NoiseKind) {
        stop()
        kind = k
        guard k != .off else { return }
        var brown: Float = 0
        var b0: Float = 0, b1: Float = 0, b2: Float = 0, b3: Float = 0, b4: Float = 0, b5: Float = 0, b6: Float = 0
        let n = AVAudioSourceNode { _, _, frameCount, audioBufferList -> OSStatus in
            let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
            for frame in 0..<Int(frameCount) {
                let white = Float.random(in: -1...1)
                var v: Float
                switch k {
                case .brown:
                    brown = (brown + 0.02 * white) / 1.02
                    v = brown * 3.5
                case .pink:
                    b0 = 0.99886 * b0 + white * 0.0555179
                    b1 = 0.99332 * b1 + white * 0.0750759
                    b2 = 0.96900 * b2 + white * 0.1538520
                    b3 = 0.86650 * b3 + white * 0.3104856
                    b4 = 0.55000 * b4 + white * 0.5329522
                    b5 = -0.7616 * b5 - white * 0.0168980
                    v = (b0 + b1 + b2 + b3 + b4 + b5 + b6 + white * 0.5362) * 0.11
                    b6 = white * 0.115926
                default:
                    v = white * 0.25
                }
                for buffer in abl {
                    let ptr = buffer.mData!.assumingMemoryBound(to: Float.self)
                    ptr[frame] = v * 0.6
                }
            }
            return noErr
        }
        let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)
        engine.attach(n)
        engine.connect(n, to: engine.mainMixerNode, format: format)
        node = n
        do { try engine.start() } catch { stop() }
    }

    func stop() {
        engine.stop()
        if let node { engine.detach(node) }
        node = nil
        kind = .off
    }
}

// MARK: - Focus mode

/// Full-screen, distraction-free view of the running timer (or the clock), with optional noise.
struct FocusOverlay: View {
    @ObservedObject private var countdown = CountdownModel.shared
    @ObservedObject private var pomodoro = PomodoroModel.shared
    @ObservedObject private var stopwatch = StopwatchModel.shared
    @AppStorage("focus.active") private var active = false
    @AppStorage("focus.noise") private var noise: NoiseKind = .off
    @AppStorage("focus.volume") private var volume = 0.5
    private let showControls = State(initialValue: true)

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let cur = current(ctx.date)
            let label = cur.0, text = cur.1, running = cur.2
            GeometryReader { geo in
                let size = min(geo.size.width / 4.2, 260)
                VStack(spacing: 18) {
                    Spacer()
                    Text(label.uppercased()).font(.system(size: 13, weight: .semibold)).kerning(3).foregroundStyle(Ink.label)
                    BigNumber(text: text, size: size, color: running ? .white : Color.white.opacity(0.55))
                        .lineLimit(1)
                        .minimumScaleFactor(0.4)
                    Spacer()
                    controls(running: running)
                        .opacity(showControls.wrappedValue ? 1 : 0.0)
                        .padding(.bottom, 40)
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
        }
        .background(ThemeBackground())
        .contentShape(Rectangle())
        .onHover { showControls.wrappedValue = $0 }
        .onAppear {
            NoisePlayer.shared.volume = Float(volume)
            if noise != .off { NoisePlayer.shared.play(noise) }
        }
        .onDisappear { NoisePlayer.shared.stop() }
    }

    private func controls(running: Bool) -> some View {
        HStack(spacing: 16) {
            CircleButton(icon: running ? "pause.fill" : "play.fill", primary: true, diameter: 56, help: "Pause / Resume (Space)") { toggle() }
            HStack(spacing: 8) {
                Image(systemName: "waveform").foregroundStyle(Ink.label)
                Picker("", selection: $noise) {
                    ForEach(NoiseKind.allCases) { k in Text(k.title).tag(k) }
                }
                .pickerStyle(.segmented).labelsHidden().frame(width: 230)
                .onChange(of: noise) { _, k in NoisePlayer.shared.play(k) }
                Slider(value: $volume, in: 0...1).frame(width: 90).controlSize(.small)
                    .onChange(of: volume) { _, v in NoisePlayer.shared.volume = Float(v) }
                    .disabled(noise == .off)
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(Capsule().fill(Color.white.opacity(0.07)))
            CircleButton(icon: "arrow.down.right.and.arrow.up.left", help: "Leave focus mode (Esc)") { exit() }
        }
    }

    private func current(_ date: Date) -> (String, String, Bool) {
        if pomodoro.isActive {
            return (pomodoro.phase.title, TimeFormat.clock(pomodoro.remaining(at: date)), pomodoro.isRunning)
        }
        if countdown.isActive {
            return ("Focus", TimeFormat.clock(countdown.remaining(at: date)), countdown.isRunning)
        }
        if stopwatch.hasTime {
            return ("Stopwatch", TimeFormat.clock(stopwatch.elapsed(at: date).rounded(.down)), stopwatch.isRunning)
        }
        let clock = date.formatted(.dateTime.hour(.defaultDigits(amPM: .omitted)).minute(.twoDigits))
        return (date.formatted(.dateTime.weekday(.wide)), clock, true)
    }

    private func toggle() {
        if pomodoro.isActive { pomodoro.toggle() }
        else if countdown.isActive { countdown.toggle() }
        else if stopwatch.hasTime { stopwatch.toggle() }
        else { countdown.start() }
    }

    private func exit() { Focus.end() }
}

@MainActor
enum Focus {
    private static var enteredFullScreen = false

    static func begin() {
        UserDefaults.standard.set(true, forKey: "focus.active")
        WindowOpener.open()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            if let w = mainWindow, !w.styleMask.contains(.fullScreen) {
                w.toggleFullScreen(nil)
                enteredFullScreen = true
            }
        }
    }

    static func end() {
        UserDefaults.standard.set(false, forKey: "focus.active")
        NoisePlayer.shared.stop()
        if enteredFullScreen, let w = mainWindow, w.styleMask.contains(.fullScreen) { w.toggleFullScreen(nil) }
        enteredFullScreen = false
    }

    private static var mainWindow: NSWindow? {
        NSApp.windows.first { !($0 is NSPanel) && $0.isVisible && ($0.identifier?.rawValue == "main" || $0.title == "Solace") }
    }
}
