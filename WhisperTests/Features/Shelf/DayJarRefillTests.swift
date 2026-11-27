import Foundation
import Testing
@testable import Whisper

/// A day already sealed, then one more moment the same day: it goes into the same jar.
@MainActor
@Suite("닫힌 병에 하나 더 넣기", .serialized)
struct DayJarRefillTests {
    private var calendar: Calendar { JournalDayKey.calendar(timeZone: TimeZone(identifier: "Asia/Seoul")!) }

    @Test("같은 날 새 순간을 남기면 기존 일기에 이어 붙고, 저장해도 일기는 하나, 새 불꽃만 들어간다")
    func refillsTheSameJar() throws {
        let store = RecordStore(isStoredInMemoryOnly: true)
        let morning = ISO8601DateFormatter().date(from: "2026-11-26T09:00:00+09:00")!
        let day = JournalDay(date: morning, calendar: calendar)
        let first = try #require(store.addAndReturn(title: "아침", content: "햇빛이 좋았다", createdAt: morning, emotion: "평온"))
        let second = try #require(store.addAndReturn(title: "점심", content: "국수", createdAt: morning.addingTimeInterval(10_800), emotion: "기쁨"))

        // Sealed once.
        var draft = JournalEditorView.makeDraft(day: day, recordStore: store)
        draft.title = "따뜻한 하루"
        let sealed = try #require(store.saveJournalDraft(draft))
        #expect(store.uncollectedMoments(on: day).isEmpty)
        #expect(Set(sealed.sourceRecordIDs) == [first.id, second.id])

        // A moment recorded after the jar was closed shows on the home field again.
        let later = try #require(store.addAndReturn(title: "밤", content: "산책하다 별을 봤다", createdAt: morning.addingTimeInterval(43_200), emotion: "기쁨"))
        let field = store.uncollectedMoments(on: day)
        #expect(field.map(\.id) == [later.id])
        #expect(store.journal(on: day)?.id == sealed.id)

        // Wrapping up again opens the same diary with the new moment appended.
        let refill = JournalEditorView.makeDraft(day: day, recordStore: store)
        #expect(refill.existingJournalID == sealed.id)
        #expect(refill.title == "따뜻한 하루")
        #expect(refill.sourceRecordIDs == [first.id, second.id, later.id])
        #expect(refill.body.hasPrefix(sealed.body))
        #expect(refill.body.hasSuffix("산책하다 별을 봤다"))

        let saved = try #require(store.saveJournalDraft(refill))
        #expect(saved.id == sealed.id, "Still one diary")
        #expect(store.journals.filter { $0.civilDayKey == day.key }.count == 1)
        #expect(store.uncollectedMoments(on: day).isEmpty)

        // Only the new flame goes in; the two already sealed stay where they were.
        let sealing = try #require(DayJarSealingRequest.make(journal: saved, day: day, field: field, recordStore: store))
        #expect(sealing.records.map(\.id) == [later.id])
        #expect(sealing.existing.map(\.id) == [first.id, second.id])
        #expect(sealing.label.line == "따뜻한 하루")

        let jar = try #require(DayJarShelf.jars(records: store.records, journals: store.journals, calendar: calendar).first)
        #expect(jar.flames.map(\.id) == [first.id, second.id, later.id])
    }

    @Test("저장하지 않고 나오면 담기는 없다")
    func noSealingWithoutNewFlames() throws {
        let store = RecordStore(isStoredInMemoryOnly: true)
        let morning = ISO8601DateFormatter().date(from: "2026-11-26T09:00:00+09:00")!
        let day = JournalDay(date: morning, calendar: calendar)
        _ = try #require(store.addAndReturn(title: "아침", content: "햇빛", createdAt: morning, emotion: "평온"))
        let journal = try #require(store.saveJournalDraft(JournalEditorView.makeDraft(day: day, recordStore: store)))
        #expect(DayJarSealingRequest.make(journal: journal, day: day, field: [], recordStore: store) == nil)
    }
}
