import Foundation
import QuartzCore
import SwiftData
import SwiftUI
import Testing
import UIKit
@testable import Whisper

/// 검색 결과 목록을 SwiftUI List와 KarrotListKit으로 그렸을 때의 프레임 끊김을 비교하는 실험용 측정.
///
/// - 평소 CI에서는 돌지 않는다. `TEST_RUNNER_WHISPER_PERF=1`을 주고 실행할 때만 켜진다.
/// - 시뮬레이터는 실제 기기와 CPU·GPU가 다르므로 절대값보다 두 방식의 상대 차이를 본다.
/// - 측정 방법: CADisplayLink로 매 프레임 시각을 기록하고, 목표 프레임 간격의 1.5배를 넘긴 시간을
///   hitch로 본다. Apple의 hitch ratio(초당 끊긴 ms)와 같은 정의다.
@MainActor
@Suite("검색 목록 성능 비교", .serialized, .enabled(if: ProcessInfo.processInfo.environment["WHISPER_PERF"] == "1"))
struct SearchListPerformanceTests {
    static let recordCount = Int(ProcessInfo.processInfo.environment["WHISPER_PERF_RECORDS"] ?? "") ?? 3000
    static let rounds = 3

    @Test("두 방식의 검색 입력·스크롤 프레임 끊김을 같은 데이터로 잰다")
    func compareEngines() async throws {
        let store = try Self.makeSeededStore(count: Self.recordCount)
        var report: [String] = []

        for round in 1...Self.rounds {
            // 순서에 따른 캐시 영향을 줄이려고 라운드마다 순서를 바꾼다.
            let engines: [JournalSearchListEngine] = round.isMultiple(of: 2) ? [.swiftui, .karrotListKit] : [.karrotListKit, .swiftui]
            for engine in engines {
                let result = try await measure(engine: engine, store: store)
                for phase in result {
                    let line = "PERF round=\(round) engine=\(engine.rawValue) \(phase.summary)"
                    print(line)
                    report.append(line)
                }
            }
        }
        UserDefaults.standard.removeObject(forKey: "WhisperSearchListEngine")

        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appending(path: "search-list-performance.txt")
        try report.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
        print("PERF_REPORT \(url.path)")
    }

    // MARK: - 시나리오

    private func measure(engine: JournalSearchListEngine, store: RecordStore) async throws -> [PhaseResult] {
        UserDefaults.standard.set(engine.rawValue, forKey: "WhisperSearchListEngine")
        let (window, host) = try makeHost(NavigationStack { JournalMemorySearchView(recordStore: store) })
        defer { close(window) }
        try await pause(milliseconds: 800)

        let search = try #require(searchController(in: host))
        search.isActive = true
        try await pause(milliseconds: 300)

        // 1) 검색어 입력: 한 글자씩 바뀔 때 결과 목록 전체가 바뀐다.
        let typing = try await record(phase: "typing") {
            for query in ["산", "산책", "산책하", "강", "강변", "강변에서", "", "기억", "산책"] {
                setQuery(query, in: search)
                try await pause(milliseconds: 180)
            }
        }
        search.searchBar.resignFirstResponder()
        try await pause(milliseconds: 500)

        // 2) 스크롤: 결과 3,000건(모두 '산책' 포함)을 손가락으로 빠르게 넘기는 속도로 내린다.
        let scrollView = try #require(largestScrollView(in: host.view))
        let scrolling = try await record(phase: "scroll") {
            try await scrollSteadily(scrollView, pointsPerFrame: 45, frames: 360)
        }

        return [typing, scrolling]
    }

    // MARK: - 측정 도구

    struct PhaseResult {
        let phase: String
        let frameCount: Int
        let duration: Double
        let hitchMilliseconds: Double
        let worstFrameMilliseconds: Double
        let p95FrameMilliseconds: Double

        var hitchRatio: Double { duration > 0 ? hitchMilliseconds / duration : 0 }

        var summary: String {
            String(format: "phase=%@ frames=%d duration=%.2fs hitchRatio=%.1fms/s hitchTotal=%.0fms worst=%.1fms p95=%.1fms",
                   phase, frameCount, duration, hitchRatio, hitchMilliseconds, worstFrameMilliseconds, p95FrameMilliseconds)
        }
    }

    private func record(phase: String, _ body: () async throws -> Void) async throws -> PhaseResult {
        let recorder = FrameRecorder()
        recorder.start()
        try await body()
        try await pause(milliseconds: 100)
        recorder.stop()
        return recorder.result(phase: phase)
    }

    @MainActor
    final class FrameRecorder: NSObject {
        private var link: CADisplayLink?
        private var timestamps: [CFTimeInterval] = []
        private var targetInterval: CFTimeInterval = 1.0 / 60.0

        func start() {
            let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
            link.add(to: .main, forMode: .common)
            self.link = link
        }

        func stop() {
            link?.invalidate()
            link = nil
        }

        @objc private func tick(_ link: CADisplayLink) {
            timestamps.append(link.timestamp)
            let interval = link.targetTimestamp - link.timestamp
            if interval > 0 { targetInterval = interval }
        }

        func result(phase: String) -> PhaseResult {
            let intervals = zip(timestamps.dropFirst(), timestamps).map { $0 - $1 }
            let threshold = targetInterval * 1.5
            let hitch = intervals.filter { $0 > threshold }.reduce(0) { $0 + ($1 - targetInterval) }
            let sorted = intervals.sorted()
            let p95 = sorted.isEmpty ? 0 : sorted[min(sorted.count - 1, Int(Double(sorted.count) * 0.95))]
            return PhaseResult(
                phase: phase,
                frameCount: intervals.count,
                duration: (timestamps.last ?? 0) - (timestamps.first ?? 0),
                hitchMilliseconds: hitch * 1000,
                worstFrameMilliseconds: (sorted.last ?? 0) * 1000,
                p95FrameMilliseconds: p95 * 1000
            )
        }
    }

    /// 매 프레임 같은 거리만큼 contentOffset을 옮긴다. 셀을 새로 만들고 배치하는 비용이 그 프레임의 길이에 그대로 드러난다.
    private func scrollSteadily(_ scrollView: UIScrollView, pointsPerFrame: CGFloat, frames: Int) async throws {
        for _ in 0..<frames {
            let maxOffset = max(0, scrollView.contentSize.height - scrollView.bounds.height + scrollView.adjustedContentInset.bottom)
            var offset = scrollView.contentOffset
            offset.y = min(offset.y + pointsPerFrame, maxOffset)
            scrollView.contentOffset = offset
            await nextFrame()
        }
    }

    private func nextFrame() async {
        await withCheckedContinuation { continuation in
            let waiter = FrameWaiter(continuation: continuation)
            waiter.start()
        }
    }

    @MainActor
    final class FrameWaiter: NSObject {
        private var continuation: CheckedContinuation<Void, Never>?
        private var link: CADisplayLink?
        private var retainSelf: FrameWaiter?

        init(continuation: CheckedContinuation<Void, Never>) {
            self.continuation = continuation
        }

        func start() {
            retainSelf = self
            let link = CADisplayLink(target: self, selector: #selector(fire))
            link.add(to: .main, forMode: .common)
            self.link = link
        }

        @objc private func fire() {
            link?.invalidate()
            link = nil
            continuation?.resume()
            continuation = nil
            retainSelf = nil
        }
    }

    // MARK: - 데이터

    /// 기록을 한 건씩 저장하면 매번 전체를 다시 읽어 오래 걸리므로, 임시 저장소에 한 번에 넣은 뒤 RecordStore로 연다.
    static func makeSeededStore(count: Int) throws -> RecordStore {
        let directory = FileManager.default.temporaryDirectory.appending(path: "SearchListPerformance-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let schema = Schema(versionedSchema: WhisperSchemaV7.self)
        let configuration = ModelConfiguration(schema: schema, url: directory.appending(path: "seed.store"), cloudKitDatabase: .none)

        do {
            let container = try ModelContainer(for: schema, configurations: configuration)
            let context = ModelContext(container)
            let emotions = WhisperEmotion.selectableCases.map(\.rawValue)
            let places = ["강변에서", "공원에서", "골목에서", "학교 앞에서", "바닷가에서", "동네 시장에서"]
            let base = Date(timeIntervalSince1970: 1_780_000_000)
            for index in 0..<count {
                let place = places[index % places.count]
                let record = WhisperRecord(
                    title: "\(place) 산책 \(index + 1)",
                    content: "오늘은 \(place) 천천히 산책했다. 바람이 좋아서 오래 걸었고, 돌아오는 길에 기억하고 싶은 장면이 \(index % 7 + 1)개 있었다. 다음에도 이 길을 다시 걷고 싶다.",
                    createdAt: base.addingTimeInterval(Double(index) * 3_600),
                    emotion: emotions[index % emotions.count]
                )
                context.insert(record)
            }
            try context.save()
        }

        let store = RecordStore(configuration: configuration)
        #expect(store.records.count == count)
        return store
    }

    // MARK: - 화면 도구 (기존 검색 화면 테스트와 같은 방식)

    private func makeHost<V: View>(_ root: V) throws -> (UIWindow, UIHostingController<AnyView>) {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 393, height: 852)
        window.overrideUserInterfaceStyle = .light
        let host = UIHostingController(rootView: AnyView(root.environment(\.locale, WhisperLocalization.locale)))
        window.rootViewController = host
        window.makeKeyAndVisible()
        return (window, host)
    }

    private func close(_ window: UIWindow) {
        let scene = window.windowScene
        window.isHidden = true
        window.rootViewController = nil
        scene?.windows.first { !$0.isHidden }?.makeKey()
    }

    private func searchController(in controller: UIViewController) -> UISearchController? {
        controller.navigationItem.searchController ?? controller.children.compactMap { searchController(in: $0) }.first
    }

    private func setQuery(_ query: String, in search: UISearchController) {
        search.searchBar.text = query
        search.searchBar.delegate?.searchBar?(search.searchBar, textDidChange: query)
    }

    /// 두 방식 모두 내부적으로 UICollectionView를 쓰므로, 화면에서 가장 큰 스크롤 뷰를 목록으로 본다.
    private func largestScrollView(in view: UIView) -> UIScrollView? {
        var best: UIScrollView?
        func visit(_ view: UIView) {
            if let scroll = view as? UICollectionView,
               scroll.bounds.height > (best?.bounds.height ?? 0) {
                best = scroll
            }
            view.subviews.forEach(visit)
        }
        visit(view)
        return best
    }

    private func pause(milliseconds: Int) async throws {
        try await Task.sleep(for: .milliseconds(milliseconds))
    }
}
