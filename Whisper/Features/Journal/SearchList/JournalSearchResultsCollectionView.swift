import KarrotListKit
import SwiftUI
import UIKit

/// 검색 결과 목록을 UICollectionView + KarrotListKit으로 그려 SwiftUI 화면에 넣는 다리.
///
/// SwiftUI는 "무엇을 보여 줄지(results)"와 "선택했을 때 무엇을 할지(onSelect)"만 넘기고,
/// 목록을 그리고 바뀐 행만 갱신하는 일은 KarrotListKit 어댑터가 맡는다.
struct JournalSearchResultsCollectionView: UIViewRepresentable {
    let results: [JournalArchiveSearchResult]
    let onSelect: (JournalArchiveSearchResult) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> UICollectionView {
        context.coordinator.collectionView
    }

    func updateUIView(_ collectionView: UICollectionView, context: Context) {
        context.coordinator.onSelect = onSelect
        context.coordinator.apply(results)
    }

    @MainActor
    final class Coordinator {
        /// 한 번에 그리는 결과 수. KarrotListKit의 세로 레이아웃은 섹션의 셀 전체를 하나의 그룹으로 계산하므로,
        /// 결과 3,000건을 한꺼번에 넣으면 셀 크기가 바뀔 때마다 3,000개를 다시 배치한다.
        /// 당근 피드처럼 끝에 가까워지면(onReachEnd) 다음 묶음을 붙인다.
        static let pageSize = 60

        var onSelect: ((JournalArchiveSearchResult) -> Void)?

        private let layoutAdapter = CollectionViewLayoutAdapter()
        private var allResults: [JournalArchiveSearchResult] = []
        private var allViewModels: [JournalSearchResultComponent.ViewModel] = []
        private var visibleCount = 0
        private var hasApplied = false

        init() {
            KarrotListKitFeatureFlag.provider = WhisperListFeatureFlags()
        }

        lazy var collectionView: UICollectionView = {
            let view = UICollectionView(
                frame: .zero,
                collectionViewLayout: UICollectionViewCompositionalLayout(
                    sectionProvider: layoutAdapter.sectionLayout
                )
            )
            view.backgroundColor = WhisperUIColor.background
            view.alwaysBounceVertical = true
            view.keyboardDismissMode = .onDrag
            return view
        }()

        private lazy var adapter = CollectionViewAdapter(
            configuration: CollectionViewAdapterConfiguration(),
            collectionView: collectionView,
            layoutAdapter: layoutAdapter
        )

        func apply(_ results: [JournalArchiveSearchResult]) {
            let viewModels = results.map(JournalSearchResultComponent.ViewModel.init(result:))
            // SwiftUI는 검색어와 상관없는 이유로도 updateUIView를 부른다. 내용이 같으면 아무것도 하지 않는다.
            guard !hasApplied || viewModels != allViewModels else { return }

            allResults = results
            allViewModels = viewModels
            visibleCount = min(Self.pageSize, viewModels.count)
            render(strategy: hasApplied ? .nonanimatedBatchUpdates : .reloadData)
            hasApplied = true
            // 새 검색 결과는 맨 위부터 보여 준다.
            collectionView.setContentOffset(CGPoint(x: 0, y: -collectionView.adjustedContentInset.top), animated: false)
        }

        private func loadNextPage() {
            guard visibleCount < allViewModels.count else { return }
            visibleCount = min(visibleCount + Self.pageSize, allViewModels.count)
            render(strategy: .nonanimatedBatchUpdates)
        }

        private func render(strategy: CollectionViewAdapterUpdateStrategy) {
            adapter.apply(list(for: allViewModels.prefix(visibleCount)), updateStrategy: strategy)
        }

        private func list(for viewModels: ArraySlice<JournalSearchResultComponent.ViewModel>) -> KarrotListKit.List {
            KarrotListKit.List {
                Section(id: "results") {
                    for (offset, viewModel) in viewModels.enumerated() {
                        Cell(id: viewModel.id, component: JournalSearchResultComponent(viewModel: viewModel))
                            .didSelect { [weak self] _ in self?.select(at: offset) }
                            .onHighlight { context in
                                (context.content as? JournalSearchResultContentView)?.setHighlighted(true)
                            }
                            .onUnhighlight { context in
                                (context.content as? JournalSearchResultContentView)?.setHighlighted(false)
                            }
                    }
                }
                .withSectionLayout(.vertical(spacing: 0))
            }
            .onReachEnd(offsetFromEnd: .relativeToContainerSize(multiplier: 2)) { [weak self] _ in
                self?.loadNextPage()
            }
        }

        private func select(at offset: Int) {
            guard allResults.indices.contains(offset) else { return }
            if let indexPath = collectionView.indexPathsForSelectedItems?.first {
                collectionView.deselectItem(at: indexPath, animated: true)
            }
            onSelect?(allResults[offset])
        }
    }
}

/// 셀이 다시 나타날 때 이미 잰 크기를 재사용하도록 KarrotListKit의 크기 캐시를 켠다.
private struct WhisperListFeatureFlags: FeatureFlagProviding {
    func featureFlags() -> [FeatureFlagItem] {
        [FeatureFlagItem(type: .usesCachedViewSize, isEnabled: true)]
    }
}
