import KarrotListKit
import UIKit

/// 검색 결과 한 줄을 그리는 KarrotListKit 컴포넌트.
///
/// ViewModel은 diff 비교에 필요한 원본 값만 담는다. 날짜 형식·번역 문구·접근성 라벨처럼 만드는 데 비용이 드는
/// 화면용 문자열은 셀이 실제로 화면에 나올 때(render) 만든다. 처음 구현에서는 3,000건 전체의 문자열을
/// 미리 만들어 검색어가 바뀔 때마다 약 140ms가 들었다.
struct JournalSearchResultComponent: Component {
    struct ViewModel: Equatable {
        let id: String
        let kind: JournalArchiveSearchResult.Kind
        let day: JournalDay
        let emotion: String?
        let title: String
        let preview: String
        let searchContext: JournalSearchContext?

        init(result: JournalArchiveSearchResult) {
            id = result.id
            kind = result.kind
            day = result.day
            emotion = result.emotion
            title = result.title
            preview = result.preview
            searchContext = result.searchContext
        }
    }

    let viewModel: ViewModel

    func renderContent(coordinator: Void) -> JournalSearchResultContentView {
        JournalSearchResultContentView()
    }

    func render(in content: JournalSearchResultContentView, coordinator: Void) {
        content.configure(with: viewModel)
    }

    var layoutMode: ContentLayoutMode {
        .flexibleHeight(estimatedHeight: 150)
    }
}

/// 검색 결과 셀의 UIKit 화면. 기존 SwiftUI `JournalSearchResultRow`와 같은 배치를 따른다.
final class JournalSearchResultContentView: UIView {
    private let iconView = UIImageView()
    private let metadataLabel = UILabel()
    private let titleLabel = UILabel()
    private let matchDescriptionLabel = UILabel()
    private let previewLabel = UILabel()
    private let divider = UIView()

    private var iconRequest: (kind: FlameIconRenderer.Kind, emotion: String?)?
    private var previewContent: (text: String, query: String)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        setUpViews()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(with viewModel: JournalSearchResultComponent.ViewModel) {
        iconRequest = (viewModel.kind == .journal ? .bottle : .character, viewModel.emotion)
        updateIcon()

        let day = viewModel.day.fullDescription
        let kind = viewModel.kind.label
        let matchDescription = viewModel.searchContext?.description(for: viewModel.kind)
        let query = viewModel.searchContext?.query ?? ""

        metadataLabel.text = "\(day) · \(kind)"
        titleLabel.text = viewModel.title
        matchDescriptionLabel.text = matchDescription
        matchDescriptionLabel.isHidden = matchDescription == nil
        previewContent = (viewModel.preview, query)
        previewLabel.attributedText = Self.highlightedPreview(viewModel.preview, query: query)

        accessibilityLabel = "\(day), \(kind), \(viewModel.title), \(matchDescription ?? ""), \(viewModel.preview)"
        accessibilityIdentifier = "archive.search.\(viewModel.id)"
    }

    func setHighlighted(_ highlighted: Bool) {
        backgroundColor = highlighted ? WhisperUIColor.highlightedRow : WhisperUIColor.background
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        let fitting = systemLayoutSizeFitting(
            CGSize(width: size.width, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel
        )
        return CGSize(width: size.width, height: ceil(fitting.height))
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        guard traitCollection.preferredContentSizeCategory != previousTraitCollection?.preferredContentSizeCategory
            || traitCollection.displayScale != previousTraitCollection?.displayScale else { return }
        // 하이라이트 문자열은 폰트를 직접 담고 있어 Dynamic Type 변경 시 다시 만든다.
        if let previewContent {
            previewLabel.attributedText = Self.highlightedPreview(previewContent.text, query: previewContent.query)
        }
        updateIcon()
    }

    // MARK: - Private

    private func updateIcon() {
        guard let iconRequest else { return }
        let scale = traitCollection.displayScale > 0 ? traitCollection.displayScale : 3
        iconView.image = FlameIconRenderer.image(kind: iconRequest.kind, emotion: iconRequest.emotion, scale: scale)
    }

    private func setUpViews() {
        backgroundColor = WhisperUIColor.background
        isAccessibilityElement = true
        accessibilityTraits = .button

        iconView.contentMode = .scaleAspectFit
        iconView.isAccessibilityElement = false

        metadataLabel.font = WhisperUIFont.metadata
        metadataLabel.textColor = WhisperUIColor.accentText

        titleLabel.font = WhisperUIFont.title
        titleLabel.textColor = WhisperUIColor.textPrimary
        titleLabel.numberOfLines = 1

        matchDescriptionLabel.font = WhisperUIFont.caption
        matchDescriptionLabel.textColor = WhisperUIColor.accentText

        previewLabel.numberOfLines = 3
        previewLabel.lineBreakMode = .byTruncatingTail

        [metadataLabel, titleLabel, matchDescriptionLabel, previewLabel].forEach {
            $0.adjustsFontForContentSizeCategory = true
        }

        let previewStack = UIStackView(arrangedSubviews: [matchDescriptionLabel, previewLabel])
        previewStack.axis = .vertical
        previewStack.spacing = 4

        let textStack = UIStackView(arrangedSubviews: [metadataLabel, titleLabel, previewStack])
        textStack.axis = .vertical
        textStack.spacing = 5
        textStack.alignment = .leading

        divider.backgroundColor = WhisperUIColor.divider

        [iconView, textStack, divider].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            addSubview($0)
        }

        let onePixel = 1 / max(UIScreen.main.scale, 1)
        NSLayoutConstraint.activate([
            iconView.leadingAnchor.constraint(equalTo: layoutMarginsGuide.leadingAnchor),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 44),
            iconView.heightAnchor.constraint(lessThanOrEqualToConstant: 64),
            iconView.topAnchor.constraint(greaterThanOrEqualTo: topAnchor, constant: 8),

            textStack.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 14),
            textStack.trailingAnchor.constraint(equalTo: layoutMarginsGuide.trailingAnchor),
            textStack.topAnchor.constraint(equalTo: topAnchor, constant: 16),
            textStack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -16),

            divider.leadingAnchor.constraint(equalTo: textStack.leadingAnchor),
            divider.trailingAnchor.constraint(equalTo: trailingAnchor),
            divider.bottomAnchor.constraint(equalTo: bottomAnchor),
            divider.heightAnchor.constraint(equalToConstant: onePixel),
        ])
    }

    /// 기존 SwiftUI `JournalSearchHighlightedText`와 같은 규칙으로 검색어를 강조한다.
    static func highlightedPreview(_ text: String, query: String) -> NSAttributedString {
        let bodyFont = WhisperUIFont.diaryBody
        let value = NSMutableAttributedString(string: text, attributes: [
            .font: bodyFont,
            .foregroundColor: WhisperUIColor.textSecondary,
        ])
        var cursor = text.startIndex
        while cursor < text.endIndex,
              let range = JournalSearchSnippet.range(of: query, in: text, within: cursor..<text.endIndex) {
            value.addAttributes([
                .foregroundColor: WhisperUIColor.textPrimary,
                .backgroundColor: WhisperUIColor.accent.withAlphaComponent(0.22),
                .strokeWidth: WhisperUIFont.emphasisStrokeWidth,
            ], range: NSRange(range, in: text))
            cursor = range.upperBound
        }
        return value
    }
}
