import CoreHaptics
import SwiftUI

/// Everything the home screen needs to seal one day, captured when the diary is saved.
struct DayJarSealingRequest: Identifiable, Equatable {
    let id = UUID()
    let day: JournalDay
    /// Flames going in now, in recorded order. Their moments are already saved in the diary.
    let records: [WhisperRecord]
    /// Flames already in this day's jar, when the day was sealed before.
    let existing: [DayJarFlame]
    let label: DayJarLabel

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }

    /// After a diary is saved: the field's flames that the diary gathered go in now; the day's other
    /// gathered moments are already in the jar and stay as they are. Nil when nothing new goes in.
    static func make(journal: DailyJournal, day: JournalDay, field: [WhisperRecord], recordStore: RecordStore) -> Self? {
        let collected = Set(journal.sourceRecordIDs)
        let going = field.filter { collected.contains($0.id) }
        guard !going.isEmpty else { return nil }
        let goingIDs = Set(going.map(\.id))
        let existing = journal.sourceRecordIDs
            .filter { !goingIDs.contains($0) }
            .compactMap { recordStore.record(withID: $0).map { DayJarFlame(record: $0) } }
            .sorted { $0.createdAt < $1.createdAt }
        return Self(day: day, records: going, existing: existing,
                    label: DayJarLabel(date: DayJarText.labelDate(day),
                                       line: DayJar.line(title: journal.title, body: journal.body, limit: 12)))
    }
}

/// The slow sealing on the home screen: the jar rises and opens, flames hop in one at a time
/// and settle afloat, the cork closes, the label goes on, and the jar flies to the shelf button.
/// Tapping anywhere jumps to the end. With Reduce Motion only the closed jar fades in.
struct DayJarSealingView: View {
    let request: DayJarSealingRequest
    /// Where each flame stood on the field, in the home screen's coordinate space.
    let origins: [UUID: CGPoint]
    /// The area the flames walk in; the jar stands at its bottom centre.
    let field: CGRect
    /// The shelf button the jar flies into.
    let shelfTarget: CGPoint
    let reduceMotion: Bool
    /// Previews and screenshots: draw this moment of the sealing and stay there.
    var frozenElapsed: TimeInterval? = nil
    let onFinish: () -> Void

    @State private var startedAt = Date.now
    @State private var feedback = DayJarFeedback()
    @State private var isFinished = false
    @AccessibilityFocusState private var isSkipFocused: Bool

    static let jarWidth: CGFloat = 104
    /// The glow around the shelf button after the jar lands.
    static let arrivalGlow: TimeInterval = 0.6
    static let reducedHold: TimeInterval = 1.9

    private var sealing: DayJarSealing { DayJarSealing(count: request.records.count) }
    private var newFlames: [DayJarFlame] { request.records.map { DayJarFlame(record: $0) } }
    private var allFlames: [DayJarFlame] { request.existing + newFlames }
    private var jarHeight: CGFloat { Self.jarWidth * WhisperJarDesign.heightToWidth }
    private var jarCenter: CGPoint { CGPoint(x: field.midX, y: field.maxY - 18 - jarHeight / 2) }
    private var jarOrigin: CGPoint { CGPoint(x: jarCenter.x - Self.jarWidth / 2, y: jarCenter.y - jarHeight / 2) }
    private var mouth: CGPoint {
        CGPoint(x: jarOrigin.x + WhisperJarDesign.mouth.x / WhisperJarDesign.size.width * Self.jarWidth,
                y: jarOrigin.y + WhisperJarDesign.mouth.y / WhisperJarDesign.size.width * Self.jarWidth)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            // Catches the tap that skips to the end.
            Color.clear.contentShape(Rectangle())
                .onTapGesture { finish() }
            if reduceMotion { reduced } else { animated }
            skipButton
        }
        .ignoresSafeArea()
        .task {
            startedAt = .now
            guard frozenElapsed == nil else { return }
            if reduceMotion {
                try? await Task.sleep(for: .seconds(Self.reducedHold))
            } else {
                feedback.play(sealing)
                try? await Task.sleep(for: .seconds(sealing.duration + Self.arrivalGlow))
            }
            finish()
        }
        .onDisappear { feedback.cancel() }
    }

    // MARK: The full sealing

    private var animated: some View {
        TimelineView(.animation(minimumInterval: nil, paused: frozenElapsed != nil)) { timeline in
            let elapsed = frozenElapsed ?? timeline.date.timeIntervalSince(startedAt)
            ZStack(alignment: .topLeading) {
                stageCaption(elapsed: elapsed)
                skipHint(elapsed: elapsed)
                waitingFlames(elapsed: elapsed)
                jarGroup(elapsed: elapsed)
                arrivalGlow(elapsed: elapsed)
            }
        }
        .allowsHitTesting(false)
    }

    /// A quiet line at the top for each stage; it fades out as the jar flies.
    private func stageCaption(elapsed: TimeInterval) -> some View {
        let text: String = if elapsed < sealing.hopStart(index: 0) {
            String(localized: "다 썼어요. 오늘을 담을게요", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale)
        } else if elapsed < sealing.corkStart {
            String(localized: "하나씩, 천천히", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale)
        } else {
            String(localized: "코르크를 닫고 이름표를 붙였어요", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale)
        }
        let leaving = Double(DayJarSealing.progress(elapsed, from: sealing.flightStart, duration: 0.3))
        return ZStack(alignment: .topLeading) {
            Text(text)
                .font(.whisperHandwriting(19))
                .foregroundStyle(Color.whisperTextPrimary)
                .multilineTextAlignment(.center)
                .frame(width: max(0, field.width - 40))
                .opacity(1 - leaving)
                .position(x: field.midX, y: field.minY + 22)
            // As the jar flies off, the home screen's own words take over.
            VStack(spacing: 12) {
                Text(String(localized: "오늘을 병에 담았어요", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
                    .font(.whisperHandwriting(24))
                    .foregroundStyle(Color.whisperTextPrimary)
                Text(String(localized: "선반에 놓아 둘게요", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
                    .font(.whisperBody)
                    .foregroundStyle(Color.whisperTextSecondary)
            }
            .opacity(leaving)
            .position(x: field.midX, y: field.midY)
        }
        .accessibilityHidden(true)
    }

    /// Flames still on the field, and flames hopping toward the mouth.
    private func waitingFlames(elapsed: TimeInterval) -> some View {
        ForEach(Array(request.records.enumerated()), id: \.element.id) { index, record in
            let origin = origins[record.id] ?? CGPoint(x: field.midX, y: field.midY)
            let hop = DayJarSealing.progress(elapsed, from: sealing.hopStart(index: index), duration: DayJarSealing.hop)
            if hop < 1 {
                FlameCharacter(emotion: record.emotion, size: 48)
                    .position(DayJarSealing.hopPoint(from: origin, to: mouth, t: hop))
            }
        }
    }

    private func jarGroup(elapsed: TimeInterval) -> some View {
        let flight = DayJarSealing.easeInOut(DayJarSealing.progress(elapsed, from: sealing.flightStart, duration: DayJarSealing.flight))
        let rise = DayJarSealing.easeOut(DayJarSealing.progress(elapsed, from: 0, duration: DayJarSealing.jarRise))
        let scale = 1 - (1 - 0.18) * flight
        // A curve up and over toward the toolbar.
        let control = CGPoint(x: (jarCenter.x + shelfTarget.x) / 2 + 40, y: min(jarCenter.y, shelfTarget.y) + 60)
        let u = 1 - flight
        let center = CGPoint(
            x: u * u * jarCenter.x + 2 * u * flight * control.x + flight * flight * shelfTarget.x,
            y: u * u * (jarCenter.y + 40 * (1 - rise)) + 2 * u * flight * control.y + flight * flight * shelfTarget.y)
        return jarContents(elapsed: elapsed)
            .frame(width: Self.jarWidth * 2.2, height: jarHeight * 1.5)
            .scaleEffect(scale)
            .opacity(Double(rise) * (flight >= 1 ? 0 : 1))
            .position(center)
    }

    /// The jar and everything that moves with it, in a frame wider than the jar so the lying cork fits.
    private func jarContents(elapsed: TimeInterval) -> some View {
        let jar = OriginalWhisperJar(width: Self.jarWidth, showsCork: false)
        let arrived = allFlames.enumerated().filter { index, _ in
            index < request.existing.count
                || elapsed >= sealing.mouthArrival(index: index - request.existing.count) + DayJarSealing.enter
        }.map(\.element)
        let showsLabel = elapsed >= sealing.labelStart
        return ZStack {
            ZStack(alignment: .topLeading) {
                mouthGlow(elapsed: elapsed)
                jar.back
                DayJarFlameCanvas(flames: arrived, total: allFlames.count, jarWidth: Self.jarWidth,
                                  hasLabel: showsLabel, time: elapsed)
                enteringFlames(elapsed: elapsed)
                jar.front
                label(elapsed: elapsed)
            }
            .frame(width: Self.jarWidth, height: jarHeight)
            cork(elapsed: elapsed)
        }
    }

    /// A flame past the mouth shrinks and floats down to its place, inside the glass.
    private func enteringFlames(elapsed: TimeInterval) -> some View {
        let finalSize = FloatingFlame.size(jarWidth: Self.jarWidth, count: allFlames.count)
        let jarSize = CGSize(width: Self.jarWidth, height: jarHeight)
        let localMouth = CGPoint(x: mouth.x - jarOrigin.x, y: mouth.y - jarOrigin.y)
        return ForEach(Array(request.records.enumerated()), id: \.element.id) { index, record in
            let t = DayJarSealing.easeOut(DayJarSealing.progress(elapsed, from: sealing.mouthArrival(index: index),
                                                                 duration: DayJarSealing.enter))
            if elapsed >= sealing.mouthArrival(index: index), t < 1 {
                let slot = FloatingFlame.pose(index: request.existing.count + index, id: record.id, jarSize: jarSize,
                                              hasLabel: false, time: elapsed).center
                FlameCharacter(emotion: record.emotion, size: 48 + (finalSize - 48) * t)
                    .position(x: localMouth.x + (slot.x - localMouth.x) * t, y: localMouth.y + (slot.y - localMouth.y) * t)
            }
        }
    }

    private func mouthGlow(elapsed: TimeInterval) -> some View {
        let t = DayJarSealing.progress(elapsed, from: DayJarSealing.corkOut, duration: 0.4)
        let localMouth = CGPoint(x: mouth.x - jarOrigin.x, y: mouth.y - jarOrigin.y)
        return Ellipse()
            .fill(Color(red: 1, green: 0.83, blue: 0.47).opacity(0.4 * Double(sin(t * .pi))))
            .frame(width: Self.jarWidth * 0.8, height: Self.jarWidth * 0.32)
            .blur(radius: 8)
            .position(localMouth)
    }

    /// Out at 0.12 s to lie beside the jar; back in once the last flame has settled.
    private func cork(elapsed: TimeInterval) -> some View {
        let scale = Self.jarWidth / WhisperJarDesign.size.width
        let seated = CGPoint(x: (WhisperJarDesign.corkFrame.midX - WhisperJarDesign.size.width / 2) * scale,
                             y: (WhisperJarDesign.corkFrame.midY - WhisperJarDesign.size.height / 2) * scale)
        let lying = CGPoint(x: Self.jarWidth * 0.74, y: jarHeight / 2 - Self.jarWidth * 0.06)
        let out = DayJarSealing.easeOut(DayJarSealing.progress(elapsed, from: DayJarSealing.corkOut, duration: 0.38))
        let back = Self.backOut(DayJarSealing.progress(elapsed, from: sealing.corkStart, duration: DayJarSealing.corkClose))
        let away = out * (1 - back)
        // Out along a little arc, back by lifting and dropping into the neck.
        let lift = sin(Double(away) * .pi) * Double(Self.jarWidth) * 0.35
        return Image("WhisperCorkscrew")
            .resizable()
            .frame(width: WhisperJarDesign.corkFrame.width * scale, height: WhisperJarDesign.corkFrame.height * scale)
            .rotationEffect(.degrees(-12 * Double(away)))
            .offset(x: seated.x + (lying.x - seated.x) * away,
                    y: seated.y + (lying.y - seated.y) * away - CGFloat(lift))
    }

    private func label(elapsed: TimeInterval) -> some View {
        let t = DayJarSealing.progress(elapsed, from: sealing.labelStart, duration: DayJarSealing.label)
        return DayJarLabelView(label: request.label, jarWidth: Self.jarWidth)
            .scaleEffect(1.08 - 0.08 * DayJarSealing.easeOut(t))
            .opacity(t > 0 ? Double(min(1, t * 3)) : 0)
            .position(x: Self.jarWidth * 0.52, y: jarHeight * 0.33)
    }

    /// "누르면 바로 담겨요" while there is something to skip; gone once the jar leaves for the shelf.
    private func skipHint(elapsed: TimeInterval) -> some View {
        Text(String(localized: "누르면 바로 담겨요", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
            .font(.whisperCaption)
            .foregroundStyle(Color.whisperTextSecondary)
            .opacity(1 - Double(DayJarSealing.progress(elapsed, from: sealing.flightStart, duration: 0.25)))
            .position(x: field.midX, y: field.maxY + 22)
            .accessibilityHidden(true)
    }

    /// The shelf button warms as the jar comes near, then a few sparkles mark the landing.
    private func arrivalGlow(elapsed: TimeInterval) -> some View {
        let gold = Color(red: 1, green: 0.83, blue: 0.47)
        let near = DayJarSealing.progress(elapsed, from: sealing.flightStart + DayJarSealing.flight * 0.5,
                                          duration: DayJarSealing.flight * 0.5)
        let landed = DayJarSealing.progress(elapsed, from: sealing.duration, duration: Self.arrivalGlow)
        let glow = landed > 0 ? Double(1 - landed) : Double(near)
        return ZStack {
            Circle()
                .fill(gold.opacity(0.45 * glow))
                .frame(width: 54, height: 54)
                .blur(radius: 6)
            Circle()
                .stroke(gold, lineWidth: 3)
                .frame(width: 44 + 22 * landed, height: 44 + 22 * landed)
                .opacity(landed > 0 ? Double(1 - landed) : 0)
            ForEach(0..<6, id: \.self) { index in
                let angle = Double(index) / 6 * 2 * .pi - .pi / 2
                let distance = 18 + 22 * landed
                Image(systemName: "sparkle")
                    .font(.system(size: index.isMultiple(of: 2) ? 11 : 8, weight: .semibold))
                    .foregroundStyle(gold)
                    .offset(x: CGFloat(cos(angle)) * distance, y: CGFloat(sin(angle)) * distance)
                    .opacity(landed > 0 ? sin(Double(landed) * .pi) : 0)
            }
        }
        .position(shelfTarget)
        .accessibilityHidden(true)
    }

    /// Ends a little past 1 and settles: the cork's "꾹".
    private static func backOut(_ t: CGFloat) -> CGFloat {
        let c: CGFloat = 1.4
        let x = t - 1
        return 1 + (c + 1) * x * x * x + c * x * x
    }

    // MARK: Reduce Motion

    /// The closed jar with its label fades in where it would have been sealed, with a short note.
    private var reduced: some View {
        ZStack(alignment: .topLeading) {
            Text(String(localized: "오늘을 병에 담았어요", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
                .font(.whisperHandwriting(24))
                .foregroundStyle(Color.whisperTextPrimary)
                .position(x: field.midX, y: field.midY - jarHeight / 2 - 10)
            DayJarView(flames: allFlames, width: Self.jarWidth, label: request.label)
                .position(x: field.midX, y: field.midY + 40)
            Text(String(localized: "\(DayJarText.dayDescription(request.day)) 병을 선반에 놓았어요", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
                .font(.whisperBodyEmphasis)
                .foregroundStyle(Color.whisperBackground)
                .multilineTextAlignment(.center)
                .padding(.horizontal, WhisperSpacing.large)
                .padding(.vertical, WhisperSpacing.small)
                .background(Color.whisperTextPrimary, in: Capsule())
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: max(0, field.width - 40))
                .position(x: field.midX, y: field.midY + 40 + jarHeight / 2 + 44)
        }
        .modifier(FadeInOut(hold: Self.reducedHold, isFrozen: frozenElapsed != nil))
        .allowsHitTesting(false)
    }

    // MARK: Skipping

    /// The tap target VoiceOver lands on during the sealing.
    private var skipButton: some View {
        // The visible words are drawn on the sealing's clock (they leave as the jar flies);
        // this button keeps the tap target and VoiceOver focus for the whole sealing.
        Button(String(localized: "누르면 바로 담겨요", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale)) { finish() }
            .font(.whisperCaption)
            .foregroundStyle(.clear)
            .padding(.horizontal, WhisperSpacing.medium)
            .frame(minHeight: 44)
            .position(x: field.midX, y: field.maxY + 22)
            .opacity(reduceMotion ? 0 : 1)
            .accessibilityLabel(String(localized: "건너뛰기", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
            .accessibilityHint(String(localized: "담는 모습을 건너뛰고 바로 선반에 놓아요.", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
            .accessibilityFocused($isSkipFocused)
            .accessibilityIdentifier("home.sealing.skipButton")
            .onAppear { isSkipFocused = true }
    }

    private func finish() {
        guard !isFinished else { return }
        isFinished = true
        feedback.cancel()
        AccessibilityNotification.Announcement(
            String(localized: "오늘을 병에 담아 선반에 놓았어요", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale)
        ).post()
        onFinish()
    }
}

/// Fades in over 0.3 s and out over 0.3 s around a hold.
private struct FadeInOut: ViewModifier {
    let hold: TimeInterval
    var isFrozen = false
    @State private var isVisible = false

    func body(content: Content) -> some View {
        content
            .opacity(isVisible || isFrozen ? 1 : 0)
            .task {
                guard !isFrozen else { return }
                withAnimation(.easeOut(duration: 0.3)) { isVisible = true }
                try? await Task.sleep(for: .seconds(max(0, hold - 0.3)))
                withAnimation(.easeIn(duration: 0.3)) { isVisible = false }
            }
    }
}

/// What the hand feels while a day is sealed: the cork coming out, a soft "톡" for each flame,
/// a firm "꾹" with its rebound when the cork seats, a tick for the label, and a soft landing on the shelf.
/// No loud thud and no burst of taps.
final class DayJarFeedback {
    private var engine: CHHapticEngine?
    private var player: CHHapticPatternPlayer?

    func play(_ sealing: DayJarSealing) {
        cancel()
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
        do {
            let engine = try engine ?? makeEngine()
            try engine.start()
            let events = sealing.cues.flatMap { Self.events(for: $0.cue, at: $0.time) }
            let player = try engine.makePlayer(with: CHHapticPattern(events: events, parameters: []))
            try player.start(atTime: CHHapticTimeImmediate)
            self.player = player
        } catch {
            // Feedback is an extra; the sealing runs without it.
        }
    }

    func cancel() {
        try? player?.stop(atTime: CHHapticTimeImmediate)
        player = nil
    }

    static func events(for cue: DayJarSealing.Cue, at time: TimeInterval) -> [CHHapticEvent] {
        switch cue {
        case .corkOut: [tap(time, 0.45, 0.5)]           // like .impact(.light)
        case .flameIn: [tap(time, 0.35, 0.3)]
        case .corkSeat: [tap(time, 0.7, 0.2), tap(time + 0.1, 0.3, 0.2)]
        case .label: [tap(time, 0.3, 0.8)]              // like .selection
        case .arrive: [tap(time, 0.5, 0.1)]             // like .impact(.soft, 0.5)
        }
    }

    private static func tap(_ time: TimeInterval, _ intensity: Float, _ sharpness: Float) -> CHHapticEvent {
        CHHapticEvent(eventType: .hapticTransient,
                      parameters: [CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
                                   CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness)],
                      relativeTime: time)
    }

    private func makeEngine() throws -> CHHapticEngine {
        let engine = try CHHapticEngine()
        engine.playsHapticsOnly = true
        engine.isAutoShutdownEnabled = true
        self.engine = engine
        return engine
    }
}
