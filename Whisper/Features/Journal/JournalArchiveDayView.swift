import SwiftUI

struct JournalArchiveDayView: View {
    let day: JournalDay
    let recordStore: RecordStore
    /// Opened from a jar: the opened jar sits on top and ✕ closes it.
    var opensJar = false
    @Environment(\.dismiss) private var dismiss
    @State private var selectedPhoto: DiaryPhoto?

    private var jar: DayJar? {
        guard opensJar else { return nil }
        return DayJarShelf.jars(records: recordStore.records, journals: recordStore.journals, calendar: day.calendar)
            .first { $0.day.key == day.key }
    }

    var body: some View {
        let entry = JournalArchiveIndex(records: recordStore.records, journals: recordStore.journals,
                                        calendar: day.calendar).entry(for: day.key)
        let jar = jar
        ScrollView {
            if let jar {
                JarOpenHeader(jar: jar, recordStore: recordStore)
                    .padding(.top, WhisperSpacing.small)
            }
            VStack(alignment: .leading, spacing: WhisperSpacing.xLarge) {
                Text(day.fullDescription)
                    .font(.whisperHandwriting(24))
                    .foregroundStyle(Color.whisperTextPrimary)

                if let entry {
                    if let jar, entry.hasJournal {
                        // Opened from a jar: the diary first, read in place, then the moments it holds.
                        ForEach(entry.journals) { journal in openedDiary(journal) }
                        sealedMoments(jar)
                    } else if entry.hasJournal {
                        VStack(alignment: .leading, spacing: WhisperSpacing.medium) {
                            Text(String(localized: "담긴 하루", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale)).font(.whisperSectionTitle)
                            ForEach(entry.journals) { journal in
                                NavigationLink {
                                    JournalDetailView(journalID: journal.id, recordStore: recordStore)
                                } label: {
                                    journalRow(journal)
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("archive.journalButton")
                            }
                        }
                    }
                    if entry.hasUncollectedMoments {
                        VStack(alignment: .leading, spacing: WhisperSpacing.medium) {
                            Text(String(localized: "아직 담지 않은 순간 · \(entry.uncollectedMoments.count)개", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
                                .font(.whisperSectionTitle)
                            ForEach(entry.uncollectedMoments) { moment in
                                NavigationLink {
                                    RecordDetailView(record: moment, recordStore: recordStore)
                                } label: {
                                    momentRow(moment)
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("archive.momentButton")
                            }
                        }
                    }
                } else {
                    ContentUnavailableView(String(localized: "이날의 기록이 없어요", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale), systemImage: "calendar")
                }
            }
            .foregroundStyle(Color.whisperTextPrimary)
            .padding(.horizontal, WhisperLayout.screenHorizontalPadding)
            .padding(.vertical, WhisperSpacing.large)
            .frame(maxWidth: 700)
            .frame(maxWidth: .infinity)
        }
        .background(Color.whisperBackground)
        .navigationTitle(jar == nil ? String(localized: "날짜별 기록", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale) : "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .navigationBarBackButtonHidden(jar != nil)
        .toolbar {
            if jar != nil {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismiss() }
                        .accessibilityLabel(String(localized: "병 닫기", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
                        .accessibilityIdentifier("jar.closeButton")
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if let entry, entry.hasUncollectedMoments {
                NavigationLink {
                    JournalEditorView(day: day, recordStore: recordStore, existing: entry.journals.first)
                } label: {
                    Text(entry.collectionTitle)
                }
                .buttonStyle(.whisperPrimary)
                .disabled(!entry.canCollect)
                .accessibilityIdentifier("archive.collectButton")
                .padding(.horizontal, WhisperLayout.screenHorizontalPadding)
                .padding(.vertical, WhisperSpacing.small)
                .frame(maxWidth: 700)
                .frame(maxWidth: .infinity)
                .background(Color.whisperBackground)
            }
        }
    }

    /// The day's diary as written, without another tap; editing stays one step away.
    private func openedDiary(_ journal: DailyJournal) -> some View {
        VStack(alignment: .leading, spacing: WhisperSpacing.medium) {
            if !journal.title.isEmpty {
                Text(journal.title)
                    .font(.whisperHandwriting(28))
                    .foregroundStyle(Color.whisperTextPrimary)
                    .accessibilityAddTraits(.isHeader)
            }
            DiaryTextView(document: .constant(recordStore.diaryDocument(for: journal)),
                          isFocused: .constant(false), isEditable: false, minimumHeight: 0, showsRules: true,
                          editorAccessibilityLabel: String(localized: "이날의 일기", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale),
                          onPhotoTap: { selectedPhoto = $0 })
            NavigationLink {
                JournalEditorView(journal: journal, recordStore: recordStore)
            } label: {
                Label(String(localized: "일기 고치기", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale), systemImage: "pencil")
                    .font(.whisperControl)
                    .foregroundStyle(Color.whisperAccentText)
                    .frame(minHeight: 44)
            }
            .accessibilityIdentifier("jar.editJournalButton")
        }
        .sheet(item: $selectedPhoto) { DiaryPhotoViewer(photo: $0) }
    }

    /// The moments sealed in this jar, each opening its moment.
    @ViewBuilder
    private func sealedMoments(_ jar: DayJar) -> some View {
        let moments = jar.flames.compactMap { recordStore.record(withID: $0.id) }
        if !moments.isEmpty {
            VStack(alignment: .leading, spacing: WhisperSpacing.medium) {
                Text(String(localized: "이날의 순간", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
                    .font(.whisperSectionTitle)
                    .accessibilityAddTraits(.isHeader)
                ForEach(moments) { moment in
                    NavigationLink {
                        RecordDetailView(record: moment, recordStore: recordStore)
                    } label: {
                        momentRow(moment)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("jar.momentButton")
                }
            }
        }
    }

    private func journalRow(_ journal: DailyJournal) -> some View {
        HStack(spacing: WhisperSpacing.medium) {
            FlameBottle(emotion: journal.emotion, width: 42)
            VStack(alignment: .leading, spacing: WhisperSpacing.small) {
                Text(journal.title.isEmpty ? String(localized: "이날의 하루", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale) : journal.title)
                    .font(.whisperHandwriting(22))
                    .lineLimit(2)
                Text(journal.body).font(.whisperBody).lineLimit(3)
                    .foregroundStyle(Color.whisperTextSecondary)
                Text(String(localized: "담긴 순간 \(journal.sourceRecordIDs.count)개", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
                    .font(.whisperMetadata).foregroundStyle(Color.whisperTextSecondary)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(Color.whisperTextSecondary)
        }
        .padding(WhisperSpacing.medium)
        .whisperCardStyle(fill: .whisperSurfaceDefault, border: .whisperBorderSubtle)
        .accessibilityElement(children: .combine)
    }

    private func momentRow(_ moment: WhisperRecord) -> some View {
        HStack(spacing: WhisperSpacing.medium) {
            FlameCharacter(emotion: moment.emotion, size: 38).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: WhisperSpacing.small) {
                HStack(spacing: WhisperSpacing.small) {
                    Text(moment.createdAt.formatted(Date.FormatStyle(
                        locale: WhisperLocalization.locale, calendar: day.calendar,
                        timeZone: day.calendar.timeZone).hour().minute()))
                    if let emotion = WhisperEmotion.displayName(for: moment.emotion) { Text(emotion) }
                    if moment.photoData != nil { Image(systemName: "photo").accessibilityLabel(String(localized: "사진 있음", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale)) }
                }
                .font(.whisperMetadata).foregroundStyle(Color.whisperTextSecondary)
                Text(moment.title.isEmpty ? String(localized: "남겨둔 순간", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale) : moment.title).font(.whisperControl).lineLimit(1)
                Text(moment.content).font(.whisperDiaryBody).lineLimit(2).foregroundStyle(Color.whisperTextSecondary)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(Color.whisperTextSecondary)
        }
        .padding(WhisperSpacing.medium)
        .whisperCardStyle(fill: .whisperSurfaceDefault, border: .whisperBorderSubtle)
        .accessibilityElement(children: .combine)
    }
}
