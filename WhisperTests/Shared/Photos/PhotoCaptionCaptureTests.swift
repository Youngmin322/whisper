import Foundation
import SwiftUI
import Testing
import UIKit
@testable import Whisper

/// Screenshots of writing and reading photo captions. Runs only when `WHISPER_SCREENSHOT_DIR` is set
/// (pass `TEST_RUNNER_WHISPER_SCREENSHOT_DIR=<folder>` to xcodebuild).
@MainActor
@Suite("사진 캡션 화면 캡처", .serialized,
       .enabled(if: ProcessInfo.processInfo.environment["WHISPER_SCREENSHOT_DIR"] != nil))
struct PhotoCaptionCaptureTests {
    private let size = CGSize(width: 393, height: 852)

    @Test("감정 기록과 일기에서 사진별 캡션을 쓰고 보는 화면", arguments: [DynamicTypeSize.large, .accessibility3])
    func captureCaptionScreens(typeSize: DynamicTypeSize) async throws {
        let suffix = typeSize == .large ? "" : "-ax3"
        let store = RecordStore(isStoredInMemoryOnly: true)

        // 1. Writing a moment: the first photo still shows the hint, the second already has a line.
        var draft = RecordDraft(title: "퇴근길", content: "노을이 예뻐서 한참 서 있었다.", emotion: "기쁨")
        draft.appendPhotos([samplePhoto(.sunset), samplePhoto(.leaves)], at: draft.content.utf16.count)
        let ids = draft.diaryDocument.photos.map(\.id)
        draft.setPhotoCaption("골목에 떨어진 은행잎", id: ids[1])
        let state = DraftHolder(draft)
        try await capture(QuickRecordView(draft: Binding(get: { state.draft }, set: { state.draft = $0 }),
                                          draftStore: store.writingDraftStore, onSave: { false }),
                          typeSize: typeSize, name: "1-moment-writing\(suffix)")

        // 2. The caption editor opened from the first photo, with a line being written.
        let first = try #require(state.draft.diaryDocument.photos.first)
        var written = first
        written.caption = "다리 위에서 본 노을"
        try await capture(DiaryPhotoViewer(photo: written, onDelete: {}, onCaptionChange: { _ in }),
                          typeSize: typeSize, name: "2-caption-editor\(suffix)")

        // 3. Reading the saved moment: each photo shows its own line.
        state.draft.setPhotoCaption("다리 위에서 본 노을", id: first.id)
        let record = try #require(store.saveMomentDraft(state.draft))
        try await capture(NavigationStack { RecordDetailView(record: record, recordStore: store) },
                          typeSize: typeSize, name: "3-moment-reading\(suffix)")

        // 4. A photo opened from a reading screen shows its caption under it.
        let saved = try #require(store.diaryDocument(for: record).photos.first)
        try await capture(DiaryPhotoViewer(photo: saved), typeSize: typeSize, name: "4-photo-reading\(suffix)")

        // 5. A diary built from that moment; one photo gets a diary-only caption.
        var journalDraft = store.prepareJournalDraft(
            JournalWritingDraft(day: JournalDay(date: record.createdAt), existing: nil, records: [record]), existing: nil)
        journalDraft.title = "따뜻했던 하루"
        journalDraft.setPhotoCaption("오늘의 하늘", id: try #require(journalDraft.document?.photos.first?.id))
        let journal = try #require(store.saveJournalDraft(journalDraft))
        try await capture(NavigationStack { JournalEditorView(journal: journal, recordStore: store) },
                          typeSize: typeSize, name: "5-journal-writing\(suffix)")
        try await capture(NavigationStack { JournalDetailView(journalID: journal.id, recordStore: store) },
                          typeSize: typeSize, name: "6-journal-reading\(suffix)")
    }

    // MARK: Helpers

    @Observable final class DraftHolder {
        var draft: RecordDraft
        init(_ draft: RecordDraft) { self.draft = draft }
    }

    private func capture<V: View>(_ view: V, typeSize: DynamicTypeSize, name: String) async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size)
        window.overrideUserInterfaceStyle = .light
        window.rootViewController = UIHostingController(rootView: AnyView(
            view.tint(Color.whisperAccent).environment(\.dynamicTypeSize, typeSize)))
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
            scene.windows.first { !$0.isHidden }?.makeKey()
        }
        try await Task.sleep(for: .milliseconds(900))
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        let directory = try #require(ProcessInfo.processInfo.environment["WHISPER_SCREENSHOT_DIR"])
        let url = URL(fileURLWithPath: directory, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try #require(image.pngData()).write(to: url.appending(path: "\(name).png"))
    }

    private enum Scene { case sunset, leaves }

    /// Drawn sample photos; no real photos go into the test bundle.
    private func samplePhoto(_ scene: Scene) -> Data {
        UIGraphicsImageRenderer(size: CGSize(width: 800, height: 600)).jpegData(withCompressionQuality: 0.85) { renderer in
            let context = renderer.cgContext
            let colors: [UIColor] = scene == .sunset
                ? [UIColor(red: 0.98, green: 0.72, blue: 0.47, alpha: 1), UIColor(red: 0.55, green: 0.45, blue: 0.68, alpha: 1)]
                : [UIColor(red: 0.96, green: 0.86, blue: 0.52, alpha: 1), UIColor(red: 0.62, green: 0.55, blue: 0.42, alpha: 1)]
            let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                      colors: colors.map(\.cgColor) as CFArray, locations: [0, 1])!
            context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: 600), options: [])
            if scene == .sunset {
                UIColor(red: 1, green: 0.9, blue: 0.7, alpha: 1).setFill()
                context.fillEllipse(in: CGRect(x: 330, y: 260, width: 140, height: 140))
                UIColor(red: 0.3, green: 0.27, blue: 0.4, alpha: 1).setFill()
                context.fill(CGRect(x: 0, y: 420, width: 800, height: 180))
            } else {
                UIColor(red: 0.93, green: 0.73, blue: 0.2, alpha: 1).setFill()
                for index in 0..<14 {
                    let x = CGFloat((index * 137) % 760), y = CGFloat(300 + (index * 53) % 260)
                    context.fillEllipse(in: CGRect(x: x, y: y, width: 46, height: 30))
                }
            }
        }
    }
}
