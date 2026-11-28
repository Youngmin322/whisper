import Foundation
import SwiftData
import Testing
import UIKit
@testable import Whisper

/// Captions live in the diary document (`DiaryPhoto.caption`), which already existed as an
/// optional field in 2.2.0. No SwiftData schema change: these tests pin that old data still opens.
@MainActor
@Suite("사진별 한 줄(캡션)", .serialized)
struct PhotoCaptionTests {
    @Test("캡션 칸이 없던 예전 문서도 그대로 읽히고, 쓴 캡션은 다시 읽힌다")
    func decodesDocumentsWithoutCaptions() throws {
        let id = UUID()
        let json = #"{"text":"오늘","photos":[{"id":"\#(id.uuidString)","offset":2,"data":"AQID"}]}"#
        let document = try #require(DiaryDocument.decode(Data(json.utf8)))
        #expect(document.photos.map(\.caption) == [nil])
        #expect(document.photos.first?.data == Data([1, 2, 3]))
        #expect(document.photos.first?.offset == 2)

        var changed = document
        changed.setCaption("  바다 앞에서\n둘이서  ", forPhoto: id)
        #expect(changed.photos.first?.caption == "바다 앞에서 둘이서")
        #expect(DiaryDocument.decode(changed.encoded()) == changed)

        let before = changed
        changed.setCaption("다른 사진", forPhoto: UUID())
        #expect(changed == before, "An unknown photo changes nothing")
        changed.setCaption("   ", forPhoto: id)
        #expect(changed.photos.first?.caption == nil, "Blank text removes the caption")
    }

    @Test("캡션은 한 줄, 최대 30자이고 비우면 없음이다")
    func normalizesCaptions() {
        #expect(DiaryPhoto.captionLimit == 30)
        #expect(DiaryPhoto.normalizedCaption(nil) == nil)
        #expect(DiaryPhoto.normalizedCaption(" \n ") == nil)
        #expect(DiaryPhoto.normalizedCaption("첫째\r\n둘째") == "첫째 둘째")
        #expect(DiaryPhoto.normalizedCaption(String(repeating: "가", count: 40)) == String(repeating: "가", count: 30))
        #expect(DiaryPhoto.normalizedCaption("👨‍👩‍👧 가족")?.count == 4, "Counts characters, not UTF-16 units")
    }

    @Test("순간 초안은 사진마다 따로 캡션을 쓰고, 제목을 바꿔도 덮어쓰지 않는다")
    func momentDraftKeepsCaptionsPerPhoto() throws {
        var draft = RecordDraft(title: "산책", content: "공원에서", emotion: "기쁨")
        draft.appendPhotos([Data([1]), Data([2])], at: 4)
        let ids = draft.diaryDocument.photos.map(\.id)
        #expect(draft.diaryDocument.photos.map(\.caption) == [nil, nil], "New photos start without a caption")

        draft.setPhotoCaption("첫 장", id: ids[0])
        draft.setPhotoCaption("둘째 장", id: ids[1])
        draft.title = "다른 제목"
        #expect(draft.diaryDocument.photos.map(\.caption) == ["첫 장", "둘째 장"])

        draft.setPhotoCaption(nil, id: ids[0])
        #expect(draft.diaryDocument.photos.map(\.caption) == [nil, "둘째 장"])
        draft.removePhoto(id: ids[0])
        #expect(draft.diaryDocument.photos.map(\.caption) == ["둘째 장"])
        #expect(draft.photoData == Data([2]))
    }

    @Test("문서 없이 사진만 있던 예전 초안은 예전처럼 제목이 사진 아래에 보인다")
    func legacyDraftStillShowsTitle() {
        let draft = RecordDraft(title: "예전 초안", content: "본문", emotion: "기쁨", photoData: Data([9]))
        #expect(draft.diaryDocument.photos.map(\.caption) == ["예전 초안"])
        #expect(draft.diaryDocument.photos.map(\.data) == [Data([9])])
    }

    @Test("작성 초안을 다시 열어도 사진별 캡션과 사진이 함께 복구된다")
    func draftRecoveryKeepsCaptions() throws {
        let container = try ModelContainer(for: Schema(versionedSchema: WhisperSchemaV7.self),
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        var moment = RecordDraft(content: "두 장의 순간", emotion: "기쁨")
        moment.appendPhotos([Data([1]), Data([2])], at: 0)
        moment.setPhotoCaption("왼쪽", id: moment.diaryDocument.photos[0].id)
        moment.setPhotoCaption("오른쪽", id: moment.diaryDocument.photos[1].id)
        var journal = JournalWritingDraft(day: JournalDay(date: Date(timeIntervalSince1970: 1_800_000_000)),
                                          existing: nil, records: [])
        journal.body = "일기"
        journal.document = .moment(text: journal.body, photoData: Data([3]))
        journal.setPhotoCaption("일기 속 사진", id: try #require(journal.document?.photos.first?.id))

        let store = WritingDraftStore(context: context)
        #expect(store.save(moment))
        #expect(store.save(journal))

        let reopened = WritingDraftStore(context: context)
        let restoredMoment = try #require(reopened.momentDrafts.first)
        #expect(restoredMoment == moment)
        #expect(restoredMoment.diaryDocument.photos.map(\.caption) == ["왼쪽", "오른쪽"])
        #expect(restoredMoment.diaryDocument.photos.map(\.data) == [Data([1]), Data([2])])
        let restoredJournal = try #require(reopened.journalDrafts.first)
        #expect(restoredJournal.document?.photos.map(\.caption) == ["일기 속 사진"])
        #expect(restoredJournal.document?.photos.map(\.data) == [Data([3])])
    }

    @Test("2.2.0(V7) 디스크 저장소: 캡션 없는 사진과 예전 캡션이 그대로 보이고, 새로 쓴 캡션은 재실행 뒤에도 남는다")
    func openingA220StoreKeepsEveryPhoto() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PhotoCaptions-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let storeURL = directory.appending(path: "default.store")
        let schema = Schema(versionedSchema: WhisperSchemaV7.self)
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let day = JournalDay(date: date)
        // Moments on another day, so opening this day's diary does not pull them in.
        let earlier = date.addingTimeInterval(-3 * 86_400)

        // A moment saved by 2.2.0: every photo carried the moment's title as its caption.
        // IDs are kept apart: the model objects die with the 2.2.0 container below.
        let titledID = UUID(), plainID = UUID(), legacyID = UUID()
        let titled = WhisperRecord(id: titledID, title: "바닷가", content: "파도", createdAt: earlier, emotion: "기쁨", photoData: Data([1]))
        var titledDocument = DiaryDocument(text: "파도")
        titledDocument.photos = [DiaryPhoto(offset: 2, data: Data([1]), caption: "바닷가"),
                                 DiaryPhoto(offset: 2, data: Data([2]), caption: "바닷가")]
        // A moment whose stored document has no caption key at all.
        let plain = WhisperRecord(id: plainID, title: "골목", content: "저녁", createdAt: date, emotion: "평온", photoData: Data([3]))
        let plainIDs = [UUID(), UUID()]
        let plainJSON = #"{"text":"저녁","photos":[{"id":"\#(plainIDs[0])","offset":2,"data":"Aw=="},{"id":"\#(plainIDs[1])","offset":2,"data":"BA=="}]}"#
        // A moment from before diary documents: one raw photo, no stored document.
        let legacy = WhisperRecord(id: legacyID, title: "예전 순간", content: "옛날", createdAt: earlier, emotion: "기쁨", photoData: Data([5]))
        // A diary page whose photos have no caption key.
        let journalID = UUID()
        let journalPhotoID = UUID()
        let journalJSON = #"{"text":"하루","photos":[{"id":"\#(journalPhotoID)","offset":2,"data":"Bg==","sourceRecordID":"\#(plainID)"}]}"#
        do {
            let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: storeURL, cloudKitDatabase: .none))
            let context = container.mainContext
            [titled, plain, legacy].forEach(context.insert)
            context.insert(DiaryPage(storageKey: "moment:\(titledID.uuidString)", documentData: try #require(titledDocument.encoded())))
            context.insert(DiaryPage(storageKey: "moment:\(plainID.uuidString)", documentData: Data(plainJSON.utf8)))
            context.insert(DailyJournal(id: journalID, dayKey: day.key, date: day.date, title: "기존 일기", body: "하루",
                                        reflection: "", sourceRecordIDs: [plainID]))
            context.insert(DiaryPage(storageKey: "journal:\(journalID.uuidString)", documentData: Data(journalJSON.utf8)))
            try context.save()
        }

        let configuration = ModelConfiguration(schema: schema, url: storeURL, cloudKitDatabase: .none)
        do {
            let store = RecordStore(configuration: configuration)
            #expect(store.isPersistenceAvailable)
            let titledRecord = try #require(store.record(withID: titledID))
            #expect(store.diaryDocument(for: titledRecord).photos.map(\.caption) == ["바닷가", "바닷가"])
            #expect(store.diaryDocument(for: titledRecord).photos.map(\.data) == [Data([1]), Data([2])])
            let plainRecord = try #require(store.record(withID: plainID))
            #expect(store.diaryDocument(for: plainRecord).photos.map(\.caption) == [nil, nil])
            #expect(store.diaryDocument(for: plainRecord).photos.map(\.data) == [Data([3]), Data([4])])
            let legacyRecord = try #require(store.record(withID: legacyID))
            #expect(store.diaryDocument(for: legacyRecord).photos.map(\.caption) == ["예전 순간"])
            #expect(store.diaryDocument(for: legacyRecord).photos.map(\.data) == [Data([5])])
            let journal = try #require(store.journals.first { $0.id == journalID })
            #expect(store.diaryDocument(for: journal).photos.map(\.caption) == [nil])
            #expect(store.diaryDocument(for: journal).photos.map(\.data) == [Data([6])])

            // Write a caption on the second photo of the moment and on the diary photo.
            var edit = RecordDraft(title: plainRecord.title, content: plainRecord.content, emotion: plainRecord.emotion,
                                   photoData: plainRecord.photoData, document: store.diaryDocument(for: plainRecord),
                                   existingRecordID: plainRecord.id)
            edit.setPhotoCaption("둘째 사진", id: plainIDs[1])
            #expect(store.saveMomentEditDraft(edit) != nil)
            var journalDraft = store.prepareJournalDraft(
                JournalWritingDraft(day: day, existing: journal, records: store.records), existing: journal)
            journalDraft.setPhotoCaption("일기 사진", id: journalPhotoID)
            #expect(store.saveJournalDraft(journalDraft) != nil)
        }

        let reopened = RecordStore(configuration: configuration)
        let plainRecord = try #require(reopened.record(withID: plainID))
        #expect(reopened.diaryDocument(for: plainRecord).photos.map(\.caption) == [nil, "둘째 사진"])
        #expect(reopened.diaryDocument(for: plainRecord).photos.map(\.data) == [Data([3]), Data([4])])
        let titledRecord = try #require(reopened.record(withID: titledID))
        #expect(reopened.diaryDocument(for: titledRecord).photos.map(\.caption) == ["바닷가", "바닷가"])
        let journal = try #require(reopened.journals.first { $0.id == journalID })
        #expect(reopened.diaryDocument(for: journal).photos.map(\.caption) == ["일기 사진"])
        #expect(reopened.diaryDocument(for: journal).photos.map(\.data) == [Data([6])])
        #expect(reopened.writingDraftStore.count == 0)
    }

    @Test("VoiceOver 라벨에 캡션이 들어가고, 편집 화면에서는 캡션 자리에 안내가 보인다")
    func accessibilityAndHint() throws {
        let photo = DiaryPhoto(offset: 0, data: samplePhoto(), caption: "같이 걸은 길")
        #expect(DiaryPhotoAttachment.label(for: photo).contains("같이 걸은 길"))
        #expect(DiaryPhotoViewer.imageLabel(caption: "같이 걸은 길").contains("같이 걸은 길"))
        #expect(!DiaryPhotoViewer.imageLabel(caption: nil).isEmpty)

        var bare = photo
        bare.caption = nil
        let reading = try #require(DiaryPhotoRenderer.render(bare, width: 320))
        let editing = try #require(DiaryPhotoRenderer.render(bare, width: 320, showsCaptionHint: true))
        let captioned = try #require(DiaryPhotoRenderer.render(photo, width: 320, showsCaptionHint: true))
        #expect(editing.size.height > reading.size.height, "Editors leave room for the hint")
        #expect(captioned.size.height == editing.size.height)
    }

    private func samplePhoto() -> Data {
        UIGraphicsImageRenderer(size: CGSize(width: 80, height: 60)).jpegData(withCompressionQuality: 0.8) { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 80, height: 60))
        }
    }
}
