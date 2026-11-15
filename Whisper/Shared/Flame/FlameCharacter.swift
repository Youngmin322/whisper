import SwiftUI

struct FlameCharacter: View {
    let emotion: String?
    var size: CGFloat = 52

    static func assetName(for emotion: String?) -> String {
        FlameAppearance.resolve(emotion).assetName
    }

    var body: some View {
        Image(Self.assetName(for: emotion))
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(width: size, height: size * 1.1)
            .accessibilityHidden(true)
    }
}

struct AnimatedFlameCharacter: View {
    let emotion: String?
    let pose: FlameHopPose
    var size: CGFloat = 48
    var shadowOpacity: Double = 1

    private var canvasSize: CGFloat { size * 5 / 3 }
    private var motionKind: FlameMotionKind { FlameMotionKind.resolve(emotion) }

    var body: some View {
        let appearance = FlameAppearance.resolve(emotion)
        let bounds = appearance.rigBounds(characterSize: size, canvasSize: canvasSize)
        let eyes = appearance.blinkEyes(characterSize: size, canvasSize: canvasSize)
        let parts = appearance.parts
        // A single flattened image carries its face, so it bends far less than a separate body.
        let flex: CGFloat = parts == nil ? 0.5 : 1
        let foot = UnitPoint(x: bounds.midX / canvasSize, y: bounds.maxY / canvasSize)
        ZStack {
            Ellipse()
                .fill(Color.whisperTextSecondary.opacity(0.10))
                .frame(width: size * 0.48 * pose.shadowScale, height: 5)
                .offset(y: size * 0.50)
                .opacity(shadowOpacity)

            ZStack {
                artwork(parts?.body ?? appearance.assetName)
                    .modifier(BlinkEffect(eyes: eyes, scale: pose.blinkScale, isEnabled: parts == nil))
                    .distortionEffect(
                        ShaderLibrary.flameBodyWarp(
                            .float4(Float(bounds.minX), Float(bounds.minY), Float(bounds.width), Float(bounds.height)),
                            .float3(Float(pose.body.tipBend * flex), Float(pose.body.footPush), Float(pose.body.baseCompression))
                        ),
                        maxSampleOffset: CGSize(width: size * 0.28, height: size * 0.12),
                        isEnabled: pose.body.tipBend != 0 || pose.body.footPush != 0 || pose.body.baseCompression != 0
                    )
                    .scaleEffect(x: 1 / sqrt(1 + pose.body.stretch * flex), y: 1 + pose.body.stretch * flex, anchor: foot)
                    .rotationEffect(.degrees(pose.body.rotation), anchor: foot)
                    .scaleEffect(pose.body.uniformScale, anchor: foot)

                if let parts, let center = appearance.faceCenter(characterSize: size, canvasSize: canvasSize) {
                    let pivot = UnitPoint(x: center.x / canvasSize, y: center.y / canvasSize)
                    artwork(parts.face)
                        .modifier(BlinkEffect(eyes: eyes, scale: pose.blinkScale, isEnabled: true))
                        .rotationEffect(.degrees(pose.body.rotation + pose.body.faceLag), anchor: pivot)
                        .scaleEffect(pose.body.uniformScale, anchor: pivot)
                        .offset(faceShift(center: center, foot: CGPoint(x: bounds.midX, y: bounds.maxY)))
                }
            }
            // Joy mirrors its motion, not the approved asymmetric artwork. The others flip at the
            // midpoint of a turn and only narrow a little, instead of thinning to a sliver.
            .scaleEffect(x: motionKind.mirrorsArtwork
                         ? (pose.facingScale < 0 ? -1 : 1) * (0.8 + 0.2 * abs(pose.facingScale))
                         : 0.94 + 0.06 * abs(pose.facingScale), y: 1)
            .offset(x: pose.facing * pose.lead, y: -pose.lift - 1.5)
        }
        .frame(width: canvasSize, height: canvasSize)
        .accessibilityHidden(true)
    }

    private func artwork(_ asset: String) -> some View {
        Image(asset)
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(width: size, height: size * 1.1)
            .frame(width: canvasSize, height: canvasSize)
    }

    /// Where the body's squash, stretch, lean and scale carry the point the face sits on.
    /// The face moves there without inheriting the squash itself.
    private func faceShift(center: CGPoint, foot: CGPoint) -> CGSize {
        let body = pose.body
        let dx = (center.x - foot.x) / sqrt(1 + body.stretch)
        let dy = (center.y - foot.y) * (1 + body.stretch)
        let angle = body.rotation * .pi / 180
        let x = (dx * CGFloat(cos(angle)) - dy * CGFloat(sin(angle))) * body.uniformScale
        let y = (dx * CGFloat(sin(angle)) + dy * CGFloat(cos(angle))) * body.uniformScale
        return CGSize(width: foot.x + x - center.x, height: foot.y + y - center.y)
    }
}

/// Closes the eyes in place; the eye rectangles are canvas points shared by every layer.
private struct BlinkEffect: ViewModifier {
    let eyes: [FlameBlinkEye]
    let scale: CGFloat
    let isEnabled: Bool

    func body(content: Content) -> some View {
        content.layerEffect(
            ShaderLibrary.flameBlink(
                ellipseArgument(eyes.first), guardArgument(eyes.first),
                ellipseArgument(eyes.last), guardArgument(eyes.last),
                .float(Float(scale))
            ),
            maxSampleOffset: .zero,
            isEnabled: isEnabled && scale < 1 && eyes.count == 2
        )
    }

    private func ellipseArgument(_ eye: FlameBlinkEye?) -> Shader.Argument {
        let rect = eye?.ellipse ?? .zero
        return .float4(Float(rect.minX), Float(rect.minY), Float(rect.width), Float(rect.height))
    }

    /// A zero-length guard disables the brow test in the shader.
    private func guardArgument(_ eye: FlameBlinkEye?) -> Shader.Argument {
        guard let start = eye?.browGuardStart, let end = eye?.browGuardEnd else { return .float4(0, 0, 0, 0) }
        return .float4(Float(start.x), Float(start.y), Float(end.x), Float(end.y))
    }
}

struct FlameBottle: View {
    let emotion: String?
    var width: CGFloat = 82

    var body: some View {
        let jar = OriginalWhisperJar(width: width)
        ZStack {
            jar.back
            FlameCharacter(emotion: emotion, size: width * 0.40)
                .offset(y: width * 0.13)
            jar.front
        }
        .frame(width: width, height: width * WhisperJarDesign.heightToWidth)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "\(WhisperEmotion.displayName(for: emotion) ?? WhisperEmotion.joy.displayName) 불꽃이 담긴 유리병", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
    }
}
