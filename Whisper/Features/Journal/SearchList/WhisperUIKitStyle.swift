import SwiftUI
import UIKit

/// SwiftUI 디자인 시스템(Font+Whisper, Color+Whisper)과 같은 값을 UIKit 화면에서 쓰기 위한 다리.
/// 폰트는 UIFontMetrics로 감싸 Dynamic Type을 따르게 한다.
enum WhisperUIFont {
    /// NotoSansKR은 가변 폰트(wght 축)라서 굵기를 variation 속성으로 지정한다.
    private static let notoName = "NotoSansKR-Thin"
    private static let weightAxis = 0x7767_6874 // 'wght'

    static func noto(_ size: CGFloat, weight: CGFloat = 400, textStyle: UIFont.TextStyle = .body) -> UIFont {
        let descriptor = UIFontDescriptor(name: notoName, size: size)
            .addingAttributes([
                UIFontDescriptor.AttributeName(rawValue: kCTFontVariationAttribute as String): [weightAxis: weight]
            ])
        let base = UIFont(descriptor: descriptor, size: size)
        let resolved = base.familyName == notoFamilyName ? base : .systemFont(ofSize: size, weight: .init(weight / 1000))
        return UIFontMetrics(forTextStyle: textStyle).scaledFont(for: resolved)
    }

    static func handwriting(_ size: CGFloat, textStyle: UIFont.TextStyle = .body) -> UIFont {
        let base = UIFont(name: WhisperTypography.handwritingFontName, size: size) ?? .systemFont(ofSize: size)
        return UIFontMetrics(forTextStyle: textStyle).scaledFont(for: base)
    }

    /// 손글씨 폰트에는 굵은 face가 없어, 강조는 획 두께로 표현한다(SwiftUI의 `.weight(.semibold)`와 같은 역할).
    static let emphasisStrokeWidth: CGFloat = -2.5

    private static let notoFamilyName = UIFont(name: notoName, size: 12)?.familyName

    static let metadata = noto(13, weight: 500)
    static let caption = noto(12)
    /// UIFontMetrics로 만든 폰트는 adjustsFontForContentSizeCategory가 켜진 라벨에서 크기를 스스로 따라가므로 한 번만 만든다.
    static let diaryBody = handwriting(WhisperTypography.diaryBodySize)
    static let title = handwriting(22)
}

enum WhisperUIColor {
    static let accent = UIColor(Color.whisperAccent)
    static let accentText = UIColor(Color.whisperAccentText)
    static let textPrimary = UIColor(Color.whisperTextPrimary)
    static let textSecondary = UIColor(Color.whisperTextSecondary)
    static let background = UIColor(Color.whisperBackground)
    static let divider = UIColor(Color.whisperDivider)
    static let highlightedRow = UIColor(Color.whisperSurfaceFocus)
}

/// 불꽃 캐릭터와 유리병은 SwiftUI로 그린 벡터 도형이다.
/// 목록 셀마다 SwiftUI 뷰를 띄우는 대신, 감정·종류별로 한 번만 이미지로 그려 재사용한다.
@MainActor
enum FlameIconRenderer {
    enum Kind: Hashable { case bottle, character }

    private struct Key: Hashable {
        let kind: Kind
        let emotion: String?
        let scale: CGFloat
    }

    private static var cache: [Key: UIImage] = [:]

    static func image(kind: Kind, emotion: String?, scale: CGFloat) -> UIImage? {
        let key = Key(kind: kind, emotion: emotion, scale: scale)
        if let cached = cache[key] { return cached }

        let renderer: ImageRenderer<AnyView>
        switch kind {
        case .bottle: renderer = ImageRenderer(content: AnyView(FlameBottle(emotion: emotion, width: 42)))
        case .character: renderer = ImageRenderer(content: AnyView(FlameCharacter(emotion: emotion, size: 38)))
        }
        renderer.scale = scale
        let image = renderer.uiImage
        cache[key] = image
        return image
    }
}
