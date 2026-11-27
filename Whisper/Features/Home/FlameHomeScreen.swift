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
    /// Where the field and the shelf button are. Kept outside view state on purpose: writing a
    /// frame into state redraws the screen, and on iPhone Duo that redraw moved the frame again,
    /// so layout never settled. The sealing reads these once, when it starts.
    @State private var geometry = HomeGeometry()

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
                .onPreferenceChange(ShelfButtonFrameKey.self) { [geometry] in geometry.shelf = $0 }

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
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: { [geometry] in geometry.field = $0 }
            .overlay(alignment: .bottom) {
                Group {
                    if let goodDay, sealing == nil {
                        GoodDayNote(jar: goodDay, onOpen: { open(goodDay) },
                                    onDismiss: { dismissGoodDay() },
                                    onStopAsking: { goodDaySuggestionsOff = true; dismissGoodDay() })
                    } else if isRefill, sealing == nil, pendingSealing == nil {
                        RefillPrompt(count: records.count, onStart: openDiary)
                    }
                }
                .padding(.horizontal, WhisperLayout.screenHorizontalPadding)
                // Above the bottom buttons.
                .padding(.bottom, WhisperSize.controlCompact + WhisperSpacing.large)
                .transition(.opacity)
            }
        }
        .coordinateSpace(.named(Self.space))
        .overlay {
            if let sealing {
                DayJarSealingView(request: sealing, origins: flameOrigins, field: geometry.field,
                                  shelfTarget: CGPoint(x: geometry.shelf.minX + 14, y: geometry.shelf.midY),
                                  reduceMotion: reduceMotion, onFinish: finishSealing)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.whisperBackground.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        // Drawn over the screen instead of in the system bottom bar: on iPhone Duo a titled
        // bottom-bar button and the top margin kept re-measuring each other, and layout never settled.
        // An overlay does not change the safe area, so it cannot start that loop.
        .overlay(alignment: .bottomTrailing) {
            if sealing == nil { bottomButtons }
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

    private var bottomButtons: some View {
        HStack(spacing: WhisperSpacing.small) {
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
                .padding(.horizontal, WhisperSpacing.medium)
                .frame(minHeight: WhisperSize.controlCompact)
                .contentShape(Capsule())
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.capsule)
            .disabled(records.isEmpty)
            .accessibilityIdentifier("home.journalButton")
            .accessibilityHint(String(localized: "오늘의 불꽃을 다시 보며 일기를 쓰고 병에 담아요.", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))

            Button(action: onAddMoment) {
                Image(systemName: "plus")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(Color.whisperAccent)
                    .frame(width: WhisperSize.controlCompact, height: WhisperSize.controlCompact)
                    .contentShape(Circle())
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .accessibilityLabel(String(localized: "순간 남기기", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
            .accessibilityIdentifier("home.recordButton")
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .padding(.horizontal, WhisperLayout.screenHorizontalPadding)
        .padding(.bottom, WhisperSpacing.xSmall)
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

    /// Today is already in its jar and new flames came since: they go into the same jar.
    private var isRefill: Bool { !records.isEmpty && recordStore.journal(on: day) != nil }

    private var wrapUp: some View {
        DayWrapUpSheet(day: day, flameCount: records.count, isRefill: isRefill) {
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
        pendingSealing = DayJarSealingRequest.make(journal: journal, day: day, field: records, recordStore: recordStore)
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

/// "오늘 병에 하나 더 넣을까요?" — after the day is sealed, a new flame on the field offers to join the same jar.
struct RefillPrompt: View {
    let count: Int
    let onStart: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        // At accessibility sizes the button goes under the words instead of squeezing beside them.
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: WhisperSpacing.small))
            : AnyLayout(HStackLayout(spacing: WhisperSpacing.small))
        layout {
            Image("Jar").renderingMode(.original).resizable().scaledToFit()
                .frame(width: 22, height: 27)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(String(localized: "오늘 병에 하나 더 넣을까요?", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
                    .font(.whisperHandwriting(19))
                    .foregroundStyle(Color.whisperTextPrimary)
                Text(String(localized: "새 불꽃 \(count)개를 오늘 일기에 이어 붙여요", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
                    .font(.whisperCaption)
                    .foregroundStyle(Color.whisperTextSecondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 0) }
            Button(action: onStart) {
                Text(String(localized: "넣기", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
                    .padding(.horizontal, WhisperSpacing.large)
            }
                .buttonStyle(.whisperPrimary(size: .compact))
                .fixedSize()
                .accessibilityHint(String(localized: "오늘 일기를 열어 새 순간을 이어 붙이고, 다 쓰면 같은 병에 담아요.", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
                .accessibilityIdentifier("home.refillButton")
        }
        .padding(WhisperSpacing.medium)
        .background(Color.whisperSurfaceDefault, in: RoundedRectangle(cornerRadius: WhisperRadius.medium))
        .overlay(RoundedRectangle(cornerRadius: WhisperRadius.medium).stroke(Color.whisperBorderSubtle))
        .accessibilityElement(children: .contain)
    }
}

/// "오늘 하루 정리할까요?" — from the button, or offered once at 10 pm. The flames stay where they are.
struct DayWrapUpSheet: View {
    let day: JournalDay
    let flameCount: Int
    /// The day is sealed already; the new flames join the same jar and diary.
    var isRefill = false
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
                Text(isRefill
                     ? String(localized: "오늘 병에 하나 더 넣을까요?", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale)
                     : String(localized: "오늘 하루 정리할까요?", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
                    .font(.custom("NotoSansKR-Thin", size: 22, relativeTo: .title2).weight(.medium))
                    .foregroundStyle(Color.whisperTextPrimary)
                    .padding(.top, 14)
                    .accessibilityAddTraits(.isHeader)
                Text(isRefill
                     ? String(localized: "새 불꽃 \(flameCount)개를 오늘 일기에 이어 붙여요. 다 쓰면 같은 병에 담아요. 이미 담긴 불꽃은 그대로예요.", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale)
                     : String(localized: "오늘의 불꽃 \(flameCount)개를 다시 보며 일기를 써요. 다 쓰면 병에 담아 선반에 둘게요. 불꽃은 그대로 있어요.", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
                    .font(.whisperBody)
                    .foregroundStyle(Color.whisperTextSecondary)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 16)
                Button(isRefill
                       ? String(localized: "이어 쓰기", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale)
                       : String(localized: "정리하기", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale), action: onStart)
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
        VStack(alignment: .leading, spacing: WhisperSpacing.xSmall) {
            HStack(alignment: .top, spacing: WhisperSpacing.small) {
                VStack(alignment: .leading, spacing: WhisperSpacing.xSmall) {
                    Text(String(localized: "좋았던 날 병 하나 열어 볼까요?", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
                        .font(.whisperHandwriting(22))
                        .foregroundStyle(Color.whisperTextPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(verbatim: [jar.day.date.formatted(Date.FormatStyle(locale: WhisperLocalization.locale, calendar: jar.day.calendar, timeZone: jar.day.calendar.timeZone).month(.wide).day()), jar.labelLine].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.whisperMetadata)
                        .foregroundStyle(Color.whisperTextSecondary)
                }
                Spacer(minLength: 0)
                DayJarView(flames: jar.flames, width: 52)
                    .padding(10)
                    .background(Circle().fill(Color(red: 1, green: 0.83, blue: 0.47).opacity(0.28)))
            }
            // Side by side when they fit; stacked at large text sizes so no word breaks letter by letter.
            ViewThatFits(in: .horizontal) {
                noteButtons(stacked: false)
                noteButtons(stacked: true)
            }
            .padding(.top, WhisperSpacing.xSmall)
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
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home.goodDayNote")
    }

    @ViewBuilder
    private func noteButtons(stacked: Bool) -> some View {
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: WhisperSpacing.xSmall))
                             : AnyLayout(HStackLayout(spacing: WhisperSpacing.medium))
        layout {
                Button(action: onOpen) {
                    // The primary style has no side padding of its own; without this the words touch its edges.
                    Text(String(localized: "열어 보기", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
                        .padding(.horizontal, WhisperSpacing.large)
                }
                .buttonStyle(.whisperPrimary(size: .compact))
                .fixedSize()
                .accessibilityIdentifier("home.goodDay.openButton")
                Button(String(localized: "괜찮아요", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale), action: onDismiss)
                    .font(.whisperControl)
                    .foregroundStyle(Color.whisperAccentText)
                    .frame(minHeight: 44)
                if !stacked { Spacer(minLength: 0) }
                Button(String(localized: "그만 묻기", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale), action: onStopAsking)
                    .font(.whisperCaption)
                    .foregroundStyle(Color.whisperTextSecondary)
                    .frame(minWidth: 44, minHeight: 44)
                    .accessibilityHint(String(localized: "이 쪽지를 다시 띄우지 않아요.", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
        }
        .fixedSize(horizontal: !stacked, vertical: false)
    }
}

/// Frames the sealing needs, written during layout without causing another redraw.
final class HomeGeometry: @unchecked Sendable {
    var field: CGRect = .zero
    var shelf: CGRect = .zero
}

/// The toolbar's shelf button reports where it is, so a sealed jar can fly into it.
struct ShelfButtonFrameKey: PreferenceKey {
    static let defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if next != .zero { value = next }
    }
}
