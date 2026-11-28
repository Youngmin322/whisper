import SwiftUI

struct JournalMemorySearchView: View {
    let recordStore: RecordStore

    @State private var query = ""
    @State private var selectedResult: SelectedSearchResult?

    var body: some View {
        let index = JournalArchiveIndex(records: recordStore.records, journals: recordStore.journals)
        let results = index.results(matching: query)
        Group {
            if index.days.isEmpty {
                ContentUnavailableView {
                    Label(String(localized: "아직 남긴 기록이 없어요", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale), systemImage: "calendar")
                } description: {
                    Text(String(localized: "일기와 아직 담지 않은 순간을 제목·내용·감정으로 찾을 수 있어요.", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
                }
            } else if results.isEmpty {
                ContentUnavailableView.search(text: query)
            } else if JournalSearchListEngine.current == .karrotListKit {
                JournalSearchResultsCollectionView(results: results) { result in
                    selectedResult = SelectedSearchResult(result: result)
                }
                .ignoresSafeArea(.container, edges: .bottom)
            } else {
                List(results) { result in
                    NavigationLink {
                        destination(for: result)
                    } label: {
                        JournalSearchResultRow(result: result)
                    }
                    .listRowBackground(Color.whisperBackground)
                    .listRowSeparatorTint(Color.whisperDivider)
                    .accessibilityIdentifier("archive.search.\(result.id)")
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
        }
        .background(Color.whisperBackground.ignoresSafeArea())
        .navigationTitle(String(localized: "기억 찾기", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: String(localized: "일기와 순간에서 검색", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
        .textInputAutocapitalization(.never)
        .navigationDestination(item: $selectedResult) { selection in
            destination(for: selection.result)
        }
    }

    @ViewBuilder
    private func destination(for result: JournalArchiveSearchResult) -> some View {
        switch result.kind {
        case .journal:
            JournalDetailView(journalID: result.recordID, recordStore: recordStore,
                              searchContext: result.searchContext)
        case .moment:
            if let record = recordStore.record(withID: result.recordID) {
                RecordDetailView(record: record, recordStore: recordStore)
            } else {
                ContentUnavailableView(String(localized: "순간을 찾을 수 없어요", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale), systemImage: "flame")
            }
        }
    }

}

/// 검색 결과 목록을 어떤 방식으로 그릴지 고른다. 같은 빌드에서 두 방식을 비교하려고 둔 실험용 스위치.
/// 기본값은 KarrotListKit이고, 실행 인자 `-WhisperSearchListEngine swiftui`를 주면 기존 SwiftUI List로 그린다.
enum JournalSearchListEngine: String {
    case karrotListKit, swiftui

    static var current: Self {
        UserDefaults.standard.string(forKey: "WhisperSearchListEngine").flatMap(Self.init(rawValue:)) ?? .karrotListKit
    }
}

/// `navigationDestination(item:)`에 넘기려고 검색 결과를 id 기준으로 비교하는 값으로 감싼다.
private struct SelectedSearchResult: Hashable {
    let result: JournalArchiveSearchResult

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.result.id == rhs.result.id }
    func hash(into hasher: inout Hasher) { hasher.combine(result.id) }
}

private struct JournalSearchResultRow: View {
    let result: JournalArchiveSearchResult

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            Group {
                if result.kind == .journal { FlameBottle(emotion: result.emotion, width: 42) }
                else { FlameCharacter(emotion: result.emotion, size: 38) }
            }
            .frame(width: 44).accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 5) {
                Text("\(result.day.fullDescription) · \(result.kind.label)")
                    .font(.whisperMetadata)
                    .foregroundStyle(Color.whisperAccentText)

                Text(result.title)
                    .font(.whisperHandwriting(22))
                    .foregroundStyle(Color.whisperTextPrimary)
                    .lineLimit(1)

                JournalSearchMatchPreview(result: result)
            }
            .padding(.vertical, 8)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(result.day.fullDescription), \(result.kind.label), \(result.title), \(result.searchContext?.description(for: result.kind) ?? ""), \(result.preview)")
    }
}
