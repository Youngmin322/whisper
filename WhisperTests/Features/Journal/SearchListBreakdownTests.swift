import Foundation
import SwiftUI
import Testing
import UIKit
@testable import Whisper

/// 성능 비교에서 KarrotListKit이 느렸던 원인을 단계별로 나눠 잰다. `TEST_RUNNER_WHISPER_PERF=1`일 때만 실행된다.
@MainActor
@Suite("검색 목록 단계별 시간", .serialized, .enabled(if: ProcessInfo.processInfo.environment["WHISPER_PERF"] == "1"))
struct SearchListBreakdownTests {
    @Test("검색어 한 번 바뀔 때 각 단계 시간을 잰다")
    func breakdown() throws {
        let store = try SearchListPerformanceTests.makeSeededStore(count: SearchListPerformanceTests.recordCount)
        let clock = ContinuousClock()
        func ms(_ d: Duration) -> String { String(format: "%.1fms", Double(d.components.attoseconds) / 1e15 + Double(d.components.seconds) * 1000) }

        var index: JournalArchiveIndex!
        let indexTime = clock.measure { index = JournalArchiveIndex(records: store.records, journals: store.journals) }
        var results: [JournalArchiveSearchResult] = []
        let searchTime = clock.measure { results = index.results(matching: "산책") }
        var viewModels: [JournalSearchResultComponent.ViewModel] = []
        let viewModelTime = clock.measure { viewModels = results.map(JournalSearchResultComponent.ViewModel.init(result:)) }
        let dayTime = clock.measure { _ = results.map { $0.day.fullDescription } }
        let descriptionTime = clock.measure { _ = results.map { $0.searchContext?.description(for: $0.kind) } }
        let labelTime = clock.measure { _ = results.map { $0.kind.label } }
        let equalTime = clock.measure { _ = viewModels == viewModels.map { $0 } }

        let view = JournalSearchResultContentView()
        view.configure(with: viewModels[0])
        let sizeTime = clock.measure { for vm in viewModels.prefix(100) { view.configure(with: vm); _ = view.sizeThatFits(CGSize(width: 393, height: 0)) } }

        let coordinator = JournalSearchResultsCollectionView.Coordinator()
        coordinator.collectionView.frame = CGRect(x: 0, y: 0, width: 393, height: 760)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 393, height: 852))
        window.addSubview(coordinator.collectionView)
        window.makeKeyAndVisible()
        let firstApply = clock.measure { coordinator.apply(results); coordinator.collectionView.layoutIfNeeded() }
        let other = index.results(matching: "강변")
        let secondApply = clock.measure { coordinator.apply(other); coordinator.collectionView.layoutIfNeeded() }
        let thirdApply = clock.measure { coordinator.apply(results); coordinator.collectionView.layoutIfNeeded() }
        window.isHidden = true

        print("BREAKDOWN results=\(results.count) other=\(other.count) index=\(ms(indexTime)) search=\(ms(searchTime)) viewModels=\(ms(viewModelTime)) [day=\(ms(dayTime)) description=\(ms(descriptionTime)) label=\(ms(labelTime))] equal=\(ms(equalTime)) size100=\(ms(sizeTime)) apply1=\(ms(firstApply)) apply2=\(ms(secondApply)) apply3=\(ms(thirdApply))")
    }
}
