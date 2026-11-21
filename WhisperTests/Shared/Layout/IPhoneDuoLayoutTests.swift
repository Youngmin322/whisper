import Observation
import SwiftUI
import Testing
import UIKit
@testable import Whisper

@MainActor
@Suite("iPhone Duo 접기·펼치기", .serialized)
struct IPhoneDuoLayoutTests {
    @Test("펼친 화면처럼 가로·세로가 모두 넓을 때만 넓은 레이아웃을 쓴다")
    func layoutFollowsSizeClasses() {
        // 접힌 외부 화면(세로)과 일반 iPhone
        #expect(WhisperLayoutMode.resolve(idiom: .phone, horizontalSizeClass: .compact, verticalSizeClass: .regular) == .compact)
        // 접힌 외부 화면(가로)
        #expect(WhisperLayoutMode.resolve(idiom: .phone, horizontalSizeClass: .compact, verticalSizeClass: .compact) == .compact)
        // 큰 iPhone 가로: 넓지만 낮아서 기존 흐름 유지
        #expect(WhisperLayoutMode.resolve(idiom: .phone, horizontalSizeClass: .regular, verticalSizeClass: .compact) == .compact)
        // 펼친 내부 화면
        #expect(WhisperLayoutMode.resolve(idiom: .phone, horizontalSizeClass: .regular, verticalSizeClass: .regular) == .workspace)
        // iPad는 창 크기와 관계없이 기존처럼 작업 공간
        #expect(WhisperLayoutMode.resolve(idiom: .pad, horizontalSizeClass: .compact, verticalSizeClass: .regular) == .workspace)
    }

    @Test("저장하거나 닫은 편집기는 다시 열지 않고, 화면이 바뀌며 사라진 편집기만 이어 연다")
    func trackerOnlyHandsOffOpenEditors() {
        let tracker = WritingSessionTracker()
        let draftID = UUID()
        let token = UUID()
        let now = Date.now

        tracker.begin(.moment(draftID), token: token)
        tracker.end(token: token)
        tracker.suspend(token: token, now: now)
        #expect(tracker.takeHandoff(now: now) == nil)

        tracker.begin(.journal(draftID), token: token)
        #expect(tracker.takeHandoff(now: now) == .journal(draftID))

        tracker.begin(.journal(draftID), token: token)
        tracker.suspend(token: token, now: now)
        #expect(tracker.takeHandoff(now: now.addingTimeInterval(WritingSessionTracker.handoffWindow + 1)) == nil)

        tracker.begin(.journal(draftID), token: token)
        tracker.suspend(token: token, now: now)
        #expect(tracker.takeHandoff(now: now.addingTimeInterval(0.2)) == .journal(draftID))
        #expect(tracker.takeHandoff(now: now.addingTimeInterval(0.3)) == nil)
    }

    @Test("이전 편집기가 늦게 사라져도 새 레이아웃에서 다시 연 편집기를 지우지 않는다")
    func lateDisappearanceKeepsTheReopenedEditor() {
        let tracker = WritingSessionTracker()
        let draftID = UUID()
        let oldEditor = UUID()
        let newEditor = UUID()

        tracker.begin(.moment(draftID), token: oldEditor)
        tracker.begin(.moment(draftID), token: newEditor)
        tracker.suspend(token: oldEditor)
        #expect(tracker.takeHandoff() == .moment(draftID))
    }

    @Test("순간을 쓰던 화면이 사라져도 쓰던 문장 그대로 다시 열 수 있다")
    func disappearingEditorLeavesItsDraftForTheNextLayout() async throws {
        let store = RecordStore(isStoredInMemoryOnly: true)
        let tracker = WritingSessionTracker()
        let draft = RecordDraft(content: "펼치기 전에 쓰던 문장", emotion: "기쁨")
        let model = EditorVisibility()
        let (window, _) = try makeHost(
            EditorHarness(model: model, draft: draft, store: store)
                .environment(\.writingSessionTracker, tracker)
        )
        defer { close(window) }
        try await settle()

        model.isEditorVisible = false
        try await settle()

        let session = try #require(tracker.takeHandoff())
        #expect(session == .moment(draft.id))
        guard case .moment(let resumed)? = store.writingDraftStore.resume(for: session) else {
            Issue.record("이어 열 초안을 찾지 못했어요")
            return
        }
        #expect(resumed.content == "펼치기 전에 쓰던 문장")
        #expect(resumed.emotion == "기쁨")
    }

    @Test("펼치면 작업 공간으로, 접으면 한 화면 흐름으로 바뀐다")
    func mainViewSwitchesLayoutWithSizeClass() async throws {
        let store = RecordStore(isStoredInMemoryOnly: true)
        let (window, host) = try makeHost(MainTabView(recordStore: store))
        defer { close(window) }

        host.traitOverrides.horizontalSizeClass = .compact
        host.traitOverrides.verticalSizeClass = .regular
        try await settle()
        #expect(!containsTabBarController(host))

        host.traitOverrides.horizontalSizeClass = .regular
        host.traitOverrides.verticalSizeClass = .regular
        try await settle()
        #expect(containsTabBarController(host))

        host.traitOverrides.horizontalSizeClass = .compact
        try await settle()
        #expect(!containsTabBarController(host))
    }

    private func containsTabBarController(_ controller: UIViewController) -> Bool {
        controller is UITabBarController || controller.children.contains { containsTabBarController($0) }
    }

    private func makeHost<V: View>(_ root: V) throws -> (UIWindow, UIHostingController<AnyView>) {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 466, height: 678)
        let host = UIHostingController(rootView: AnyView(root.environment(\.locale, Locale(identifier: "ko_KR"))))
        window.rootViewController = host
        window.isHidden = false
        return (window, host)
    }

    private func close(_ window: UIWindow) {
        window.isHidden = true
        window.rootViewController = nil
    }

    private func settle() async throws { try await Task.sleep(for: .milliseconds(500)) }
}

@Observable
private final class EditorVisibility {
    var isEditorVisible = true
}

private struct EditorHarness: View {
    let model: EditorVisibility
    @State var draft: RecordDraft
    let store: RecordStore

    var body: some View {
        if model.isEditorVisible {
            QuickRecordView(draft: $draft, draftStore: store.writingDraftStore, onSave: { false })
        } else {
            Color.clear
        }
    }
}
