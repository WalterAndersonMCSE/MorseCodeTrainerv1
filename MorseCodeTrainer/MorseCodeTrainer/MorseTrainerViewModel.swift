import Foundation
import SwiftUI
import Combine
import AVFoundation

@MainActor
final class MorseTrainerViewModel: ObservableObject {
    private var task: Task<Void, Never>? = nil

    @Published var status: String = "Idle"
    @Published var isPlaying: Bool = false
    @Published var sourceText: String = ""
    @Published var feedback: String = ""

    @Published var toneFrequencies: [Int] = [500, 600, 650, 700, 750, 800]
    @Published var selectedFrequency: Int = 700

    private let sampleRate: Double = 44_100
    private var engine: AVAudioEngine?
    private var sourceNode: AVAudioSourceNode?
    private var isToneOn: Bool = false
    private var phase: Double = 0
    private var interruptionObserver: Any?
    private var routeChangeObserver: Any?

    // Morse code mapping (basic A-Z, 0-9 and space)
    private let morseMap: [Character: String] = [
        "A": ".-",    "B": "-...",  "C": "-.-.",  "D": "-..",   "E": ".",
        "F": "..-.",  "G": "--.",   "H": "....",  "I": "..",    "J": ".---",
        "K": "-.-",   "L": ".-..",  "M": "--",    "N": "-.",    "O": "---",
        "P": ".--.",  "Q": "--.-",  "R": ".-.",   "S": "...",   "T": "-",
        "U": "..-",   "V": "...-",  "W": ".--",   "X": "-..-",  "Y": "-.--",
        "Z": "--..",
        "0": "-----", "1": ".----", "2": "..---", "3": "...--", "4": "....-",
        "5": ".....", "6": "-....", "7": "--...", "8": "---..", "9": "----.",
        " ": " " // space handled as word gap
    ]

    // Unit duration in seconds for given WPM (PARIS standard ~ 1.2 / WPM seconds per unit)
    private func unitDuration(for wpm: Int) -> Double { max(1, wpm) == 0 ? 0.24 : 1.2 / Double(max(1, wpm)) }

    private func setupEngine() throws {
        #if os(iOS)
        do {
            let session = AVAudioSession.sharedInstance()
            // Use .playback so it plays even with Silent switch; remove .mixWithOthers if you want exclusive audio
            try session.setCategory(.playback, mode: .default, options: [])
            try session.setActive(true, options: [])
        } catch {
            print("Audio session error: \(error)")
        }
        #endif

        engine = AVAudioEngine()
        let engine = engine!

        let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
        let twoPi = 2.0 * Double.pi
        phase = 0

        sourceNode = AVAudioSourceNode { [weak self] _, _, frameCount, audioBufferList -> OSStatus in
            guard let self else { return noErr }
            let ablPointer = UnsafeMutableAudioBufferListPointer(audioBufferList)
            let freq = Double(self.selectedFrequency)
            let phaseIncrement = twoPi * freq / self.sampleRate

            for frame in 0..<Int(frameCount) {
                let sample: Float = self.isToneOn ? Float(sin(self.phase)) : 0.0
                self.phase += phaseIncrement
                if self.phase >= twoPi { self.phase -= twoPi }
                for buffer in ablPointer {
                    let ptr = buffer.mData!.assumingMemoryBound(to: Float.self)
                    ptr[frame] = sample
                }
            }
            return noErr
        }

        engine.attach(sourceNode!)
        engine.connect(sourceNode!, to: engine.mainMixerNode, format: format)
        try engine.start()

        #if os(iOS)
        // Observe audio session interruptions
        interruptionObserver = NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] notification in
            guard let self else { return }
            guard let userInfo = notification.userInfo,
                  let typeValue = userInfo[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: typeValue) else { return }
            switch type {
            case .began:
                // Pause tone generation
                self.playTone(on: false)
            case .ended:
                // Reactivate session and restart engine if needed
                do {
                    try AVAudioSession.sharedInstance().setActive(true)
                    if let engine = self.engine, !engine.isRunning {
                        try engine.start()
                    }
                } catch {
                    print("Failed to resume audio after interruption: \(error)")
                }
            @unknown default:
                break
            }
        }

        // Observe route changes (e.g., headphones plugged/unplugged)
        routeChangeObserver = NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] notification in
            guard let self else { return }
            // If engine stopped due to route change, try to restart
            if let engine = self.engine, !engine.isRunning {
                do {
                    try engine.start()
                } catch {
                    print("Failed to restart engine after route change: \(error)")
                }
            }
        }
        #endif
    }

    private func teardownEngine() {
        #if os(iOS)
        if let interruptionObserver { NotificationCenter.default.removeObserver(interruptionObserver) }
        if let routeChangeObserver { NotificationCenter.default.removeObserver(routeChangeObserver) }
        interruptionObserver = nil
        routeChangeObserver = nil
        do {
            try AVAudioSession.sharedInstance().setActive(false, options: [])
        } catch {
            // Non-fatal
        }
        #endif

        engine?.stop()
        if let sourceNode { engine?.detach(sourceNode) }
        sourceNode = nil
        engine = nil
        isToneOn = false
    }

    private func playTone(on: Bool) {
        isToneOn = on
    }

    private func playMorse(_ text: String, wpm: Int) async throws {
        let unit = unitDuration(for: wpm)
        // Element durations
        let dot = unit
        let dash = 3 * unit
        let intra = unit        // between elements within a character
        let letterGap = 3 * unit
        let wordGap = 7 * unit

        let upper = text.uppercased()
        for (i, ch) in upper.enumerated() {
            if Task.isCancelled { break }
            if ch == " " { // word gap
                playTone(on: false)
                try await Task.sleep(nanoseconds: UInt64(wordGap * 1_000_000_000))
                continue
            }
            guard let pattern = morseMap[ch] else {
                // Unknown char: treat as letter gap
                playTone(on: false)
                try await Task.sleep(nanoseconds: UInt64(letterGap * 1_000_000_000))
                continue
            }
            for (j, symbol) in pattern.enumerated() {
                if Task.isCancelled { break }
                switch symbol {
                case ".":
                    playTone(on: true)
                    try await Task.sleep(nanoseconds: UInt64(dot * 1_000_000_000))
                    playTone(on: false)
                case "-":
                    playTone(on: true)
                    try await Task.sleep(nanoseconds: UInt64(dash * 1_000_000_000))
                    playTone(on: false)
                default:
                    break
                }
                // intra-character gap after each element except last
                if j < pattern.count - 1 {
                    try await Task.sleep(nanoseconds: UInt64(intra * 1_000_000_000))
                }
            }
            // letter gap after each character except possibly before a space
            if i < upper.count - 1 {
                try await Task.sleep(nanoseconds: UInt64(letterGap * 1_000_000_000))
            }
        }
    }

    func start(wpm: Int, source: NewsSource) async {
        guard !isPlaying else { return }
        isPlaying = true
        status = "Playing at \(wpm) WPM from \(source.rawValue.capitalized)"
        sourceText = "Fetching…"
        feedback = ""

        // Prepare sample text for the selected source
        let sample: String
        switch source {
        case .arrl: sample = "ARRL bulletin lorem ipsum"
        case .rtty: sample = "RTTY news sample text"
        case .qst:  sample = "QST magazine headline"
        }
        sourceText = sample

        do {
            try setupEngine()
        } catch {
            status = "Audio error"
            isPlaying = false
            return
        }

        // Run playback task so we can cancel from stop()
        task = Task<Void, Never> { [weak self] in
            guard let self else { return }
            do {
                try await self.playMorse(sample, wpm: wpm)
                self.playTone(on: false)
                self.status = "Completed"
            } catch {
                self.playTone(on: false)
                self.status = "Error"
            }
            self.isPlaying = false
            self.teardownEngine()
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        playTone(on: false)
        teardownEngine()
        isPlaying = false
        status = "Stopped"
    }
}

