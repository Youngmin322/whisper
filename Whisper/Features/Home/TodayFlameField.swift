import SwiftUI

struct TodayFlameField: View {
    let records: [WhisperRecord]
    let collectionStartedAt: Date?
    let onSelect: (UUID) -> Void
    var reduceMotionOverride: Bool? = nil
    var isPaused = false
    /// While a day is sealed, the sealing draws the flames; the field only keeps their places.
    var hidesFlames = false
    /// Each change asks for every flame's place, reported in `positionSpace`.
    var positionRequest: UUID? = nil
    var positionSpace: NamedCoordinateSpace = .named("home")
    var onPositions: ([UUID: CGPoint]) -> Void = { _ in }

    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var motion = FlameFieldMotion()
    @State private var isVisible = false
    @State private var gatherCount = 0

    private var reduceMotion: Bool { reduceMotionOverride ?? systemReduceMotion }

    private var participants: [FlameMotionParticipant] {
        records.map { FlameMotionParticipant(id: $0.id, kind: FlameMotionKind.resolve($0.emotion),
                                            createdAt: $0.createdAt.timeIntervalSinceReferenceDate) }
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: nil,
                                paused: reduceMotion || isPaused || hidesFlames || !isVisible || scenePhase != .active)) { timeline in
            GeometryReader { geometry in
                let now = timeline.date.timeIntervalSinceReferenceDate
                let motionTime = collectionStartedAt?.timeIntervalSinceReferenceDate ?? now
                let collection = FlameCollectionMotion(count: records.count)
                let elapsed = reduceMotion ? collection.duration : timeline.date.timeIntervalSince(collectionStartedAt ?? timeline.date)
                let jar = FlameCollectionJar(layout: FlameCollectionJarLayout(size: geometry.size),
                                             motion: collection, elapsed: elapsed)

                ZStack {
                    if collectionStartedAt != nil { jar.back }

                    ForEach(Array(records.enumerated()), id: \.element.id) { index, record in
                        if let pose = motion.pose(for: record.id, at: motionTime,
                                                  size: geometry.size, reduceMotion: reduceMotion) {
                            let flight = collectionStartedAt.map { _ in
                                collection.flight(at: elapsed, index: index, from: pose.groundPosition, jar: jar.layout)
                            }
                            let point = flight?.position ?? pose.groundPosition

                            if !reduceMotion && collectionStartedAt == nil && pose.dustOpacity > 0 {
                                landingDust(pose)
                                    .position(
                                        x: point.x - pose.facing * 15,
                                        y: point.y + 24
                                    )
                            }

                            Button { onSelect(record.id) } label: {
                                AnimatedFlameCharacter(emotion: record.emotion,
                                                       pose: releasedPose(pose, amount: flight?.release ?? 0),
                                                       shadowOpacity: Double(1 - (flight?.release ?? 0)))
                                    .scaleEffect(x: flight?.scaleX ?? 1, y: flight?.scaleY ?? 1)
                                    .rotationEffect(.degrees(flight?.rotation ?? 0))
                            }
                            .buttonStyle(FlamePressStyle(reduceMotion: reduceMotion))
                            .frame(width: 72, height: 72)
                            .contentShape(Rectangle())
                            .position(point)
                            // Flames lower on the field stand in front.
                            .zIndex(Double(point.y))
                            .opacity(hidesFlames ? 0 : flight?.opacity ?? 1)
                            .disabled(collectionStartedAt != nil || hidesFlames)
                            .accessibilityHidden(hidesFlames)
                            .accessibilityLabel(String(localized: "\(WhisperEmotion.displayName(for: record.emotion) ?? String(localized: "감정 미선택", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale)) 불꽃, \(record.content), 순간 열기", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
                            .accessibilityIdentifier("home.flame.\(record.id.uuidString)")
                        }
                    }

                    if collectionStartedAt != nil {
                        jar.front
                    }
                }
                .frame(width: geometry.size.width, height: geometry.size.height)
                .contentShape(Rectangle())
                .onTapGesture { location in
                    guard collectionStartedAt == nil, !reduceMotion, !isPaused else { return }
                    motion.gather(at: location, time: Date.now.timeIntervalSinceReferenceDate, size: geometry.size)
                    gatherCount += 1
                }
                .onChange(of: timeline.date) { _, date in
                    let time = date.timeIntervalSinceReferenceDate
                    if collectionStartedAt == nil, let nextEvent = motion.nextEventAt, nextEvent <= time {
                        motion.advance(to: time, size: geometry.size)
                    }
                }
                .onChange(of: participants, initial: true) { _, participants in
                    motion.updateParticipants(participants, at: Date.now.timeIntervalSinceReferenceDate,
                                              size: geometry.size)
                    updatePlayback()
                }
                .onChange(of: positionRequest) { _, request in
                    guard request != nil else { return }
                    let origin = geometry.frame(in: positionSpace).origin
                    let time = Date.now.timeIntervalSinceReferenceDate
                    var positions: [UUID: CGPoint] = [:]
                    for record in records {
                        if let pose = motion.pose(for: record.id, at: time, size: geometry.size, reduceMotion: reduceMotion) {
                            positions[record.id] = CGPoint(x: origin.x + pose.groundPosition.x,
                                                           y: origin.y + pose.groundPosition.y - pose.lift)
                        }
                    }
                    onPositions(positions)
                }
                .onAppear {
                    isVisible = true
                    updatePlayback()
                }
                .onDisappear {
                    isVisible = false
                    updatePlayback()
                }
            }
        }
        .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.6), trigger: gatherCount)
        .onChange(of: reduceMotion) { _, _ in updatePlayback() }
        .onChange(of: isPaused) { _, _ in updatePlayback() }
        .onChange(of: scenePhase) { _, _ in updatePlayback() }
        .onChange(of: collectionStartedAt) { _, _ in updatePlayback() }
        .onChange(of: hidesFlames) { _, _ in updatePlayback() }
    }

    private func updatePlayback() {
        let time = Date.now.timeIntervalSinceReferenceDate
        if isVisible && !isPaused && !hidesFlames && !reduceMotion && scenePhase == .active && collectionStartedAt == nil {
            motion.resume(at: time)
        } else {
            motion.pause(at: collectionStartedAt?.timeIntervalSinceReferenceDate ?? time)
        }
    }

    private func releasedPose(_ pose: FlameHopPose, amount: CGFloat) -> FlameHopPose {
        let remaining = 1 - amount
        return FlameHopPose(
            groundPosition: pose.groundPosition,
            lift: pose.lift * remaining - 1.5 * amount, lead: pose.lead * remaining,
            dustOpacity: 0,
            dustSpread: 0, shadowScale: pose.shadowScale, facing: pose.facing,
            body: pose.body.faded(by: remaining), isMoving: pose.isMoving,
            facingScale: pose.facingScale, blinkScale: 1 + (pose.blinkScale - 1) * remaining
        )
    }

    private func landingDust(_ pose: FlameHopPose) -> some View {
        HStack(spacing: 5) {
            Circle().frame(width: 4, height: 4)
                .offset(x: -pose.dustSpread * 9, y: -pose.dustSpread * 4)
            Circle().frame(width: 3, height: 3)
                .offset(x: -pose.dustSpread * 3, y: pose.dustSpread * 2)
            Circle().frame(width: 2, height: 2)
                .offset(x: pose.dustSpread * 4, y: -pose.dustSpread * 5)
        }
        .foregroundStyle(Color(red: 0.86, green: 0.68, blue: 0.53))
        .opacity(pose.dustOpacity)
        .scaleEffect(x: pose.facing)
        .accessibilityHidden(true)
    }
}

/// A touched flame squashes under the finger and springs back, before the moment opens.
private struct FlamePressStyle: ButtonStyle {
    let reduceMotion: Bool

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed && !reduceMotion
        configuration.label
            .scaleEffect(x: pressed ? 1.12 : 1, y: pressed ? 0.86 : 1, anchor: UnitPoint(x: 0.5, y: 0.8))
            .animation(.spring(response: 0.24, dampingFraction: 0.45), value: pressed)
    }
}
