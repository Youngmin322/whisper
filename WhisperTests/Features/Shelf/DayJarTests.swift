import CoreGraphics
import Foundation
import Testing
@testable import Whisper

@MainActor
@Suite("하루를 봉인하는 병: 병 계산", .serialized)
struct DayJarTests {
    private let seoul = TimeZone(identifier: "Asia/Seoul")!
    private var calendar: Calendar { JournalDayKey.calendar(timeZone: seoul) }
    private var isEnglish: Bool { WhisperLocalization.languageCode == "en" }

    // MARK: Building jars from stored data

    @Test("병은 일기의 출처 순간으로 만들고, 지운 순간은 빼고, 기록한 순서대로 둔다")
    func buildsJarsFromJournals() throws {
        let store = RecordStore(isStoredInMemoryOnly: true)
        let morning = date("2026-11-18T09:05:00+09:00")
        let a = try #require(store.addAndReturn(title: "아침", content: "햇빛", createdAt: morning, emotion: "평온"))
        let b = try #require(store.addAndReturn(title: "리허설", content: "꼬였다", createdAt: morning.addingTimeInterval(3600 * 6), emotion: "슬픔"))
        let c = try #require(store.addAndReturn(title: "저녁", content: "떡볶이", createdAt: morning.addingTimeInterval(3600 * 10), emotion: "기쁨"))
        let day = JournalDay(date: morning, calendar: calendar)
        // Saved out of order on purpose.
        let journal = try #require(store.saveJournal(on: day, title: "발표 연습", body: "긴장됐다",
                                                     sourceRecordIDs: [c.id, a.id, b.id], emotion: "기쁨"))
        #expect(store.delete(b))

        let jars = DayJarShelf.jars(records: store.records, journals: store.journals, calendar: calendar)
        let jar = try #require(jars.first)
        #expect(jars.count == 1)
        #expect(jar.day.key == "2026-11-18")
        #expect(jar.journalID == journal.id)
        #expect(jar.flames.map(\.id) == [a.id, c.id])
        #expect(jar.flames.map(\.emotion) == ["평온", "기쁨"])
        #expect(jar.labelLine == "발표 연습")
    }

    @Test("이름표는 제목, 없으면 본문 첫 줄 12자(VoiceOver는 20자)")
    func labelLines() {
        let titled = jar(title: "  첫눈  ", body: "본문")
        #expect(titled.labelLine == "첫눈")
        let untitled = jar(title: "", body: "\n  아침부터 눈이 펑펑 내려서 출근길이 하얬다\n둘째 줄")
        #expect(untitled.labelLine == "아침부터 눈이 펑펑 내")
        #expect(untitled.labelLine.count == 12)
        #expect(untitled.spokenLine == "아침부터 눈이 펑펑 내려서 출근길이", "Cut at 20, trailing space dropped")
        #expect(jar(title: "", body: "").labelLine.isEmpty)
    }

    @Test("VoiceOver 병 라벨: 날짜, 많은 감정부터 개수, 한 줄")
    func accessibilityLabel() {
        let jar = jar(title: "첫눈", body: "", day: "2026-11-02", emotions: ["기쁨", "슬픔", "속상", nil])
        let label = DayJarText.accessibilityLabel(for: jar)
        if isEnglish {
            #expect(label.contains("November 2") && label.contains("Monday"))
            #expect(label.contains("Sadness 2") && label.contains("Joy 1"))
        } else {
            #expect(label == "11월 2일 월요일 병. 슬픔 2개, 기쁨 1개, 감정 미선택 1개. '첫눈'.")
        }
        #expect(jar.emotionCounts.first?.emotion == "슬픔", "The older name 속상 counts as sadness")
    }

    // MARK: The jar at the front

    @Test("꺼내 둔 병은 1년 전 → 한 달 전 → 지난주 순, 없으면 숨긴다", arguments: [
        ("2026-11-25", ["2025-11-25", "2026-10-25", "2026-11-18"], FeaturedJarKind.yearAgo, "2025-11-25"),
        ("2026-11-25", ["2026-10-25", "2026-11-18"], .monthAgo, "2026-10-25"),
        ("2026-11-25", ["2026-11-18", "2026-11-24"], .weekAgo, "2026-11-18"),
    ])
    func picksFeaturedJar(today: String, keys: [String], kind: FeaturedJarKind, expected: String) throws {
        let picked = try #require(FeaturedJar.pick(today: day(today), jars: keys.map { jar(day: $0) }))
        #expect(picked.kind == kind)
        #expect(picked.jar.day.key == expected)
    }

    @Test("어느 날에도 병이 없으면 꺼내 둔 병이 없다")
    func noFeaturedJar() {
        #expect(FeaturedJar.pick(today: day("2026-11-25"), jars: [jar(day: "2026-11-24"), jar(day: "2026-11-11")]) == nil)
        #expect(FeaturedJar.pick(today: day("2026-11-25"), jars: []) == nil)
    }

    @Test("없는 날은 그 달 마지막 날로 본다(윤년 2월 29일, 3월 31일)")
    func featuredJarOnMissingDays() throws {
        // A year before Feb 29, 2028 is Feb 28, 2027.
        let leap = try #require(FeaturedJar.pick(today: day("2028-02-29"), jars: [jar(day: "2027-02-28")]))
        #expect(leap.kind == .yearAgo)
        // A month before Mar 31 is the last day of February.
        let march = try #require(FeaturedJar.pick(today: day("2026-03-31"), jars: [jar(day: "2026-02-28")]))
        #expect(march.kind == .monthAgo)
        let leapMarch = try #require(FeaturedJar.pick(today: day("2028-03-31"), jars: [jar(day: "2028-02-29")]))
        #expect(leapMarch.kind == .monthAgo)
    }

    // MARK: "Open a good day?"

    @Test("좋았던 날: 힘든 감정 뒤에만, 일주일에 한 번, 그만 묻기, 후보 없음")
    func goodDayConditions() {
        let now = date("2026-11-25T21:00:00+09:00")
        let today = day("2026-11-25")
        let good = jar(day: "2026-11-10", emotions: ["기쁨", "평온", "슬픔"])
        var random = SystemRandomNumberGenerator()
        func pick(_ emotion: String?, last: Date? = nil, off: Bool = false, jars: [DayJar]? = nil,
                  recent: GoodDaySuggestion.RecentlyOpened = .init()) -> DayJar? {
            GoodDaySuggestion.pick(savedEmotion: emotion, jars: jars ?? [good], today: today, now: now,
                                   lastSuggestedAt: last, isOff: off, recentlyOpened: recent, using: &random)
        }
        for hard in ["슬픔", "우울", "불안", "분노", "지침", "속상"] { #expect(pick(hard) == good, "\(hard)") }
        #expect(pick("기쁨") == nil)
        #expect(pick("평온") == nil)
        #expect(pick(nil) == nil)
        #expect(pick("슬픔", last: now.addingTimeInterval(-6 * 86_400)) == nil, "Less than a week since the last note")
        #expect(pick("슬픔", last: now.addingTimeInterval(-7 * 86_400)) == good)
        #expect(pick("슬픔", off: true) == nil, "Turned off with 그만 묻기")
        #expect(pick("슬픔", jars: []) == nil, "No good day to offer")
    }

    @Test("후보는 기쁨·평온이 절반 이상인 날, 오늘과 최근 14일 안에 쪽지로 연 날은 빼요")
    func goodDayCandidates() {
        let now = date("2026-11-25T21:00:00+09:00")
        let today = day("2026-11-25")
        let half = jar(day: "2026-11-01", emotions: ["기쁨", "불안"])
        let mostlyHard = jar(day: "2026-11-02", emotions: ["평온", "불안", "우울"])
        let legacyCalm = jar(day: "2026-11-03", emotions: ["차분함"])
        let openedRecently = jar(day: "2026-11-04", emotions: ["기쁨"])
        let openedLongAgo = jar(day: "2026-11-05", emotions: ["기쁨"])
        let todayJar = jar(day: "2026-11-25", emotions: ["기쁨"])
        let empty = jar(day: "2026-11-06", emotions: [])
        var recent = GoodDaySuggestion.RecentlyOpened()
        recent.record("2026-11-05", now: now.addingTimeInterval(-15 * 86_400))
        recent.record("2026-11-04", now: now.addingTimeInterval(-3 * 86_400))

        let keys = GoodDaySuggestion.candidates(
            jars: [half, mostlyHard, legacyCalm, openedRecently, openedLongAgo, todayJar, empty],
            today: today, recentlyOpened: recent, now: now).map(\.day.key)
        #expect(keys == ["2026-11-01", "2026-11-03", "2026-11-05"])
    }

    @Test("최근에 연 날 목록은 문자열로 저장했다가 그대로 읽고, 14일 지난 건 버린다")
    func recentlyOpenedStorage() {
        let now = date("2026-11-25T21:00:00+09:00")
        var recent = GoodDaySuggestion.RecentlyOpened()
        recent.record("2026-10-01", now: now.addingTimeInterval(-20 * 86_400))
        recent.record("2026-11-10", now: now)
        #expect(Set(recent.entries.keys) == ["2026-11-10"], "Entries older than 14 days drop out")
        let restored = GoodDaySuggestion.RecentlyOpened(storage: recent.storage)
        #expect(restored == recent)
        #expect(GoodDaySuggestion.RecentlyOpened(storage: "garbage,,x@y").entries.isEmpty)
    }

    // MARK: Floating

    @Test("떠다님: 크기·폭·주기·기울기가 정한 범위 안에 있고, 이름표 자리는 비운다")
    func floatingStaysWithinRules() {
        #expect(FloatingFlame.size(jarWidth: 40, count: 1) == 12)
        #expect(FloatingFlame.size(jarWidth: 92, count: 2) == 23)
        #expect(abs(FloatingFlame.size(jarWidth: 92, count: 5) - 23 * 0.88) < 0.001)
        let jarSize = CGSize(width: 40, height: 40 * WhisperJarDesign.heightToWidth)
        for _ in 0..<200 {
            let id = UUID()
            let period = FloatingFlame.period(for: id)
            #expect((3.2...4.8).contains(period))
            let rest = FloatingFlame.pose(index: 0, id: id, jarSize: jarSize, hasLabel: false, time: nil)
            for time in stride(from: 0.0, to: 9.0, by: 0.37) {
                let pose = FloatingFlame.pose(index: 0, id: id, jarSize: jarSize, hasLabel: false, time: time)
                #expect(abs(pose.center.y - rest.center.y) <= 1.6 + 0.0001)
                #expect(abs(pose.center.x - rest.center.x) <= 1.6 * 0.6 + 0.0001)
                #expect(abs(pose.rotation) <= 4)
            }
        }
        let bodyTop = WhisperJarDesign.bodyFrame.minY / WhisperJarDesign.size.height
        let bodyHeight = WhisperJarDesign.bodyFrame.height / WhisperJarDesign.size.height
        for slot in FloatingFlame.labelledSlots {
            let inBody = (slot.y - bodyTop) / bodyHeight
            #expect(!(0.2...0.4).contains(inBody), "Label area stays clear: \(slot)")
        }
        #expect(FloatingFlame.slots.count == FloatingFlame.maximumShown)
    }

    // MARK: Sealing timeline

    @Test("담기 시간표: 불꽃 5개 약 6.5~7초, 9개 이상이면 간격 0.4초, 햅틱은 보이는 순간과 같은 시각")
    func sealingTimeline() {
        let five = DayJarSealing(count: 5)
        #expect(five.interval == 0.7)
        #expect(five.hopStart(index: 0) == 0.8)
        #expect(abs(five.hopStart(index: 4) - 3.6) < 0.0001)
        #expect((6.3...7.0).contains(five.duration))
        #expect(DayJarSealing(count: 9).interval == 0.4)
        #expect(DayJarSealing(count: 8).interval == 0.7)
        let cues = five.cues
        #expect(cues.first?.cue == .corkOut)
        #expect(cues.filter { if case .flameIn = $0.cue { true } else { false } }.count == 5)
        #expect(cues.map(\.time) == cues.map(\.time).sorted())
        #expect(cues.last?.time == five.duration)
        // A hop lands at the mouth and peaks 40 pt above the higher end.
        let origin = CGPoint(x: 40, y: 300), mouth = CGPoint(x: 200, y: 500)
        #expect(DayJarSealing.hopPoint(from: origin, to: mouth, t: 0) == origin)
        #expect(DayJarSealing.hopPoint(from: origin, to: mouth, t: 1) == mouth)
        let highest = stride(from: 0.0, through: 1.0, by: 0.01)
            .map { DayJarSealing.hopPoint(from: origin, to: mouth, t: CGFloat($0)).y }.min()!
        #expect(abs(highest - (origin.y - 40)) < 0.5)
        let rising = DayJarSealing.hopPoint(from: mouth, to: origin, t: 0.5)
        #expect(rising.y < origin.y, "Also arcs when the mouth is higher than the flame")
    }

    // MARK: Helpers

    private func date(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }

    private func day(_ key: String) -> JournalDay {
        JournalDay(date: JournalDayKey.date(for: key, timeZone: seoul)!, calendar: calendar)
    }

    private func jar(title: String = "", body: String = "", day key: String = "2026-11-02",
                     emotions: [String?] = ["기쁨"]) -> DayJar {
        let day = day(key)
        return DayJar(day: day, journalID: UUID(), title: title, body: body,
                      flames: emotions.enumerated().map { index, emotion in
                          DayJarFlame(id: UUID(), emotion: emotion, createdAt: day.date.addingTimeInterval(Double(index) * 60))
                      })
    }
}
