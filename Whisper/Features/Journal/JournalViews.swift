import SwiftUI

struct JournalEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    let recordStore: RecordStore
    @State private var draft: JournalWritingDraft
    @State private var isSaveErrorPresented = false
    @State private var isDiscardConfirmationPresented = false
    @State private var isDraftErrorPresented = false
    @State private var didFinish = false
    @State private var isBodyFocused = false
    @State private var selectedPhoto: DiaryPhoto?
    @State private var recoveryDate: Date
    /// Called once the diary is saved; the home screen then seals the day in its jar.
    private var savedAction: ((DailyJournal) -> Void)?
    /// A flame shown open in the row when the editor appears (screenshots, previews).
    private var initialFlameID: UUID?
    /// The stretch of the diary that came from the flame just tapped, shown for a moment.
    @State private var highlightedRange: NSRange?
    @State private var highlightTask: Task<Void, Never>?

    init(date: Date, recordStore: RecordStore) {
        self.init(day: JournalDay(date: date), recordStore: recordStore)
    }

    init(journal: DailyJournal, recordStore: RecordStore) {
        self.init(day: JournalDay(date: journal.displayDate), recordStore: recordStore, existing: journal)
    }

    init(day: JournalDay, recordStore: RecordStore, existing: DailyJournal? = nil) {
        self.recordStore = recordStore
        _recoveryDate = State(initialValue: day.date)
        _draft = State(initialValue: Self.makeDraft(day: day, recordStore: recordStore, existing: existing))
    }

    /// The day's draft: the saved diary (or a fresh one composed from the day's moments), a draft left
    /// open earlier, and any moments recorded since, appended at the end. A sealed day keeps one diary.
    static func makeDraft(day: JournalDay, recordStore: RecordStore, existing: DailyJournal? = nil) -> JournalWritingDraft {
        let journal = existing ?? recordStore.journal(on: day)
        let restored = recordStore.writingDraftStore.journalDraft(on: day, existingJournalID: journal?.id)
        let moments = recordStore.uncollectedMoments(on: day)
        let value = restored ?? JournalWritingDraft(day: day, existing: journal, records: journal == nil ? moments : [])
        let prepared = recordStore.prepareJournalDraft(value, existing: journal)
        return prepared.includingNewMoments(from: moments,
            documents: Dictionary(uniqueKeysWithValues: moments.map { ($0.id, recordStore.diaryDocument(for: $0)) }))
    }

    init(draft: JournalWritingDraft, recordStore: RecordStore) {
        self.recordStore = recordStore
        _recoveryDate = State(initialValue: draft.day.date)
        let journal = recordStore.journals.first { $0.id == draft.existingJournalID }
        let moments = recordStore.uncollectedMoments(on: draft.day)
        let prepared = recordStore.prepareJournalDraft(draft, existing: journal)
        _draft = State(initialValue: prepared.includingNewMoments(from: moments,
            documents: Dictionary(uniqueKeysWithValues: moments.map { ($0.id, recordStore.diaryDocument(for: $0)) })))
    }

    /// Runs `action` after the diary is saved, before the editor closes.
    func onSaved(_ action: @escaping (DailyJournal) -> Void) -> Self {
        var copy = self
        copy.savedAction = action
        return copy
    }

    func selectingFlame(_ id: UUID?) -> Self {
        var copy = self
        copy.initialFlameID = id
        return copy
    }

    /// Flames gathered since the diary was last saved: they go into the jar this time.
    private var newFlameIDs: Set<UUID> {
        // A first diary takes every flame; "새로" only means something when adding to a sealed jar.
        guard let saved = recordStore.journals.first(where: { $0.id == draft.existingJournalID }) else { return [] }
        return Set(draft.sourceRecordIDs).subtracting(saved.sourceRecordIDs)
    }

    /// Shows, for a moment, the paragraph that came from the tapped flame. Nothing if it was rewritten.
    private func highlightMoment(_ id: UUID?) {
        highlightTask?.cancel()
        guard let id, let record = recordStore.record(withID: id),
              let range = JournalMomentRange.find(record.content, in: draft.body) else {
            highlightedRange = nil
            return
        }
        withAnimation(.easeOut(duration: 0.2)) { highlightedRange = range }
        highlightTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.2))
            guard !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: 0.3)) { highlightedRange = nil }
        }
    }

    /// The day's flames stay on top while the diary is written.
    private var dayFlames: [WhisperRecord] {
        draft.sourceRecordIDs.compactMap { recordStore.record(withID: $0) }.sorted { $0.createdAt < $1.createdAt }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if !dayFlames.isEmpty {
                    DayFlameRow(records: dayFlames, calendar: draft.day.calendar, selectedID: initialFlameID,
                                newIDs: newFlameIDs, onSelect: highlightMoment)
                        .padding(.horizontal, -12)
                }
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .top) {
                        Text(draft.day.fullDescription)
                            .font(.whisperMetadata)
                            .foregroundStyle(Color.whisperTextSecondary)
                        Spacer(minLength: 12)
                        Menu {
                            ForEach(WhisperEmotion.selectableCases) { emotion in
                                Button(emotion.displayName) { draft.representativeEmotion = emotion.rawValue }
                            }
                        } label: {
                            FlameCharacter(emotion: draft.representativeEmotion, size: 38)
                                .frame(minWidth: 44, minHeight: 44)
                        }
                        .accessibilityLabel(String(localized: "대표 감정 바꾸기, 현재 \(WhisperEmotion.displayName(for: draft.representativeEmotion) ?? String(localized: "선택 안 함", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
                    }
                    TextField(String(localized: "이 하루의 제목 · 선택 사항", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale), text: $draft.title, axis: .vertical)
                        .font(.whisperHandwriting(28))
                        .foregroundStyle(Color.whisperTextPrimary)
                        .accessibilityIdentifier("journal.titleField")
                    Rectangle().fill(Color.whisperDivider).frame(height: 1)
                }
                WritingDraftErrorView(message: recordStore.writingDraftStore.errorMessage) { persistDraft() }
                if isOriginalDeleted {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(String(localized: "원본 일기가 삭제되었어요", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
                            .font(.whisperAction)
                        Text(String(localized: "작성한 초안은 남아 있어요. 날짜를 선택해 새 일기로 저장할 수 있어요.", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
                            .font(.whisperBody)
                        DatePicker(String(localized: "복구할 날짜", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale), selection: $recoveryDate, displayedComponents: .date)
                            .environment(\.calendar, draft.day.calendar)
                            .environment(\.timeZone, draft.day.calendar.timeZone)
                            .accessibilityIdentifier("journal.recoveryDatePicker")
                    }
                    .foregroundStyle(Color.whisperTextPrimary)
                }
                DiaryTextView(document: Binding(
                    get: { draft.document ?? DiaryDocument(text: draft.body) },
                    set: { draft.document = $0; draft.body = $0.text }
                ), isFocused: $isBodyFocused, minimumHeight: 260, showsRules: true,
                   placeholder: String(localized: "오늘을 돌아보며 적어보세요.", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale),
                   accessibilityIdentifier: "journal.bodyField",
                   onPhotoTap: { selectedPhoto = $0 },
                   highlight: highlightedRange)
                // The day's moments are the flame row above, so their list is not repeated here.
            }
            .padding(.horizontal, 30)
            .padding(.top, 18)
            .padding(.bottom, 50)
            .frame(maxWidth: 700)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color.whisperBackground)
        .navigationTitle(String(localized: "나의 하루", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden()
        .toolbar {
            // Closing keeps the draft; deleting it is tucked into the more menu, away from "다 썼어요".
            ToolbarItemGroup(placement: .topBarLeading) {
                Button(role: .close) { dismiss() }
                    .accessibilityLabel(String(localized: "닫기", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
                    .accessibilityHint(String(localized: "작성 중인 초안을 보관해요.", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
                    .accessibilityIdentifier("journal.closeButton")
                Menu {
                    Button(String(localized: "초안 삭제", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale), systemImage: "trash", role: .destructive) {
                        isDiscardConfirmationPresented = true
                    }
                    .accessibilityHint(String(localized: "작성 중인 초안만 삭제해요.", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
                    .accessibilityIdentifier("journal.discardDraftButton")
                } label: {
                    Image(systemName: "ellipsis").frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel(String(localized: "더보기", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
                .accessibilityIdentifier("journal.moreMenu")
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(isOriginalDeleted ? String(localized: "새 일기로 저장", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale) : String(localized: "다 썼어요", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale), action: save)
                    .font(.whisperAction)
                    .tint(Color.whisperAccent)
                    .disabled(draft.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityHint(String(localized: "일기를 저장하고 오늘을 병에 담아요.", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
                    .accessibilityIdentifier("journal.saveButton")
            }

        }
        .sheet(item: $selectedPhoto) { photo in
            DiaryPhotoViewer(photo: photo, onCaptionChange: { draft.setPhotoCaption($0, id: photo.id) })
        }
        .onAppear {
            persistDraft()
            if let initialFlameID { highlightMoment(initialFlameID) }
        }
        .onChange(of: draft) { _, _ in persistDraft() }
        .onChange(of: scenePhase) { _, phase in if phase != .active { persistDraft() } }
        .onDisappear { persistDraft() }
        .writingSession(didFinish ? nil : .journal(draft.id))
        .confirmationDialog(String(localized: "작성 중인 일기 초안을 삭제할까요?", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale), isPresented: $isDiscardConfirmationPresented, titleVisibility: .visible) {
            Button(String(localized: "삭제", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale), role: .destructive) {
                guard recordStore.writingDraftStore.discard(id: draft.id) else {
                    isDraftErrorPresented = true
                    return
                }
                didFinish = true
                dismiss()
            }
            Button(String(localized: "계속 작성", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale), role: .cancel) {}
        } message: {
            Text(String(localized: "이미 저장한 일기와 원본 순간은 그대로 남아요.", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
        }
        .alert(String(localized: "초안을 보관할 수 없어요", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale), isPresented: $isDraftErrorPresented) {
            Button(String(localized: "확인", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale), role: .cancel) {}
        } message: {
            Text(String(localized: "작성한 내용은 이 화면에 남아 있어요. 임시 저장을 다시 시도해 주세요.", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
        }
        .alert(String(localized: "일기를 저장할 수 없어요", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale), isPresented: $isSaveErrorPresented) {
            Button(String(localized: "확인", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale), role: .cancel) {}
        } message: {
            Text(recordStore.journalDraftSaveFailure?.message ?? JournalDraftSaveFailure.storageFailure.message)
        }
    }

    @discardableResult
    private func persistDraft() -> Bool { didFinish || recordStore.writingDraftStore.save(draft) }

    private var isOriginalDeleted: Bool {
        draft.existingJournalID.map { originalID in
            !recordStore.journals.contains { $0.id == originalID }
        } ?? false
    }

    private func save() {
        let recoveryDay = isOriginalDeleted ? JournalDay(date: recoveryDate, calendar: draft.day.calendar) : nil
        guard let saved = recordStore.saveJournalDraft(draft, recoveringDeletedJournalOn: recoveryDay) else {
            isSaveErrorPresented = true
            return
        }
        didFinish = true
        // Before closing, in the same update, so the home screen still has the flames to seal.
        savedAction?(saved)
        dismiss()
    }
}

struct DiaryPageHeader: View {
    let date: String
    let title: String
    let emotion: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                Text(date).font(.whisperMetadata).foregroundStyle(Color.whisperTextSecondary)
                Spacer(minLength: 12)
                FlameCharacter(emotion: emotion, size: 38)
                    .accessibilityLabel(WhisperEmotion.displayName(for: emotion) ?? String(localized: "남긴 마음", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
            }
            if !title.isEmpty {
                Text(title).font(.whisperHandwriting(28)).foregroundStyle(Color.whisperTextPrimary)
            }
            Rectangle().fill(Color.whisperDivider).frame(height: 1)
        }
    }
}

struct DiarySourcesView: View {
    let ids: [UUID]
    let recordStore: RecordStore
    var searchContext: JournalSearchContext? = nil
    @State private var isExpanded = false

    private var orderedIDs: [UUID] {
        let matches = Set(ids.filter { id in
            recordStore.record(withID: id).flatMap { matchedSnippet(for: $0) } != nil
        })
        return ids.filter { matches.contains($0) } + ids.filter { !matches.contains($0) }
    }

    private func matchedSnippet(for record: WhisperRecord) -> String? {
        guard let query = searchContext?.query else { return nil }
        return ([record.content, record.title] + WhisperEmotion.searchNames(for: record.emotion)).lazy.compactMap {
            JournalSearchSnippet.make(in: $0, query: query)
        }.first
    }

    var body: some View {
        if !ids.isEmpty {
            DisclosureGroup(String(localized: "담아 둔 순간 · \(ids.count)개", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale), isExpanded: $isExpanded) {
                ForEach(orderedIDs, id: \.self) { id in sourceRow(id).padding(.vertical, 6) }
            }
            .font(.whisperControl)
            .foregroundStyle(Color.whisperTextSecondary)
            .onChange(of: searchContext, initial: true) { _, context in
                isExpanded = context?.opensSources == true
            }
        }
    }

    @ViewBuilder
    private func sourceRow(_ id: UUID) -> some View {
        if let record = recordStore.record(withID: id) {
            NavigationLink {
                RecordDetailView(record: record, recordStore: recordStore)
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(record.title)
                    Text(record.createdAt.whisperDateTimeDescription)
                        .font(.whisperCaption)
                        .foregroundStyle(Color.whisperTextSecondary)
                    if record.photoData != nil { Label(String(localized: "사진 있음", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale), systemImage: "photo").font(.whisperCaption) }
                    if let context = searchContext,
                       let snippet = matchedSnippet(for: record) {
                        JournalSearchHighlightedText(text: snippet, query: context.query)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 4)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityLabel(String(localized: "출처 순간, \(record.title), \(matchedSnippet(for: record) ?? ""), 원본 상세 열기", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
            .accessibilityIdentifier("archive.search.source.\(id)")
        } else {
            Label(String(localized: "삭제된 순간 · 원본을 볼 수 없어요", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale), systemImage: "minus.circle")
        }
    }
}

struct JournalDetailView: View {
    @Environment(\.dismiss) private var dismiss
    let journalID: UUID
    let recordStore: RecordStore
    var searchContext: JournalSearchContext? = nil
    @State private var isDeleteConfirmationPresented = false
    @State private var isDeleteErrorPresented = false
    @State private var selectedPhoto: DiaryPhoto?

    var body: some View {
        Group {
            if let journal {
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        DiaryPageHeader(date: journal.displayDate.whisperFullDayDescription,
                                        title: journal.title, emotion: journal.emotion)
                        DiaryTextView(document: .constant(recordStore.diaryDocument(for: journal)),
                                      isFocused: .constant(false), isEditable: false,
                                      minimumHeight: 0, showsRules: true,
                                      onPhotoTap: { selectedPhoto = $0 })
                        DiarySourcesView(ids: journal.sourceRecordIDs, recordStore: recordStore,
                                         searchContext: searchContext)
                            .padding(.top, 18)
                    }
                    .padding(.horizontal, 30)
                    .padding(.top, 18)
                    .padding(.bottom, 50)
                    .frame(maxWidth: 700)
                    .frame(maxWidth: .infinity)
                }
            } else {
                ContentUnavailableView(String(localized: "일기를 찾을 수 없어요", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale), systemImage: "book.closed")
            }
        }
        .sheet(item: $selectedPhoto) { DiaryPhotoViewer(photo: $0) }
        .background(Color.whisperBackground)
        .navigationTitle(String(localized: "나의 하루", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let journal {
                ToolbarItem(placement: .confirmationAction) {
                    NavigationLink(String(localized: "수정", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale)) {
                        JournalEditorView(journal: journal, recordStore: recordStore)
                    }
                    .accessibilityLabel(String(localized: "일기 수정", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button(String(localized: "일기 삭제", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale), systemImage: "trash", role: .destructive) {
                            isDeleteConfirmationPresented = true
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                    }
                    .accessibilityLabel(String(localized: "일기 메뉴", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
                }
            }
        }
        .alert(String(localized: "이 일기를 삭제할까요?", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale), isPresented: $isDeleteConfirmationPresented) {
            Button(String(localized: "취소", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale), role: .cancel) {}
            Button(String(localized: "일기 삭제", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale), role: .destructive, action: delete)
        } message: {
            Text(String(localized: "완성한 일기의 본문, 감정, 회고와 출처 연결이 삭제돼요. 순간 원본과 그 사진은 그대로 남아요. 삭제한 일기는 복구할 수 없어요.", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
        }
        .alert(String(localized: "일기를 삭제할 수 없어요", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale), isPresented: $isDeleteErrorPresented) {
            Button(String(localized: "확인", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale), role: .cancel) {}
        } message: {
            Text(String(localized: "일기는 그대로 남아 있어요. 잠시 후 다시 시도해 주세요.", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
        }
    }

    private var journal: DailyJournal? {
        recordStore.journals.first { $0.id == journalID }
    }

    private func delete() {
        guard let journal, recordStore.deleteJournal(journal) else {
            isDeleteErrorPresented = true
            return
        }
        dismiss()
    }
}
