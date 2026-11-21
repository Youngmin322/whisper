import SwiftUI

/// A writing screen that is open on screen. Drafts keep a stable id, so the id
/// is enough to reopen the same text in another layout.
enum WritingSession: Hashable {
    case moment(UUID)
    case journal(UUID)
}

/// The draft a layout reopens after folding or unfolding iPhone Duo.
enum WritingResume: Identifiable {
    case moment(RecordDraft)
    case journal(JournalWritingDraft)

    var id: UUID {
        switch self {
        case .moment(let draft): draft.id
        case .journal(let draft): draft.id
        }
    }
}

/// Remembers which editor is open so a layout change can reopen it.
///
/// Editors already save every change to `WritingDraftStore`, so no text depends
/// on this object. It only answers *which* draft was on screen when the old
/// layout went away.
final class WritingSessionTracker {
    /// The old layout's editors may disappear just before the layout change is observed.
    static let handoffWindow: TimeInterval = 1

    private var active: (token: UUID, session: WritingSession)?
    private var suspended: (session: WritingSession, date: Date)?

    func begin(_ session: WritingSession, token: UUID) {
        active = (token, session)
        suspended = nil
    }

    func end(token: UUID) {
        if active?.token == token { active = nil }
    }

    func suspend(token: UUID, now: Date = .now) {
        guard let active, active.token == token else { return }
        suspended = (active.session, now)
        self.active = nil
    }

    /// The session to reopen after a layout change, consumed once.
    func takeHandoff(now: Date = .now) -> WritingSession? {
        defer { suspended = nil }
        if let active { return active.session }
        if let suspended, now.timeIntervalSince(suspended.date) <= Self.handoffWindow {
            return suspended.session
        }
        return nil
    }
}

extension WritingDraftStore {
    func resume(for session: WritingSession) -> WritingResume? {
        switch session {
        case .moment(let id):
            (momentDrafts + momentEditDrafts).first { $0.id == id }.map(WritingResume.moment)
        case .journal(let id):
            journalDrafts.first { $0.id == id }.map(WritingResume.journal)
        }
    }
}

extension EnvironmentValues {
    @Entry var writingSessionTracker: WritingSessionTracker?
}

private struct WritingSessionModifier: ViewModifier {
    let session: WritingSession?
    @Environment(\.writingSessionTracker) private var tracker
    @State private var token = UUID()

    func body(content: Content) -> some View {
        content
            .onAppear { update(session) }
            .onChange(of: session) { _, newValue in update(newValue) }
            .onDisappear { tracker?.suspend(token: token) }
    }

    private func update(_ session: WritingSession?) {
        if let session {
            tracker?.begin(session, token: token)
        } else {
            tracker?.end(token: token)
        }
    }
}

extension View {
    /// Marks this editor as open. Pass nil once it saved, discarded or closed its draft.
    func writingSession(_ session: WritingSession?) -> some View {
        modifier(WritingSessionModifier(session: session))
    }
}
