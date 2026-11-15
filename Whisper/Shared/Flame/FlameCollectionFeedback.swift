import CoreHaptics

/// Lets the collection be felt: the cork comes out, flames drop in, the cork seats.
final class FlameCollectionFeedback {
    private var engine: CHHapticEngine?
    private var hapticPlayer: CHHapticPatternPlayer?

    func play(_ cues: [FlameCollectionCue]) {
        cancel()
        playHaptics(cues)
    }

    func cancel() {
        try? hapticPlayer?.stop(atTime: CHHapticTimeImmediate)
        hapticPlayer = nil
    }

    private func playHaptics(_ cues: [FlameCollectionCue]) {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
        do {
            let engine = try engine ?? makeEngine()
            // The engine shuts itself down when idle, so every run starts it again.
            try engine.start()
            let player = try engine.makePlayer(with: CHHapticPattern(events: cues.flatMap(hapticEvents), parameters: []))
            try player.start(atTime: CHHapticTimeImmediate)
            hapticPlayer = player
        } catch {
            // Feedback is an extra; the collection still runs without it.
        }
    }

    private func makeEngine() throws -> CHHapticEngine {
        let engine = try CHHapticEngine()
        engine.playsHapticsOnly = true
        engine.isAutoShutdownEnabled = true
        self.engine = engine
        return engine
    }

    private func hapticEvents(for cue: FlameCollectionCue) -> [CHHapticEvent] {
        switch cue.kind {
        case .corkPop:
            [tap(at: cue.time, intensity: 0.55, sharpness: 0.7)]
        case let .drop(step, count):
            [tap(at: cue.time, intensity: 0.35 + 0.3 * Self.rise(step, of: count), sharpness: 0.45)]
        case .corkSeat:
            // A firm seat, then the small rebound the cork makes as it settles.
            [tap(at: cue.time, intensity: 1, sharpness: 0.25),
             tap(at: cue.time + 0.11, intensity: 0.35, sharpness: 0.2)]
        }
    }

    private func tap(at time: TimeInterval, intensity: Float, sharpness: Float) -> CHHapticEvent {
        CHHapticEvent(eventType: .hapticTransient,
                      parameters: [CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
                                   CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness)],
                      relativeTime: time)
    }

    private static func rise(_ step: Int, of count: Int) -> Float {
        count > 1 ? Float(step) / Float(count - 1) : 1
    }
}
