import SwiftUI

/// A sealed day: the original glass jar with the day's flames drifting inside. No colour fill.
///
/// `time` drives the drift; nil draws every flame at rest (Reduce Motion, jars off screen or dimmed).
/// Flames are drawn in one `Canvas`, so a full shelf stays light.
struct DayJarView: View {
    let flames: [DayJarFlame]
    let width: CGFloat
    var time: TimeInterval? = nil
    var showsCork = true
    var label: DayJarLabel? = nil

    private var height: CGFloat { width * WhisperJarDesign.heightToWidth }
    private var shown: ArraySlice<DayJarFlame> { flames.prefix(FloatingFlame.maximumShown) }

    var body: some View {
        let jar = OriginalWhisperJar(width: width, showsCork: showsCork)
        ZStack(alignment: .topLeading) {
            jar.back
            flameCanvas
            jar.front
            if let label {
                DayJarLabelView(label: label, jarWidth: width)
                    .position(x: width * 0.52, y: height * 0.33)
            }
            if flames.count > FloatingFlame.maximumShown {
                Text(verbatim: "+\(flames.count - FloatingFlame.maximumShown)")
                    .font(.custom("NotoSansKR-Thin", size: max(8, width * 0.17)).weight(.bold))
                    .foregroundStyle(Color.whisperTextSecondary)
                    .dynamicTypeSize(.large)
                    .position(x: width * 0.80, y: height * 0.22)
            }
        }
        .frame(width: width, height: height)
        .accessibilityHidden(true)
    }

    private var flameCanvas: some View {
        DayJarFlameCanvas(flames: Array(shown), total: flames.count, jarWidth: width, hasLabel: label != nil, time: time)
    }
}

/// The flames inside a jar, drawn in one `Canvas` in the jar's own frame.
struct DayJarFlameCanvas: View {
    let flames: [DayJarFlame]
    /// All flames in the jar, including any not drawn; it decides the flame size.
    let total: Int
    let jarWidth: CGFloat
    var hasLabel = false
    var time: TimeInterval?

    var body: some View {
        let height = jarWidth * WhisperJarDesign.heightToWidth
        let size = FloatingFlame.size(jarWidth: jarWidth, count: total)
        let images = flames.prefix(FloatingFlame.maximumShown).map { Image(FlameAppearance.resolve($0.emotion).assetName) }
        let poses = flames.prefix(FloatingFlame.maximumShown).enumerated().map { index, flame in
            FloatingFlame.pose(index: index, id: flame.id, jarSize: CGSize(width: jarWidth, height: height),
                               hasLabel: hasLabel, time: time)
        }
        Canvas { context, _ in
            for (image, pose) in zip(images, poses) {
                var flame = context
                flame.translateBy(x: pose.center.x, y: pose.center.y)
                flame.rotate(by: .degrees(pose.rotation))
                flame.draw(image, in: CGRect(x: -size / 2, y: -size * 0.55, width: size, height: size * 1.1))
            }
        }
        .frame(width: jarWidth, height: height)
        .accessibilityHidden(true)
    }
}

/// The paper label on a jar: date and the day's line. A plain shape until the hand-drawn one arrives.
struct DayJarLabel: Equatable {
    let date: String
    let line: String
}

struct DayJarLabelView: View {
    let label: DayJarLabel
    let jarWidth: CGFloat

    var body: some View {
        VStack(spacing: 1) {
            Text(label.date)
                .font(.whisperHandwriting(max(7, jarWidth * 0.12)))
                .foregroundStyle(Color.whisperTextPrimary)
            if !label.line.isEmpty {
                Text(label.line)
                    .font(.whisperHandwriting(max(6, jarWidth * 0.09)))
                    .foregroundStyle(Color.whisperTextSecondary)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        // The label belongs to the drawing; its words are read by VoiceOver from the jar instead.
        .dynamicTypeSize(.large)
        .padding(.horizontal, jarWidth * 0.06)
        .padding(.vertical, jarWidth * 0.03)
        .frame(width: jarWidth * 0.68)
        .background(Color.whisperSurfaceElevated.opacity(0.94), in: RoundedRectangle(cornerRadius: 2))
        .overlay(alignment: .top) {
            // A strip of tape.
            Rectangle().fill(Color(red: 0.93, green: 0.84, blue: 0.75).opacity(0.85))
                .frame(width: jarWidth * 0.18, height: jarWidth * 0.05)
                .offset(y: -jarWidth * 0.02)
        }
        .shadow(color: Color.brown.opacity(0.10), radius: 1, y: 1)
        .rotationEffect(.degrees(-4))
        .accessibilityHidden(true)
    }
}

/// The cork lying on its side next to an opened jar.
struct LyingCork: View {
    let jarWidth: CGFloat

    var body: some View {
        Image("WhisperCorkscrew")
            .resizable()
            .frame(width: WhisperJarDesign.corkFrame.width / WhisperJarDesign.size.width * jarWidth,
                   height: WhisperJarDesign.corkFrame.height / WhisperJarDesign.size.width * jarWidth)
            // Fallen on its side, slightly askew.
            .rotationEffect(.degrees(-12))
            .accessibilityHidden(true)
    }
}
