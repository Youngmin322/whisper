import SwiftUI

/// A hard feeling was just saved; the home screen may offer a good day's jar.
struct GoodDayRequest: Equatable {
    let id = UUID()
    let emotion: String?
}

/// Today's flames. The day ends in three steps: wrap up ("오늘 하루 정리할까요?"), write the diary with
/// the flames still here, and only then seal them slowly in the day's jar, which flies to the shelf.
struct FlameHomeScreen: View {
    let day: JournalDay
    let records: [WhisperRecord]
    let recordStore: RecordStore
    let isRecording: Bool
    var goodDayRequest: GoodDayRequest? = nil
    let onAddMoment: () -> Void
    let onOpenCollection: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("lastJournalCollectionProposalDay") private var lastProposalDay = ""
    @AppStorage("goodDayLastSuggestedAt") private var goodDayLastSuggestedAt = 0.0
    @AppStorage("goodDaySuggestionsOff") private var goodDaySuggestionsOff = false
    @AppStorage("goodDayRecentlyOpened") private var goodDayRecentlyOpened = ""
    @State private var selectedRecordID: UUID?
    @State private var isRecordPresented = false
    @State private var isJournalPresented = false
    @State private var isSettingsPresented = false
    @State private var journalDay: JournalDay?
    @State private var isWrapUpPresented = false

    // Sealing
    @State private var pendingSealing: DayJarSealingRequest?
    @State private var sealing: DayJarSealingRequest?
    @State private var flameOrigins: [UUID: CGPoint] = [:]
    @State private var positionRequest: UUID?
    @State private var fieldFrame: CGRect = .zero
    @State private var shelfFrame: CGRect = .zero

    // "Open a good day?"
    @State private var goodDay: DayJar?
    @State private var openedDay: JournalDay?
    @State private var isOpenedDayPresented = false
    @State private var pendingGoodDay: GoodDayRequest?

    static let space = "home"

    var body: some View {
        VStack(spacing: 0) {
            HomeToolbarView(day: day, onOpenSettings: { isSettingsPresented = true },
                            onOpenCollection: onOpenCollection)
                .disabled(sealing != nil)
                .opacity(sealing == nil ? 1 : 0.45)
                .onPreferenceChange(ShelfButtonFrameKey.self) { shelfFrame = $0 }

            Group {
                if fieldRecords.isEmpty {
                    emptyState
                } else {
                    TodayFlameField(
                        records: fieldRecords,
                        collectionStartedAt: nil,
                        onSelect: openRecord,
                        isPaused: isRecording,
                        hidesFlames: sealing != nil,
                        positionRequest: positionRequest,
                        positionSpace: .named(Self.space),
                        onPositions: startSealing
                    )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: { fieldFrame = $0 }
            .overlay(alignment: .bottom) {
                if let goodDay, sealing == nil {
                    GoodDayNote(jar: goodDay, onOpen: { open(goodDay) },
                                onDismiss: { dismissGoodDay() },
                                onStopAsking: { goodDaySuggestionsOff = true; dismissGoodDay() })
                        .padding(.horizontal, WhisperLayout.screenHorizontalPadding)
                        .padding(.bottom, WhisperSpacing.small)
                        .transition(.opacity)
                }
            }
        }
        .coordinateSpace(.named(Self.space))
        .overlay {
            if let sealing {
                DayJarSealingView(request: sealing, origins: flameOrigins, field: fieldFrame,
                                  shelfTarget: CGPoint(x: shelfFrame.minX + 14, y: shelfFrame.midY),
                                  reduceMotion: reduceMotion, onFinish: finishSealing)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.whisperBackground.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        // The sealing has the whole screen; the buttons come back when the jar is on the shelf.
        .toolbar(sealing == nil ? .automatic : .hidden, for: .bottomBar)
        .toolbar {
            ToolbarSpacer(.flexible, placement: .bottomBar)

            ToolbarItem(placement: .bottomBar) {
                Button { isWrapUpPresented = true } label: {
                    HStack(spacing: 6) {
                        Image("Jar").renderingMode(.original).resizable().scaledToFit()
                            .frame(width: 18, height: 22)
                            .accessibilityHidden(true)
                        Text(String(localized: "하루 정리", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
                            .font(.whisperControl)
                            .foregroundStyle(Color.whisperTextPrimary)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 4)
                }
                .disabled(records.isEmpty || sealing != nil)
                .accessibilityIdentifier("home.journalButton")
                .accessibilityHint(String(localized: "오늘의 불꽃을 다시 보며 일기를 쓰고 병에 담아요.", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
            }

            ToolbarSpacer(.fixed, placement: .bottomBar)

            ToolbarItem(placement: .bottomBar) {
                HomeActionButton(title: String(localized: "순간 남기기", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale), image: Image(systemName: "plus"), action: onAddMoment)
                    .accessibilityIdentifier("home.recordButton")
                    .disabled(sealing != nil)
            }
        }
        .navigationDestination(isPresented: $isRecordPresented) {
            if let selectedRecordID,
               let record = recordStore.record(withID: selectedRecordID) {
                RecordDetailView(record: record, recordStore: recordStore)
            }
        }
        .navigationDestination(isPresented: $isJournalPresented) {
            if let journalDay {
                JournalEditorView(day: journalDay, recordStore: recordStore)
                    .onSaved { journal in prepareSealing(journal, day: journalDay) }
            }
        }
        .navigationDestination(isPresented: $isOpenedDayPresented) {
            if let openedDay { JournalArchiveDayView(day: openedDay, recordStore: recordStore, opensJar: true) }
        }
        .navigationDestination(isPresented: $isSettingsPresented) {
            SettingsView(recordStore: recordStore)
        }
        .sheet(isPresented: $isWrapUpPresented) {
            wrapUp
                .presentationDetents([.height(420), .large])
                .presentationDragIndicator(.visible)
        }
        .task {
            while !Task.isCancelled {
                proposeWrapUpIfNeeded()
                do { try await Task.sleep(for: .seconds(60)) } catch { return }
            }
        }
        .onChange(of: records.count) { _, _ in proposeWrapUpIfNeeded() }
        .onChange(of: isJournalPresented) { _, presented in
            if !presented { beginSealingAfterReturn() }
        }
        .onChange(of: isRecording) { _, recording in
            if !recording {
                proposeWrapUpIfNeeded()
                considerGoodDay()
            }
        }
        .onChange(of: goodDayRequest) { _, request in
            pendingGoodDay = request
            considerGoodDay()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { proposeWrapUpIfNeeded() }
        }
        .onChange(of: day) { _, _ in proposeWrapUpIfNeeded() }
    }

    /// While a day is being sealed the field keeps the flames that are going in, so they leave from where they stood.
    private var fieldRecords: [WhisperRecord] {
        (sealing ?? pendingSealing)?.records ?? records
    }

    private var emptyState: some View {
        let sealed = recordStore.journal(on: day) != nil
        return VStack(spacing: 12) {
            Spacer()
            Text(sealed
                 ? String(localized: "오늘을 병에 담았어요", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale)
                 : String(localized: "아직 오늘의 불꽃이 없어요", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
                .font(.whisperHandwriting(24))
                .foregroundStyle(Color.whisperTextPrimary)
            Text(sealed
                 ? String(localized: "선반에 놓아 둘게요", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale)
                 : String(localized: "떠오른 순간 하나를 남겨보세요", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
                .font(.whisperBody)
                .foregroundStyle(Color.whisperTextSecondary)
            Spacer()
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, WhisperLayout.screenHorizontalPadding)
        .frame(maxWidth: .infinity)
    }

    // MARK: Wrapping up

    private var wrapUp: some View {
        DayWrapUpSheet(day: day, flameCount: records.count) {
            isWrapUpPresented = false
            openDiary()
        } onLater: {
            isWrapUpPresented = false
        }
    }

    /// At 10 pm, once a day, the same wrap-up sheet as the button.
    private func proposeWrapUpIfNeeded() {
        guard !isRecording,
              sealing == nil, pendingSealing == nil,
              Calendar.current.component(.hour, from: .now) >= 22,
              !records.isEmpty,
              recordStore.journal(on: day) == nil
        else { return }
        let today = day.key
        guard lastProposalDay != today else { return }
        lastProposalDay = today
        isWrapUpPresented = true
    }

    private func openRecord(_ id: UUID) {
        guard sealing == nil else { return }
        selectedRecordID = id
        isRecordPresented = true
    }

    /// The diary opens straight away; nothing is collected until it is saved.
    private func openDiary() {
        guard !records.isEmpty, sealing == nil else { return }
        journalDay = day
        isJournalPresented = true
    }

    // MARK: Sealing

    /// Called by the diary as it saves, in the same update, while the flames are still on the field.
    private func prepareSealing(_ journal: DailyJournal, day: JournalDay) {
        let collected = Set(journal.sourceRecordIDs)
        let going = records.filter { collected.contains($0.id) }
        guard !going.isEmpty else { return }
        let goingIDs = Set(going.map(\.id))
        let existing = journal.sourceRecordIDs
            .filter { !goingIDs.contains($0) }
            .compactMap { recordStore.record(withID: $0).map { DayJarFlame(record: $0) } }
            .sorted { $0.createdAt < $1.createdAt }
        pendingSealing = DayJarSealingRequest(
            day: day, records: going, existing: existing,
            label: DayJarLabel(date: DayJarText.labelDate(day),
                               line: DayJar.line(title: journal.title, body: journal.body, limit: 12)))
    }

    /// Back on the home screen: wait for the page to settle, then ask the field where the flames are.
    private func beginSealingAfterReturn() {
        journalDay = nil
        guard pendingSealing != nil else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(0.45))
            positionRequest = UUID()
        }
    }

    private func startSealing(_ positions: [UUID: CGPoint]) {
        guard let pendingSealing else { return }
        flameOrigins = positions
        sealing = pendingSealing
        self.pendingSealing = nil
    }

    private func finishSealing() {
        withAnimation(.easeOut(duration: 0.25)) {
            sealing = nil
            flameOrigins = [:]
        }
    }

    // MARK: "Open a good day?"

    private func considerGoodDay() {
        guard let request = pendingGoodDay, !isRecording, sealing == nil else { return }
        pendingGoodDay = nil
        var random = SystemRandomNumberGenerator()
        let now = Date.now
        let jars = DayJarShelf.jars(records: recordStore.records, journals: recordStore.journals, calendar: day.calendar)
        guard let jar = GoodDaySuggestion.pick(
            savedEmotion: request.emotion, jars: jars, today: day, now: now,
            lastSuggestedAt: goodDayLastSuggestedAt > 0 ? Date(timeIntervalSince1970: goodDayLastSuggestedAt) : nil,
            isOff: goodDaySuggestionsOff,
            recentlyOpened: .init(storage: goodDayRecentlyOpened), using: &random) else { return }
        goodDayLastSuggestedAt = now.timeIntervalSince1970
        withAnimation(.easeOut(duration: 0.4)) { goodDay = jar }
        let shown = jar.id
        Task { @MainActor in
            // Leaves by itself after 10 seconds.
            try? await Task.sleep(for: .seconds(10))
            if goodDay?.id == shown { dismissGoodDay() }
        }
    }

    private func dismissGoodDay() {
        withAnimation(.easeIn(duration: 0.3)) { goodDay = nil }
    }

    private func open(_ jar: DayJar) {
        var recent = GoodDaySuggestion.RecentlyOpened(storage: goodDayRecentlyOpened)
        recent.record(jar.day.key, now: .now)
        goodDayRecentlyOpened = recent.storage
        dismissGoodDay()
        openedDay = jar.day
        isOpenedDayPresented = true
    }
}

/// "오늘 하루 정리할까요?" — from the button, or offered once at 10 pm. The flames stay where they are.
struct DayWrapUpSheet: View {
    let day: JournalDay
    let flameCount: Int
    var now = Date.now
    let onStart: () -> Void
    let onLater: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(String(localized: "\(now.formatted(Date.FormatStyle(locale: WhisperLocalization.locale, calendar: day.calendar, timeZone: day.calendar.timeZone).hour().minute())) · 하루 마무리", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
                    .font(.whisperMetadata)
                    .foregroundStyle(Color.whisperAccentText)
                    .padding(.top, 40)
                Text(String(localized: "오늘 하루 정리할까요?", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
                    .font(.custom("NotoSansKR-Thin", size: 22, relativeTo: .title2).weight(.medium))
                    .foregroundStyle(Color.whisperTextPrimary)
                    .padding(.top, 14)
                    .accessibilityAddTraits(.isHeader)
                Text(String(localized: "오늘의 불꽃 \(flameCount)개를 다시 보며 일기를 써요. 다 쓰면 병에 담아 선반에 둘게요. 불꽃은 그대로 있어요.", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
                    .font(.whisperBody)
                    .foregroundStyle(Color.whisperTextSecondary)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 16)
                Button(String(localized: "정리하기", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale), action: onStart)
                    .buttonStyle(.whisperPrimary)
                    .padding(.top, 28)
                    .accessibilityIdentifier("home.wrapUp.startButton")
                Button(String(localized: "나중에", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale), action: onLater)
                    .font(.whisperControl)
                    .foregroundStyle(Color.whisperAccentText)
                    .frame(maxWidth: .infinity, minHeight: 52)
            }
            .padding(.horizontal, 30)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Color.whisperBackground.ignoresSafeArea())
    }
}

/// "좋았던 날 병 하나 열어 볼까요?" — a quiet note after a hard moment, at most once a week.
struct GoodDayNote: View {
    let jar: DayJar
    let onOpen: () -> Void
    let onDismiss: () -> Void
    let onStopAsking: () -> Void

    var body: some View {
        VStack(alignment: .trailing, spacing: WhisperSpacing.xSmall) {
            HStack(alignment: .top, spacing: WhisperSpacing.small) {
                VStack(alignment: .leading, spacing: WhisperSpacing.xSmall) {
                    Text(String(localized: "좋았던 날 병 하나 열어 볼까요?", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
                        .font(.whisperHandwriting(22))
                        .foregroundStyle(Color.whisperTextPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(verbatim: [jar.day.date.formatted(Date.FormatStyle(locale: WhisperLocalization.locale, calendar: jar.day.calendar, timeZone: jar.day.calendar.timeZone).month(.wide).day()), jar.labelLine].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.whisperMetadata)
                        .foregroundStyle(Color.whisperTextSecondary)
                    HStack(spacing: WhisperSpacing.medium) {
                        Button(String(localized: "열어 보기", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale), action: onOpen)
                            .buttonStyle(.whisperPrimary(size: .compact))
                            .fixedSize()
                            .accessibilityIdentifier("home.goodDay.openButton")
                        Button(String(localized: "괜찮아요", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale), action: onDismiss)
                            .font(.whisperControl)
                            .foregroundStyle(Color.whisperAccentText)
                            .frame(minHeight: 44)
                    }
                    .padding(.top, WhisperSpacing.xSmall)
                }
                Spacer(minLength: 0)
                DayJarView(flames: jar.flames, width: 52)
                    .padding(10)
                    .background(Circle().fill(Color(red: 1, green: 0.83, blue: 0.47).opacity(0.28)))
            }
            .padding(WhisperSpacing.large)
            .background(Color.whisperSurfaceDefault, in: RoundedRectangle(cornerRadius: 6))
            .overlay(alignment: .top) {
                // A strip of tape holds the note.
                Rectangle().fill(Color(red: 0.95, green: 0.86, blue: 0.80)).frame(width: 72, height: 18).offset(y: -9)
                    .accessibilityHidden(true)
            }
            .shadow(color: Color.brown.opacity(0.12), radius: 6, y: 3)
            .rotationEffect(.degrees(-1))
            Button(String(localized: "그만 묻기", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale), action: onStopAsking)
                .font(.whisperCaption)
                .foregroundStyle(Color.whisperTextSecondary)
                .frame(minHeight: 44)
                .padding(.trailing, WhisperSpacing.small)
                .accessibilityHint(String(localized: "이 쪽지를 다시 띄우지 않아요.", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home.goodDayNote")
    }
}

private struct HomeActionButton: View {
    let title: String
    let image: Image
    var usesOriginalColors = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            image
                .renderingMode(usesOriginalColors ? .original : .template)
                .resizable()
                .scaledToFit()
                .frame(width: 20, height: 24)
                .accessibilityHidden(true)
        }
        .font(.system(size: 20, weight: .medium))
        .buttonStyle(.automatic)
        .buttonBorderShape(.circle)
        .controlSize(.regular)
        .tint(Color.whisperAccent)
        .accessibilityLabel(title)
    }
}

/// The toolbar's shelf button reports where it is, so a sealed jar can fly into it.
struct ShelfButtonFrameKey: PreferenceKey {
    static let defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if next != .zero { value = next }
    }
}
