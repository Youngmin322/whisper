import SwiftUI

/// The top of an opened day: the jar with its cork out, and the day's flames risen above it in a half circle,
/// each with its time. Tapping a flame opens that moment. With Reduce Motion they fade in and stay still.
struct JarOpenHeader: View {
    let jar: DayJar
    let recordStore: RecordStore

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var isOut = false

    static let jarWidth: CGFloat = 92
    static let flameSize: CGFloat = 40
    private let height: CGFloat = 330

    var body: some View {
        GeometryReader { geometry in
            let jarHeight = Self.jarWidth * WhisperJarDesign.heightToWidth
            let jarCenter = CGPoint(x: geometry.size.width / 2, y: height - 20 - jarHeight / 2)
            let mouth = CGPoint(x: jarCenter.x, y: jarCenter.y - jarHeight / 2 + 20)
            TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion || scenePhase != .active)) { timeline in
                let time = reduceMotion ? nil : timeline.date.timeIntervalSinceReferenceDate
                ZStack(alignment: .topLeading) {
                    Circle()
                        .fill(Color.whisperSurfaceFocus)
                        .frame(width: min(geometry.size.width - 40, 300))
                        .position(x: jarCenter.x, y: mouth.y - 20)
                        .accessibilityHidden(true)
                    DayJarView(flames: [], width: Self.jarWidth, showsCork: false,
                               label: DayJarLabel(date: DayJarText.labelDate(jar.day), line: jar.labelLine))
                        .position(jarCenter)
                    LyingCork(jarWidth: Self.jarWidth)
                        .position(x: jarCenter.x + Self.jarWidth * 0.78, y: jarCenter.y + jarHeight * 0.42)
                    ForEach(Array(jar.flames.enumerated()), id: \.element.id) { index, flame in
                        let spot = Self.arcPoint(index: index, count: jar.flames.count, around: mouth,
                                                 radius: min(150, geometry.size.width / 2 - 44))
                        let bob = time.map { CGFloat(sin(2 * .pi * ($0 / FloatingFlame.period(for: flame.id) + FloatingFlame.phase(for: flame.id)))) * Self.jarWidth * 0.04 } ?? 0
                        flameButton(flame)
                            .scaleEffect(isOut ? 1 : 0.42)
                            .opacity(isOut ? 1 : 0)
                            .position(isOut ? CGPoint(x: spot.x, y: spot.y + bob) : mouth)
                            .animation(reduceMotion ? .easeOut(duration: 0.3)
                                       : .spring(response: 0.5, dampingFraction: 0.8).delay(0.35 + Double(index) * 0.08),
                                       value: isOut)
                    }
                }
            }
        }
        .frame(height: height)
        .onAppear { isOut = true }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(DayJarText.accessibilityLabel(for: jar))
    }

    private func flameButton(_ flame: DayJarFlame) -> some View {
        NavigationLink {
            if let record = recordStore.record(withID: flame.id) {
                RecordDetailView(record: record, recordStore: recordStore)
            }
        } label: {
            VStack(spacing: 4) {
                FlameCharacter(emotion: flame.emotion, size: Self.flameSize)
                Text(time(flame))
                    .font(.whisperCaption)
                    .foregroundStyle(Color.whisperTextSecondary)
                    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                    .fixedSize()
            }
            .frame(minWidth: 56, minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: "\(time(flame)), \(DayJarEmotion.displayName(flame.emotion)), \(flame.content)"))
        .accessibilityHint(String(localized: "두 번 탭하면 이 순간이 열려요", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
    }

    private func time(_ flame: DayJarFlame) -> String {
        flame.createdAt.formatted(Date.FormatStyle(locale: WhisperLocalization.locale, calendar: jar.day.calendar,
                                                   timeZone: jar.day.calendar.timeZone).hour().minute())
    }

    /// Spread over the upper half circle above the mouth, left to right in recorded order.
    static func arcPoint(index: Int, count: Int, around center: CGPoint, radius: CGFloat) -> CGPoint {
        let start = Double.pi * 1.1, end = Double.pi * 1.9
        let angle = count > 1 ? start + (end - start) * Double(index) / Double(count - 1) : Double.pi * 1.5
        // Alternate rows when crowded, so labels do not collide.
        let r = count > 6 && index % 2 == 1 ? radius * 0.68 : radius
        return CGPoint(x: center.x + r * CGFloat(cos(angle)), y: center.y - 30 + r * 0.9 * CGFloat(sin(angle)))
    }
}
