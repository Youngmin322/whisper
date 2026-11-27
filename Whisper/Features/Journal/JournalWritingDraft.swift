import Foundation

struct JournalWritingDraft: Codable, Equatable, Identifiable {
    var id = UUID()
    let day: JournalDay
    let existingJournalID: UUID?
    var title: String
    var body: String
    var sourceRecordIDs: [UUID]
    var representativeEmotion: String?
    var document: DiaryDocument? = nil

    var storageKey: String {
        existingJournalID.map { "journal:edit:\($0.uuidString)" } ?? "journal:new:\(day.key)"
    }

    init(day: JournalDay, existing: DailyJournal?, records: [WhisperRecord]) {
        self.day = day
        existingJournalID = existing?.id
        let composed = JournalDraftComposer.compose(on: day, records: records, existing: existing)
        title = composed.title
        body = composed.body
        sourceRecordIDs = composed.sourceRecordIDs
        representativeEmotion = composed.representativeEmotion
    }

    mutating func setPhotoCaption(_ caption: String?, id: UUID) {
        document?.setCaption(caption, forPhoto: id)
    }

    func includingNewMoments(from records: [WhisperRecord], documents: [UUID: DiaryDocument] = [:]) -> Self {
        var resumed = self
        let known = Set(sourceRecordIDs)
        let added = records.filter { day.contains($0.createdAt) && !known.contains($0.id) }
            .sorted { $0.createdAt < $1.createdAt }
        guard !added.isEmpty else { return resumed }
        if var document {
            for record in added {
                var moment = documents[record.id] ?? DiaryDocument.moment(text: record.content, photoData: record.photoData, caption: record.title)
                moment.photos = moment.photos.map { var photo = $0; photo.sourceRecordID = record.id; return photo }
                document.append(moment)
            }
            resumed.document = document
        }
        resumed.body = [body, added.map(\.content).joined(separator: "\n\n")]
            .filter { !$0.isEmpty }.joined(separator: "\n\n")
        resumed.sourceRecordIDs += added.map(\.id)
        return resumed
    }
}

/// Where a moment's words sit in the diary: the diary is composed from the day's moments, so a moment's
/// text appears as its own paragraph until the writer rewrites it.
enum JournalMomentRange {
    /// The UTF-16 range of `content` in `body`, matched as written, or nil once it was changed.
    static func find(_ content: String, in body: String) -> NSRange? {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let range = (body as NSString).range(of: trimmed)
        return range.location == NSNotFound ? nil : range
    }
}
