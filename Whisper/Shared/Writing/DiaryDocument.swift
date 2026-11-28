import Foundation

/// Photo offsets use UTF-16, the same coordinates as the native text editor.
struct DiaryPhoto: Codable, Equatable, Identifiable {
    /// A caption is one short line under the photo, so it fits the paper frame.
    static let captionLimit = 30

    var id = UUID()
    var offset: Int
    var data: Data?
    var sourceRecordID: UUID?
    /// The writer's own line for this photo. Optional, so documents saved before captions
    /// could be written (and 2.2.0 documents, where it held the moment's title) still decode.
    var caption: String?

    /// One line, trimmed and cut to `captionLimit` characters. Empty means no caption.
    static func normalizedCaption(_ value: String?) -> String? {
        guard let value else { return nil }
        let line = value.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return line.isEmpty ? nil : String(line.prefix(captionLimit))
    }
}

struct DiaryDocument: Codable, Equatable {
    var text: String
    var photos: [DiaryPhoto] = []

    static func moment(text: String, photoData: Data?, caption: String? = nil) -> Self {
        Self(text: text, photos: photoData.map {
            [DiaryPhoto(offset: text.utf16.count, data: $0, caption: caption)]
        } ?? [])
    }

    var withoutPhotoData: Self {
        var copy = self
        copy.photos = photos.map { var photo = $0; photo.data = nil; return photo }
        return copy
    }

    var photoSnapshot: Self {
        Self(text: "", photos: photos.map { photo in
            var snapshot = photo
            snapshot.offset = 0
            snapshot.caption = nil
            snapshot.sourceRecordID = nil
            return snapshot
        })
    }

    func restoringPhotos(from snapshot: Self) -> Self {
        var copy = self
        let data = Dictionary(snapshot.photos.map { ($0.id, $0.data) }, uniquingKeysWith: { first, _ in first })
        copy.photos = photos.map { var photo = $0; photo.data = data[photo.id] ?? nil; return photo }
        return copy
    }

    /// Writes, changes or (with nil or blank text) removes one photo's caption.
    mutating func setCaption(_ caption: String?, forPhoto id: UUID) {
        guard let index = photos.firstIndex(where: { $0.id == id }) else { return }
        photos[index].caption = DiaryPhoto.normalizedCaption(caption)
    }

    mutating func append(_ document: Self) {
        let separator = text.isEmpty || document.text.isEmpty ? "" : "\n\n"
        let start = text.utf16.count + separator.utf16.count
        text += separator + document.text
        photos += document.photos.map { var photo = $0; photo.offset += start; return photo }
    }

    func validOffset(_ offset: Int) -> Int {
        let units = Array(text.utf16)
        var value = min(max(0, offset), units.count)
        if value > 0, value < units.count, (0xDC00...0xDFFF).contains(units[value]) { value -= 1 }
        return value
    }

    func encoded() -> Data? { try? JSONEncoder().encode(self) }

    static func decode(_ data: Data?) -> Self? {
        data.flatMap { try? JSONDecoder().decode(Self.self, from: $0) }
    }
}

extension RecordDraft {
    /// Captions belong to each photo. They are no longer overwritten with the moment's title;
    /// a draft saved before captions existed, with only a raw photo, still shows its title as before.
    var diaryDocument: DiaryDocument {
        var value = document ?? .moment(text: content, photoData: photoData, caption: title.isEmpty ? nil : title)
        if document == nil, !value.photos.isEmpty { value.photos[0].id = id }
        value.text = content
        if let photoData {
            if value.photos.isEmpty { value.photos = [DiaryPhoto(offset: content.utf16.count, data: photoData)] }
            value.photos[0].data = photoData
        } else { value.photos = [] }
        return value
    }

    mutating func setPhotoCaption(_ caption: String?, id: UUID) {
        var value = diaryDocument
        value.setCaption(caption, forPhoto: id)
        setDiaryDocument(value)
    }

    mutating func attachPhoto(_ data: Data?, at offset: Int) {
        var value = diaryDocument
        if let data {
            if value.photos.isEmpty {
                value.photos = [DiaryPhoto(offset: value.validOffset(offset), data: data)]
            } else { value.photos[0].data = data }
        } else { value.photos = [] }
        setDiaryDocument(value)
    }

    mutating func setDiaryDocument(_ value: DiaryDocument) {
        content = value.text
        photoData = value.photos.first?.data
        document = value
    }

    mutating func appendPhotos(_ images: [Data], at offset: Int) {
        guard !images.isEmpty else { return }
        var value = diaryDocument
        let position = value.validOffset(offset)
        value.photos += images.map { DiaryPhoto(offset: position, data: $0) }
        value.photos.sort { $0.offset < $1.offset }
        setDiaryDocument(value)
    }

    mutating func removePhoto(id: UUID) {
        var value = diaryDocument
        value.photos.removeAll { $0.id == id }
        setDiaryDocument(value)
    }

    mutating func removeAllPhotos() {
        var value = diaryDocument
        value.photos.removeAll()
        setDiaryDocument(value)
    }
}
