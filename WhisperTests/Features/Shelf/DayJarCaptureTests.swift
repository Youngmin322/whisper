import Foundation
import SwiftUI
import Testing
import UIKit
@testable import Whisper

/// Screenshots of the day-jar flow for comparing with the design. Runs only when
/// `WHISPER_SCREENSHOT_DIR` is set (pass `TEST_RUNNER_WHISPER_SCREENSHOT_DIR=<folder>` to xcodebuild).
@MainActor
@Suite("하루를 봉인하는 병 화면 캡처", .serialized,
       .enabled(if: ProcessInfo.processInfo.environment["WHISPER_SCREENSHOT_DIR"] != nil))
struct DayJarCaptureTests {
    private let size = CGSize(width: 393, height: 852)
    private var calendar: Calendar { JournalDayKey.calendar(timeZone: .current) }
    private var today: JournalDay { JournalDay(date: .now, calendar: calendar) }

    @Test("마무리 → 정리 → 담기")
    func captureFlow() async throws {
        let store = RecordStore(isStoredInMemoryOnly: true)
        let flames = try todayFlames(in: store)
        let home = NavigationStack {
            FlameHomeScreen(day: today, records: store.uncollectedMoments(on: today), recordStore: store,
                            isRecording: false, onAddMoment: {}, onOpenCollection: {})
        }

        // 01: the wrap-up sheet over today's flames.
        try await capture(home.overlay(alignment: .bottom) {
            DayWrapUpSheet(day: today, flameCount: flames.count, onStart: {}, onLater: {})
                .frame(height: 400)
                .clipShape(UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28))
                .shadow(color: .black.opacity(0.08), radius: 12, y: -2)
        }.ignoresSafeArea(edges: .bottom), name: "01-close")

        // 02: the diary with today's flames on top, one opened.
        try await capture(NavigationStack {
            JournalEditorView(day: today, recordStore: store).selectingFlame(flames[2].id)
        }, name: "02-sort")

        // 03–06: frames of the sealing on the home screen.
        let field = CGRect(x: 0, y: 118, width: size.width, height: size.height - 118 - 96)
        let origins = Dictionary(uniqueKeysWithValues: zip(flames.map(\.id), [
            CGPoint(x: 92, y: 250), CGPoint(x: 300, y: 214), CGPoint(x: 186, y: 352),
            CGPoint(x: 316, y: 418), CGPoint(x: 120, y: 470)]))
        let request = DayJarSealingRequest(day: today, records: flames, existing: [],
                                           label: DayJarLabel(date: DayJarText.labelDate(today), line: "발표 끝난 날"))
        let sealing = DayJarSealing(count: flames.count)
        for (name, elapsed) in [("03-rise", 0.75), ("04-one-by-one", sealing.hopStart(index: 2) + 0.35),
                                ("05-seal", sealing.labelStart + 0.45), ("06-to-shelf", sealing.flightStart + 0.55),
                                ("07-arrive", sealing.duration + 0.25)] {
            try await capture(sealingScreen(request, origins: origins, field: field, elapsed: elapsed, reduceMotion: false),
                              name: name)
        }
        try await capture(sealingScreen(request, origins: origins, field: field, elapsed: 1, reduceMotion: true),
                          name: "20-a11y-reduce")
    }

    @Test("선반, 감정 칩, 꺼내 둔 병, 병 열기, 달력, 큰 글자")
    func captureShelf() async throws {
        let store = RecordStore(isStoredInMemoryOnly: true)
        try fillMonth(in: store)
        try await capture(pushed { JarShelfView(recordStore: store) }, name: "10-shelf")
        try await capture(pushed { JarShelfView(recordStore: store, initialEmotion: .joy) }, name: "11-shelf-chip")
        try await capture(pushed { JarShelfView(recordStore: store, showsCalendar: true) }, name: "16-calendar")
        try await capture(pushed { JarShelfView(recordStore: store) }, name: "22-a11y-large", typeSize: .accessibility3)
        try await capture(pushed { JarShelfView(recordStore: store) }, name: "21-a11y-voiceover")

        // VoiceOver: the words each jar speaks.
        let jars = DayJarShelf.jars(records: store.records, journals: store.journals, calendar: calendar)
        let spoken = jars.suffix(4).map { DayJarText.accessibilityLabel(for: $0) }.joined(separator: "\n")
        try write(spoken, name: "21-a11y-voiceover-labels.txt")

        let weekAgo = try #require(jars.first { $0.day.key == key(daysAgo: 7) })
        try await capture(pushed {
            JournalArchiveDayView(day: weekAgo.day, recordStore: store, opensJar: true)
        }, name: "15-open")

        // A year ago and a month ago take the front in turn.
        try addJar(in: store, on: try #require(calendar.date(byAdding: .month, value: -1, to: today.date)),
                   title: "동네 산책", emotions: ["평온", "기쁨"])
        try await capture(pushed { JarShelfView(recordStore: store) }, name: "13-shelf-month")
        try addJar(in: store, on: try #require(calendar.date(byAdding: .year, value: -1, to: today.date)),
                   title: "첫 출근", emotions: ["기쁨", "불안"])
        try await capture(pushed { JarShelfView(recordStore: store) }, name: "12-shelf-year")
    }

    @Test("힘든 감정 뒤 '좋았던 날' 쪽지")
    func captureGoodDayNote() async throws {
        let store = RecordStore(isStoredInMemoryOnly: true)
        try fillMonth(in: store)
        let store2 = RecordStore(isStoredInMemoryOnly: true)
        _ = try todayFlames(in: store2)
        let jar = try #require(DayJarShelf.jars(records: store.records, journals: store.journals, calendar: calendar)
            .first { $0.isGoodDay })
        try await capture(NavigationStack {
            FlameHomeScreen(day: today, records: store2.uncollectedMoments(on: today), recordStore: store2,
                            isRecording: false, onAddMoment: {}, onOpenCollection: {})
                .overlay(alignment: .bottom) {
                    GoodDayNote(jar: jar, onOpen: {}, onDismiss: {}, onStopAsking: {})
                        .padding(.horizontal, WhisperLayout.screenHorizontalPadding)
                        .padding(.bottom, WhisperSize.controlCompact + WhisperSpacing.large)
                }
        }, name: "14-goodday")
        try await capture(NavigationStack {
            FlameHomeScreen(day: today, records: store2.uncollectedMoments(on: today), recordStore: store2,
                            isRecording: false, onAddMoment: {}, onOpenCollection: {})
                .overlay(alignment: .bottom) {
                    GoodDayNote(jar: jar, onOpen: {}, onDismiss: {}, onStopAsking: {})
                        .padding(.horizontal, WhisperLayout.screenHorizontalPadding)
                        .padding(.bottom, WhisperSize.controlCompact + WhisperSpacing.large)
                }
        }, name: "14-goodday-ax3", typeSize: .accessibility3)
    }

    @Test("오늘 병에 하나 더 넣기와 일기 다듬기")
    func captureRefill() async throws {
        let store = RecordStore(isStoredInMemoryOnly: true)
        let flames = try todayFlames(in: store)
        // Sealed earlier today with the first four moments.
        var draft = JournalEditorView.makeDraft(day: today, recordStore: store)
        draft.title = "발표 끝난 날"
        draft.sourceRecordIDs = Array(flames.prefix(4).map(\.id))
        draft.body = flames.prefix(4).map(\.content).joined(separator: "\n\n")
        draft.document = nil
        let journal = try #require(store.saveJournalDraft(draft))
        // …and the fifth moment is new since.
        let refillHome = NavigationStack {
            FlameHomeScreen(day: today, records: store.uncollectedMoments(on: today), recordStore: store,
                            isRecording: false, onAddMoment: {}, onOpenCollection: {})
        }
        try await capture(refillHome, name: "30-home-refill")
        try await capture(DayWrapUpSheet(day: today, flameCount: 1, isRefill: true, onStart: {}, onLater: {}),
                          name: "31-wrapup-refill")
        try await capture(pushed {
            JournalEditorView(day: today, recordStore: store).selectingFlame(flames[2].id)
        }, name: "32-editor-highlight")
        try await capture(refillHome, name: "30-home-refill-ax3", typeSize: .accessibility3)
        try await capture(pushed {
            JournalEditorView(day: today, recordStore: store).selectingFlame(flames[2].id)
        }, name: "32-editor-highlight-ax3", typeSize: .accessibility3)
        _ = journal
    }

    // MARK: Data

    @discardableResult
    private func todayFlames(in store: RecordStore) throws -> [WhisperRecord] {
        let start = calendar.date(bySettingHour: 9, minute: 5, second: 0, of: today.date)!
        let items: [(String, String, String, TimeInterval)] = [
            ("평온", "아침", "아침 햇빛이 좋았다", 0), ("불안", "슬라이드", "슬라이드가 아직 반", 4.25),
            ("슬픔", "리허설", "발표가 생각보다 안 됐다", 6.1), ("기쁨", "저녁", "다 같이 떡볶이", 10.6),
            ("기쁨", "밤", "오늘은 이걸로 됐다", 11.2)]
        return try items.map { emotion, title, content, hours in
            try #require(store.addAndReturn(title: title, content: content,
                                            createdAt: start.addingTimeInterval(min(hours * 3600, Date.now.timeIntervalSince(start) - 60)),
                                            emotion: emotion))
        }
    }

    private func fillMonth(in store: RecordStore) throws {
        let palette: [[String]] = [["기쁨"], ["평온", "기쁨"], ["슬픔", "평온"], ["불안", "평온"], ["기쁨", "기쁨", "평온"],
                                   ["우울"], ["기쁨", "슬픔"], ["평온", "불안", "슬픔", "기쁨"], ["평온"], ["우울", "슬픔"],
                                   ["기쁨", "평온"], ["슬픔"], ["기쁨", "불안", "평온"], ["기쁨", "불안", "평온", "슬픔", "기쁨"]]
        let days = [2, 3, 5, 9, 10, 12, 15, 18, 19, 20, 22, 23, 24, 25]
        let titles = ["첫눈", "산책", "", "회의", "생일", "", "늦잠", "발표 연습", "", "바다", "", "비", "", "발표 끝난 날"]
        let todayNumber = calendar.component(.day, from: today.date)
        var month = calendar.dateComponents([.year, .month], from: today.date)
        for (index, number) in days.enumerated() where number <= todayNumber {
            month.day = number
            guard let date = calendar.date(from: month) else { continue }
            try addJar(in: store, on: date, title: titles[index], emotions: palette[index])
        }
        // Last week's day is always on the shelf, so the front shows "지난주 오늘".
        try addJar(in: store, on: calendar.date(byAdding: .day, value: -7, to: today.date)!, title: "발표 연습",
                   emotions: ["평온", "불안", "슬픔", "기쁨"])
    }

    private func addJar(in store: RecordStore, on date: Date, title: String, emotions: [String]) throws {
        let day = JournalDay(date: date, calendar: calendar)
        guard store.journal(on: day) == nil else { return }
        let base = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day.date)!
        let records = try emotions.enumerated().map { index, emotion in
            try #require(store.addAndReturn(title: "순간", content: "\(title) \(index + 1)",
                                            createdAt: base.addingTimeInterval(Double(index) * 9000), emotion: emotion))
        }
        _ = try #require(store.saveJournal(on: day, title: title, body: "\(title)\n그날의 이야기",
                                           sourceRecordIDs: records.map(\.id), emotion: emotions.first))
    }

    private func key(daysAgo: Int) -> String {
        JournalDay(date: calendar.date(byAdding: .day, value: -daysAgo, to: today.date)!, calendar: calendar).key
    }

    // MARK: Drawing

    /// The screen as the app shows it: pushed onto a stack, so its back button is there.
    private func pushed<V: View>(@ViewBuilder _ content: @escaping () -> V) -> some View {
        NavigationStack {
            Color.whisperBackground
                .navigationDestination(isPresented: .constant(true)) { content() }
        }
    }

    private func sealingScreen(_ request: DayJarSealingRequest, origins: [UUID: CGPoint], field: CGRect,
                               elapsed: TimeInterval, reduceMotion: Bool) -> some View {
        ZStack(alignment: .top) {
            Color.whisperBackground
            HomeToolbarView(day: today, onOpenSettings: {}, onOpenCollection: {})
                .padding(.top, 54)
                .opacity(0.45)
            DayJarSealingView(request: request, origins: origins, field: field,
                              shelfTarget: CGPoint(x: size.width - 64, y: 84), reduceMotion: reduceMotion,
                              frozenElapsed: elapsed, onFinish: {})
        }
        .ignoresSafeArea()
    }

    private func capture<V: View>(_ view: V, name: String, typeSize: DynamicTypeSize = .large) async throws {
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
        try await Task.sleep(for: .milliseconds(1400))
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        try write(try #require(image.pngData()), name: "\(name).png")
    }

    private func write(_ text: String, name: String) throws { try write(Data(text.utf8), name: name) }

    private func write(_ data: Data, name: String) throws {
        let directory = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["WHISPER_SCREENSHOT_DIR"]),
                            isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: directory.appending(path: name))
    }
}
