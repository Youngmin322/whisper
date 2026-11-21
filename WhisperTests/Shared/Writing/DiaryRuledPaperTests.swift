import Observation
import SwiftUI
import Testing
import UIKit
@testable import Whisper

@MainActor
@Observable
private final class RuledPaperState {
    var document: DiaryDocument
    init(_ document: DiaryDocument) { self.document = document }
}

@MainActor
@Suite("줄 종이 일기의 줄과 커서", .serialized)
struct DiaryRuledPaperTests {
    private let text = "오늘은 친구와 산책을 했다. 바람이 시원해서 기분이 좋았다 😊 그리고 coffee 한 잔 123\n\n두 번째 순간이다. 길게 써서 여러 줄로 넘어가는지 확인해 본다.\n\n지금 쓰는 줄"

    @Test("마지막 줄을 포함한 모든 글줄의 높이가 같다", arguments: [UIContentSizeCategory.large, .extraExtraLarge])
    func everyTextLineHasTheSameHeight(category: UIContentSizeCategory) async throws {
        let (window, view) = try await makeEditor(DiaryDocument(text: text), category: category)
        defer { close(window) }

        let heights = lineFragments(in: view).map(\.height)
        #expect(heights.count > 3)
        #expect(Set(heights).count == 1)
    }

    @Test("커서는 어느 줄에서든 같은 높이로 글자 높이에 맞춰 놓인다")
    func caretMatchesTheLettersOnEveryLine() async throws {
        let (window, view) = try await makeEditor(DiaryDocument(text: text))
        defer { close(window) }

        let lines = lineFragments(in: view)
        let font = try #require(view.font)
        var carets: [CGRect] = []
        for offset in [0, 30, (text as NSString).length] {
            let position = try #require(view.position(from: view.beginningOfDocument, offset: offset))
            carets.append(view.caretRect(for: position))
        }
        #expect(Set(carets.map(\.height)).count == 1)
        #expect(carets[0].height <= DiaryLineMetrics.glyphHeight(for: font))
        // The caret on the line being written sits like the caret on the first line.
        let firstLine = try #require(lines.first)
        let lastLine = try #require(lines.last)
        #expect(abs((carets[0].minY - firstLine.minY) - (carets[2].minY - lastLine.minY)) < 0.5)
    }

    @Test("사진이 있는 줄은 사진 높이만큼 커지고 다른 글줄은 그대로다")
    func photoLineStillFitsThePhoto() async throws {
        let prefix = "사진 앞 문장\n"
        let document = DiaryDocument(text: prefix + "사진 뒤 문장", photos: [DiaryPhoto(offset: prefix.utf16.count, data: samplePhoto())])
        let (window, view) = try await makeEditor(document)
        defer { close(window) }

        let heights = lineFragments(in: view).map(\.height)
        let textHeight = try #require(heights.first)
        #expect(heights.contains { $0 > textHeight * 3 })
        #expect(heights.filter { $0 <= textHeight * 3 }.allSatisfy { $0 == textHeight })
    }

    private func lineFragments(in view: UITextView) -> [CGRect] {
        var rects: [CGRect] = []
        let layout = view.layoutManager
        layout.enumerateLineFragments(forGlyphRange: NSRange(location: 0, length: layout.numberOfGlyphs)) { rect, _, _, _, _ in
            rects.append(rect)
        }
        return rects
    }

    private func makeEditor(_ document: DiaryDocument, category: UIContentSizeCategory = .large) async throws -> (UIWindow, UITextView) {
        let state = RuledPaperState(document)
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 402, height: 874)
        let host = UIHostingController(rootView: AnyView(
            ScrollView {
                DiaryTextView(document: Binding(get: { state.document }, set: { state.document = $0 }),
                              isFocused: .constant(false), minimumHeight: 260, showsRules: true)
                    .padding(.horizontal, 30)
            }
        ))
        host.traitOverrides.preferredContentSizeCategory = category
        window.rootViewController = host
        window.isHidden = false
        try await Task.sleep(for: .milliseconds(500))
        return (window, try #require(textView(in: host.view)))
    }

    private func close(_ window: UIWindow) {
        window.isHidden = true
        window.rootViewController = nil
    }

    private func textView(in view: UIView) -> UITextView? {
        (view as? UITextView) ?? view.subviews.lazy.compactMap { textView(in: $0) }.first
    }

    private func samplePhoto() -> Data {
        UIGraphicsImageRenderer(size: CGSize(width: 800, height: 600)).jpegData(withCompressionQuality: 0.8) { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 800, height: 600))
        }
    }
}
