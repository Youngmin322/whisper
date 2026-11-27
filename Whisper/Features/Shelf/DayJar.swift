import CoreGraphics
import Foundation

/// One flame sealed in a day's jar: a moment that was gathered into that day's diary.
struct DayJarFlame: Identifiable, Equatable {
    let id: UUID
    let emotion: String?
    let createdAt: Date
    let title: String
    let content: String

    init(id: UUID, emotion: String?, createdAt: Date, title: String = "", content: String = "") {
        self.id = id
        self.emotion = emotion
        self.createdAt = createdAt
        self.title = title
        self.content = content
    }

    init(record: WhisperRecord) {
        self.init(id: record.id, emotion: record.emotion, createdAt: record.createdAt,
                  title: record.title, content: record.content)
    }
}

/// A day sealed in a jar. Nothing new is stored: it is read from the day's diary and its moments.
struct DayJar: Identifiable, Equatable {
    let day: JournalDay
    let journalID: UUID
    let title: String
    let body: String
    /// In the order they were recorded. Moments deleted since are left out.
    let flames: [DayJarFlame]

    var id: String { day.key }

    /// The jar label: the diary title, or the first line of the diary, cut short.
    var labelLine: String { Self.line(title: title, body: body, limit: 12) }

    /// The line VoiceOver reads, a little longer than the label.
    var spokenLine: String { Self.line(title: title, body: body, limit: 20) }

    static func line(title: String, body: String, limit: Int) -> String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let line = trimmed.isEmpty
            ? body.split(whereSeparator: \.isNewline).lazy
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .first { !$0.isEmpty } ?? ""
            : trimmed
        return String(line.prefix(limit)).trimmingCharacters(in: .whitespaces)
    }

    /// Emotion counts, most frequent first; ties keep the order they first appeared in.
    var emotionCounts: [(emotion: String?, count: Int)] {
        var order: [String] = []
        var counts: [String: Int] = [:]
        for flame in flames {
            let key = DayJarEmotion.key(flame.emotion)
            if counts[key] == nil { order.append(key) }
            counts[key, default: 0] += 1
        }
        return order.enumerated()
            .sorted { counts[$0.element]! != counts[$1.element]! ? counts[$0.element]! > counts[$1.element]! : $0.offset < $1.offset }
            .map { (DayJarEmotion.stored($0.element), counts[$0.element]!) }
    }

    func contains(_ emotion: WhisperEmotion) -> Bool {
        flames.contains { DayJarEmotion.matches($0.emotion, emotion) }
    }

    /// Half or more of the flames are joy or calm.
    var isGoodDay: Bool {
        guard !flames.isEmpty else { return false }
        let good = flames.filter { DayJarEmotion.isGood($0.emotion) }.count
        return good * 2 >= flames.count
    }
}

/// Stored emotion values include two older names; these helpers treat them as their current ones.
enum DayJarEmotion {
    static let hard: Set<WhisperEmotion> = [.sadness, .depression, .anxiety, .anger, .tired]

    static func resolve(_ stored: String?) -> WhisperEmotion? {
        switch stored {
        case "차분함": .calm
        case "속상": .sadness
        default: stored.flatMap(WhisperEmotion.init(rawValue:))
        }
    }

    static func matches(_ stored: String?, _ emotion: WhisperEmotion) -> Bool { resolve(stored) == emotion }
    static func isGood(_ stored: String?) -> Bool { [.joy, .calm].contains(resolve(stored)) }
    static func isHard(_ stored: String?) -> Bool { resolve(stored).map(hard.contains) ?? false }

    fileprivate static func key(_ stored: String?) -> String { resolve(stored)?.rawValue ?? stored ?? "" }
    fileprivate static func stored(_ key: String) -> String? { key.isEmpty ? nil : key }

    static func displayName(_ stored: String?) -> String {
        WhisperEmotion.displayName(for: stored)
            ?? String(localized: "감정 미선택", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale)
    }
}

enum DayJarShelf {
    /// Every sealed day, oldest first. A day with more than one diary keeps the first diary's label
    /// and all of their flames.
    static func jars(records: [WhisperRecord], journals: [DailyJournal], calendar: Calendar) -> [DayJar] {
        let recordsByID = Dictionary(records.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let index = JournalArchiveIndex(records: [], journals: journals, calendar: calendar)
        return index.days.compactMap { entry -> DayJar? in
            guard let first = entry.journals.first else { return nil }
            var seen = Set<UUID>()
            let flames = entry.journals.flatMap(\.sourceRecordIDs)
                .filter { seen.insert($0).inserted }
                .compactMap { recordsByID[$0].map { DayJarFlame(record: $0) } }
                .sorted { $0.createdAt < $1.createdAt }
            return DayJar(day: entry.day, journalID: first.id, title: first.title, body: first.body, flames: flames)
        }
        .sorted { $0.day.key < $1.day.key }
    }
}

extension DayJar: Hashable {
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

// MARK: - Words

enum DayJarText {
    /// A Korean subject particle on a word ("기쁨이", "분노가"); other languages keep the word as it is.
    static func subject(_ word: String, languageCode: String = WhisperLocalization.languageCode) -> String {
        guard languageCode == "ko", let last = word.unicodeScalars.last, (0xAC00...0xD7A3).contains(last.value) else { return word }
        return word + ((last.value - 0xAC00) % 28 == 0 ? "가" : "이")
    }

    /// "11월 2일 일요일 병. 기쁨 1개. '첫눈'."
    static func accessibilityLabel(for jar: DayJar, locale: Locale = WhisperLocalization.locale) -> String {
        let date = dayDescription(jar.day, locale: locale)
        var parts = [String(localized: "\(date) 병", bundle: WhisperLocalization.bundle, locale: locale)]
        let emotions = jar.emotionCounts
            .map { String(localized: "\(DayJarEmotion.displayName($0.emotion)) \($0.count)개", bundle: WhisperLocalization.bundle, locale: locale) }
        if !emotions.isEmpty { parts.append(emotions.joined(separator: ", ")) }
        if !jar.spokenLine.isEmpty { parts.append("'\(jar.spokenLine)'") }
        return parts.joined(separator: ". ") + "."
    }

    /// "11월 2일 일요일"
    static func dayDescription(_ day: JournalDay, locale: Locale = WhisperLocalization.locale) -> String {
        day.date.formatted(Date.FormatStyle(locale: locale, calendar: day.calendar, timeZone: day.calendar.timeZone)
            .month(.wide).day().weekday(.wide))
    }

    /// "11월 25일 화" on the jar label.
    static func labelDate(_ day: JournalDay, locale: Locale = WhisperLocalization.locale) -> String {
        day.date.formatted(Date.FormatStyle(locale: locale, calendar: day.calendar, timeZone: day.calendar.timeZone)
            .month(.abbreviated).day().weekday(.abbreviated))
    }
}

// MARK: - The jar taken out at the front of the shelf

enum FeaturedJarKind: CaseIterable, Equatable {
    case yearAgo, monthAgo, weekAgo

    var component: Calendar.Component {
        switch self {
        case .yearAgo: .year
        case .monthAgo: .month
        case .weekAgo: .weekOfYear
        }
    }

    var title: String {
        switch self {
        case .yearAgo: String(localized: "1년 전 오늘", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale)
        case .monthAgo: String(localized: "한 달 전 오늘", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale)
        case .weekAgo: String(localized: "지난주 오늘", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale)
        }
    }
}

enum FeaturedJar {
    /// A year ago, else a month ago, else a week ago: the first of those days that has a jar.
    /// A day that does not exist (Feb 29 a year later, Mar 31 a month earlier) becomes the last day of that month.
    static func pick(today: JournalDay, jars: [DayJar]) -> (kind: FeaturedJarKind, jar: DayJar)? {
        let byKey = Dictionary(jars.map { ($0.day.key, $0) }, uniquingKeysWith: { first, _ in first })
        for kind in FeaturedJarKind.allCases {
            guard let date = today.calendar.date(byAdding: kind.component, value: -1, to: today.date) else { continue }
            let key = JournalDay(date: date, calendar: today.calendar).key
            if let jar = byKey[key] { return (kind, jar) }
        }
        return nil
    }
}

// MARK: - "Open a good day?" note

struct GoodDaySuggestion {
    static let interval: TimeInterval = 7 * 86_400
    nonisolated static let recentWindow: TimeInterval = 14 * 86_400

    /// Days opened from the note, with when: "2026-11-10@1795000000,…". Kept short; old entries drop out.
    nonisolated struct RecentlyOpened: Equatable {
        var entries: [String: Date]

        init(entries: [String: Date] = [:]) { self.entries = entries }

        init(storage: String) {
            var entries: [String: Date] = [:]
            for item in storage.split(separator: ",") {
                let parts = item.split(separator: "@")
                guard parts.count == 2, let seconds = TimeInterval(parts[1]) else { continue }
                entries[String(parts[0])] = Date(timeIntervalSince1970: seconds)
            }
            self.entries = entries
        }

        var storage: String {
            entries.sorted { $0.key < $1.key }
                .map { "\($0.key)@\(Int($0.value.timeIntervalSince1970))" }
                .joined(separator: ",")
        }

        func contains(_ key: String, now: Date) -> Bool {
            entries[key].map { now.timeIntervalSince($0) < GoodDaySuggestion.recentWindow } ?? false
        }

        mutating func record(_ key: String, now: Date) {
            entries = entries.filter { now.timeIntervalSince($0.value) < GoodDaySuggestion.recentWindow }
            entries[key] = now
        }
    }

    /// Good days the note may offer: half or more joy and calm, not today, not opened this way in 14 days.
    static func candidates(jars: [DayJar], today: JournalDay, recentlyOpened: RecentlyOpened, now: Date) -> [DayJar] {
        jars.filter { $0.isGoodDay && $0.day.key != today.key && !recentlyOpened.contains($0.day.key, now: now) }
    }

    /// The note shows after a hard feeling was saved, at most once a week, unless turned off.
    static func pick(savedEmotion: String?, jars: [DayJar], today: JournalDay, now: Date,
                     lastSuggestedAt: Date?, isOff: Bool, recentlyOpened: RecentlyOpened,
                     using random: inout some RandomNumberGenerator) -> DayJar? {
        guard DayJarEmotion.isHard(savedEmotion), !isOff else { return nil }
        if let lastSuggestedAt, now.timeIntervalSince(lastSuggestedAt) < interval { return nil }
        return candidates(jars: jars, today: today, recentlyOpened: recentlyOpened, now: now)
            .randomElement(using: &random)
    }
}

// MARK: - Flames floating in a jar

/// Where a flame drifts inside a jar. Pure numbers, so a whole shelf can be drawn from one clock.
struct FloatingFlame {
    /// Seven places inside the jar body, as fractions of the jar's width and height, used in recorded order.
    static let slots: [CGPoint] = [
        CGPoint(x: 0.38, y: 0.66), CGPoint(x: 0.63, y: 0.60), CGPoint(x: 0.50, y: 0.80),
        CGPoint(x: 0.30, y: 0.82), CGPoint(x: 0.70, y: 0.80), CGPoint(x: 0.47, y: 0.44),
        CGPoint(x: 0.66, y: 0.40)
    ]
    /// With a label on the jar, these places sit below it (the upper 20–40% of the body stays clear).
    static let labelledSlots: [CGPoint] = [
        CGPoint(x: 0.36, y: 0.70), CGPoint(x: 0.64, y: 0.66), CGPoint(x: 0.50, y: 0.84),
        CGPoint(x: 0.30, y: 0.86), CGPoint(x: 0.70, y: 0.84), CGPoint(x: 0.42, y: 0.57),
        CGPoint(x: 0.60, y: 0.55)
    ]
    static let maximumShown = 7

    /// Flame size as a share of the jar width.
    static func size(jarWidth: CGFloat, count: Int) -> CGFloat {
        jarWidth * (jarWidth < 60 ? 0.30 : 0.25) * (count >= 5 ? 0.88 : 1)
    }

    /// Each flame keeps its own beat: 3.2–4.8 s, with a phase, both from its ID.
    static func period(for id: UUID) -> TimeInterval { 3.2 + 1.6 * fraction(id, 3) }
    static func phase(for id: UUID) -> Double { fraction(id, 7) }

    struct Pose: Equatable {
        var center: CGPoint
        var rotation: Double
    }

    /// The flame's place at `time`; nil `time` is the still pose (Reduce Motion, paused jars).
    static func pose(index: Int, id: UUID, jarSize: CGSize, hasLabel: Bool, time: TimeInterval?) -> Pose {
        let slot = (hasLabel ? labelledSlots : slots)[index % slots.count]
        let base = CGPoint(x: slot.x * jarSize.width, y: slot.y * jarSize.height)
        let tilt = (fraction(id, 11) - 0.5) * 6 // a fixed lean, within ±3°
        guard let time else { return Pose(center: base, rotation: tilt) }
        let vertical = jarSize.width * 0.04
        let angle = 2 * Double.pi * (time / period(for: id) + phase(for: id))
        return Pose(
            center: CGPoint(x: base.x + vertical * 0.6 * CGFloat(sin(angle * 0.5 + 1.3)),
                            y: base.y + vertical * CGFloat(sin(angle))),
            // Leans gently, never past ±4°.
            rotation: max(-4, min(4, tilt + sin(angle + 0.8)))
        )
    }

    /// A stable fraction 0..<1 from the ID's bytes; `salt` picks different bytes for different uses.
    static func fraction(_ id: UUID, _ salt: Int) -> Double {
        let bytes = withUnsafeBytes(of: id.uuid) { Array($0) }
        let value = Int(bytes[salt % 16]) << 8 | Int(bytes[(salt * 5 + 3) % 16])
        return Double(value) / 65_536
    }
}

// MARK: - Sealing the day: the timeline on the home screen

/// What happens when, after the diary is saved: the jar rises, flames hop in one by one,
/// the cork closes, the label goes on, and the jar flies to the shelf button.
struct DayJarSealing: Equatable {
    let count: Int

    static let jarRise: TimeInterval = 0.8
    static let corkOut: TimeInterval = 0.12
    static let hop: TimeInterval = 0.6
    static let enter: TimeInterval = 0.4
    static let corkGap: TimeInterval = 0.3
    static let corkClose: TimeInterval = 0.6
    static let label: TimeInterval = 0.5
    static let flight: TimeInterval = 0.9
    static let hopHeight: CGFloat = 40
    static let insideScale: CGFloat = 0.42

    /// A long day goes in a little faster.
    var interval: TimeInterval { count >= 9 ? 0.4 : 0.7 }

    func hopStart(index: Int) -> TimeInterval { Self.jarRise + interval * Double(index) }
    func mouthArrival(index: Int) -> TimeInterval { hopStart(index: index) + Self.hop }
    var flamesDone: TimeInterval { count == 0 ? Self.jarRise : mouthArrival(index: count - 1) + Self.enter }
    var corkStart: TimeInterval { flamesDone + Self.corkGap }
    var corkSeated: TimeInterval { corkStart + Self.corkClose }
    var labelStart: TimeInterval { corkSeated }
    var flightStart: TimeInterval { labelStart + Self.label }
    var duration: TimeInterval { flightStart + Self.flight }

    enum Cue: Equatable {
        case corkOut
        case flameIn(index: Int)
        case corkSeat
        case label
        case arrive
    }

    /// What the hand feels, on the same clock as what the eye sees.
    var cues: [(time: TimeInterval, cue: Cue)] {
        [(Self.corkOut, .corkOut)]
            + (0..<count).map { (mouthArrival(index: $0), .flameIn(index: $0)) }
            + [(corkSeated, .corkSeat), (labelStart, .label), (duration, .arrive)]
    }

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.count == rhs.count }

    /// 0…1 within a span, clamped.
    static func progress(_ elapsed: TimeInterval, from start: TimeInterval, duration: TimeInterval) -> CGFloat {
        CGFloat(min(1, max(0, (elapsed - start) / duration)))
    }

    static func easeOut(_ t: CGFloat) -> CGFloat { 1 - (1 - t) * (1 - t) }
    static func easeInOut(_ t: CGFloat) -> CGFloat { t < 0.5 ? 2 * t * t : 1 - pow(-2 * t + 2, 2) / 2 }

    /// The hop from where a flame stood to the jar's mouth: a parabola whose top is 40 pt above the higher end.
    static func hopPoint(from origin: CGPoint, to mouth: CGPoint, t: CGFloat) -> CGPoint {
        // y(t) = a + d·t − 4h·t(1 − t), with h chosen so the lowest y is min(a, b) − 40.
        let a = origin.y, d = mouth.y - origin.y
        let k = a - (min(origin.y, mouth.y) - hopHeight)
        let b = 8 * d + 16 * k
        let h = (b + sqrt(max(0, b * b - 64 * d * d))) / 32
        return CGPoint(x: origin.x + (mouth.x - origin.x) * t,
                       y: a + d * t - 4 * h * t * (1 - t))
    }
}
