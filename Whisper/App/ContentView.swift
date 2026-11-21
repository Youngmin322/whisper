//
//  ContentView.swift
//  Whisper
//

import SwiftUI
import UserNotifications
import UIKit

struct ContentView: View {
    @AppStorage("hasSeenWelcome") private var hasSeenWelcome = false
    @State private var recordStore = RecordStore()
    
    var body: some View {
        Group {
            if !recordStore.isPersistenceAvailable {
                PersistenceUnavailableView(
                    supportCode: recordStore.persistenceSupportCode,
                    diagnosticSummary: recordStore.persistenceDiagnosticSummary,
                    onRetry: { recordStore = RecordStore() }
                )
            } else if hasSeenWelcome {
                MainTabView(recordStore: recordStore)
                    .transition(.opacity)
            } else {
                WelcomeView { hasSeenWelcome = true }
                    .transition(.opacity)
            }
        }
        .environment(\.locale, WhisperLocalization.locale)
        .animation(.easeInOut(duration: 0.28), value: hasSeenWelcome)
        .tint(.whisperAccent)
    }
}

private struct PersistenceUnavailableView: View {
    let supportCode: String?
    let diagnosticSummary: String?
    let onRetry: () -> Void

    @State private var didCopyDiagnostics = false

    var body: some View {
        ContentUnavailableView {
            Label(String(localized: "기록을 불러올 수 없어요", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale), systemImage: "externaldrive.badge.xmark")
        } description: {
            VStack(spacing: 8) {
                Text(String(localized: "작성한 기록을 보호하기 위해 저장 기능을 멈췄어요. 잠시 후 다시 시도해 주세요.", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
                if let supportCode {
                    Text(String(localized: "지원 코드: \(supportCode)", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                }
            }
        } actions: {
            VStack(spacing: 12) {
                Button(String(localized: "다시 시도", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale), action: onRetry)
                    .buttonStyle(.whisperPrimary(size: .compact))

                if let diagnosticSummary {
                    Button(didCopyDiagnostics ? String(localized: "진단 정보 복사됨", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale) : String(localized: "진단 정보 복사", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale)) {
                        UIPasteboard.general.string = diagnosticSummary
                        didCopyDiagnostics = true
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
        .padding(.horizontal, WhisperLayout.screenHorizontalPadding)
        .background(Color.whisperBackground.ignoresSafeArea())
    }
}

struct MainTabView: View {
    let recordStore: RecordStore
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var homePath = NavigationPath()
    @State private var iPadNotificationRoute: NotificationRecordRoute?
    @State private var writingSessions = WritingSessionTracker()
    @State private var pendingResume: WritingResume?

    init(recordStore: RecordStore) {
        self.recordStore = recordStore
    }

    private var layoutMode: WhisperLayoutMode {
        .resolve(idiom: UIDevice.current.userInterfaceIdiom,
                 horizontalSizeClass: horizontalSizeClass,
                 verticalSizeClass: verticalSizeClass)
    }

    var body: some View {
        Group {
            if layoutMode == .workspace {
                IPadWorkspaceView(recordStore: recordStore, pendingResume: $pendingResume)
                    .sheet(item: $iPadNotificationRoute) { route in
                        NavigationStack {
                            NotificationRecordDestination(route: route, recordStore: recordStore)
                                .toolbar {
                                    ToolbarItem(placement: .cancellationAction) {
                                        Button(role: .close) { iPadNotificationRoute = nil }
                                            .accessibilityLabel(String(localized: "닫기", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
                                    }
                                }
                        }
                    }
            } else {
                NavigationStack(path: $homePath) {
                    HomeView(recordStore: recordStore, pendingResume: $pendingResume) {
                        homePath.append(MainRoute.collection)
                    }
                    .navigationDestination(for: MainRoute.self) { route in
                        switch route {
                        case .collection:
                            JournalShelfView(recordStore: recordStore)
                        }
                    }
                    .navigationDestination(for: NotificationRecordRoute.self) { route in
                        NotificationRecordDestination(route: route, recordStore: recordStore)
                    }
                }
            }
        }
        .environment(\.writingSessionTracker, writingSessions)
        .onChange(of: layoutMode) { _, _ in
            // Folding or unfolding iPhone Duo rebuilds the screen. Reopen the
            // draft that was being written; its text is already in the draft store.
            guard let session = writingSessions.takeHandoff() else { return }
            pendingResume = recordStore.writingDraftStore.resume(for: session)
        }
        .task {
            consumePendingNotificationRoute()
            await synchronizeReminderState()
        }
        .onReceive(NotificationCenter.default.publisher(for: WhisperNotificationRoute.didSelectRecord)) { _ in
            consumePendingNotificationRoute()
        }
        .onReceive(NotificationCenter.default.publisher(for: WhisperNotificationRoute.didPresentEncounter)) { notification in
            guard CommitmentReminderFeature.isEnabled else { return }
            guard let encounterID = notification.object as? UUID else { return }
            _ = recordStore.markEncounterPresented(encounterID)
        }
        .onChange(of: scenePhase) { _, newValue in
            guard newValue == .active else { return }
            Task {
                consumePendingNotificationRoute()
                await synchronizeReminderState()
            }
        }
    }
    
    private func consumePendingNotificationRoute() {
        let recordID = WhisperNotificationRoute.consumePendingRecordID()
        let commitmentID = WhisperNotificationRoute.consumePendingCommitmentID()
        let encounterID = WhisperNotificationRoute.consumePendingEncounterID()
        let requestIdentifier = WhisperNotificationRoute.consumePendingRequestIdentifier()

        guard CommitmentReminderFeature.isEnabled else { return }

        if let recordID {
            let route = NotificationRecordRoute(
                    recordID: recordID,
                    commitmentID: commitmentID,
                    encounterID: encounterID,
                    requestIdentifier: requestIdentifier
                )
            if layoutMode == .workspace {
                iPadNotificationRoute = route
            } else {
                homePath = NavigationPath()
                homePath.append(route)
            }
        }

        // 알림 열기는 탐색만 담당합니다. 일정 변경은 명시적인 쉬기/놓아주기에서만 해요.
    }

    private func synchronizeReminderState() async {
        await CommitmentReminderCoordinator.synchronize(with: recordStore)
    }

}

private enum MainRoute: Hashable {
    case collection
}

private struct NotificationRecordRoute: Hashable, Identifiable {
    let recordID: UUID
    let commitmentID: UUID?
    let encounterID: UUID?
    let requestIdentifier: String?
    var id: UUID { recordID }
}

private struct NotificationRecordDestination: View {
    let route: NotificationRecordRoute
    let recordStore: RecordStore
    
    var body: some View {
        if let record = recordStore.record(withID: route.recordID) {
            RecordDetailView(
                record: record,
                recordStore: recordStore,
                reminderEncounterID: route.encounterID,
                reminderCommitmentID: route.commitmentID,
                reminderRequestIdentifier: route.requestIdentifier
            )
        } else {
            ContentUnavailableView {
                Label(String(localized: "기록을 찾을 수 없어요", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale), systemImage: "flame")
            } description: {
                Text(String(localized: "삭제되었거나 더 이상 존재하지 않는 기록이에요.", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
            } actions: {
                if CommitmentReminderFeature.isEnabled {
                    NavigationLink(String(localized: "결심 알림 관리", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale)) {
                        SettingsView(recordStore: recordStore)
                    }
                }
            }
            .navigationTitle(String(localized: "기록", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
            .navigationBarTitleDisplayMode(.inline)
            .background(Color.whisperBackground)
        }
    }
}

private struct WelcomeView: View {
    let onStart: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hasAppeared = false
    @State private var isStarting = false
    @State private var stage = 0

    private var entranceAnimation: Animation {
        reduceMotion
            ? .easeOut(duration: 0.18)
            : .spring(duration: 0.64, bounce: 0.12)
    }

    private func verticalOffset(_ offset: CGFloat) -> CGFloat {
        reduceMotion || hasAppeared ? 0 : offset
    }
    
    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: stage == 0 ? 54 : 30)

            ZStack {
                Circle()
                    .fill(Color.whisperAccent.opacity(stage == 1 ? 0.12 : 0))
                    .frame(width: 136, height: 136)
                    .blur(radius: 14)
                    .scaleEffect(stage == 1 ? 1 : 0.72)

                WhisperJar(size: .welcome)
                    .scaleEffect(stage == 0 ? 1.24 : 1)
                    .offset(y: stage == 0 ? 8 : -4)
            }
            .scaleEffect(hasAppeared ? 1 : 0.86)
            .opacity(hasAppeared ? 1 : 0)
            .offset(y: verticalOffset(16))
            .animation(entranceAnimation, value: hasAppeared)
            .animation(sceneAnimation, value: stage)
            .padding(.bottom, stage == 0 ? 18 : 14)

            Text("Whisper")
                .font(.custom("Pretendard-Bold", size: 22, relativeTo: .title3))
                .foregroundStyle(Color.whisperTextPrimary)
                .opacity(stage == 0 ? 1 : 0)
                .frame(height: 24)
                .animation(sceneAnimation, value: stage)

            ZStack {
                if stage == 0 {
                    onboardingMessage(
                        title: String(localized: "오늘의 순간을\n남겨보세요", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale),
                        description: String(localized: "한 문장만 남겨도 괜찮아요.\n있었던 일과 마음을 내 말로 적어보세요.", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale),
                        trustNote: nil
                    )
                    .transition(messageTransition)
                } else {
                    onboardingMessage(
                        title: String(localized: "언제든\n다시 읽어요", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale),
                        description: String(localized: "직접 하루를 일기로 정리하고,\n보관함에서 일기와 지난 순간을 다시 읽어요.", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale),
                        trustNote: String(localized: "기록은 이 기기 안에서만 처리돼요.", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale)
                    )
                    .transition(messageTransition)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 220)
            .animation(sceneAnimation, value: stage)

            Spacer()

            Button(stage == 0 ? String(localized: "계속", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale) : String(localized: "시작하기", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale), action: advance)
                .buttonStyle(.whisperPrimary)
            .padding(.horizontal, WhisperLayout.screenHorizontalPadding)
            .padding(.bottom, 26)
        }
        .opacity(isStarting ? 0 : 1)
        .scaleEffect(reduceMotion || !isStarting ? 1 : 0.985)
        .animation(.easeOut(duration: 0.18), value: isStarting)
        .background(Color.whisperBackground.ignoresSafeArea())
        .onAppear {
            hasAppeared = true
        }
    }

    private var sceneAnimation: Animation {
        reduceMotion
            ? .easeInOut(duration: 0.2)
            : .spring(duration: 0.56, bounce: 0.08)
    }

    private var messageTransition: AnyTransition {
        reduceMotion
            ? .opacity
            : .opacity.combined(with: .move(edge: .bottom))
    }

    private func onboardingMessage(
        title: String,
        description: String,
        trustNote: String?
    ) -> some View {
        VStack(spacing: 0) {
            Text(title)
                .font(.custom("Pretendard-Bold", size: 32, relativeTo: .largeTitle))
                .foregroundStyle(Color.whisperTextPrimary)
                .multilineTextAlignment(.center)
                .lineSpacing(7)

            Text(description)
                .font(.custom("Pretendard-Regular", size: 17, relativeTo: .body))
                .foregroundStyle(Color.whisperTextSecondary)
                .multilineTextAlignment(.center)
                .lineSpacing(6)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 42)

            if let trustNote {
                Label(trustNote, systemImage: "lock.fill")
                    .font(.custom("Pretendard-Medium", size: 13, relativeTo: .footnote))
                    .foregroundStyle(Color.whisperTextSecondary)
                    .padding(.top, 22)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, WhisperLayout.screenHorizontalPadding)
        .opacity(hasAppeared ? 1 : 0)
        .offset(y: verticalOffset(12))
        .animation(entranceAnimation.delay(reduceMotion ? 0 : 0.16), value: hasAppeared)
    }

    private func advance() {
        guard stage == 0 else {
            start()
            return
        }

        UISelectionFeedbackGenerator().selectionChanged()
        withAnimation(sceneAnimation) {
            stage = 1
        }
    }

    private func start() {
        guard !isStarting else { return }

        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        isStarting = true

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
            onStart()
        }
    }
}

struct SettingsView: View {
    let recordStore: RecordStore
    @Bindable private var languageSettings = WhisperLanguageSettings.shared

    @AppStorage(CommitmentReminderScheduler.showPreviewStorageKey)
    private var showCommitmentPreview = false
    @State private var notificationStatus = UNAuthorizationStatus.notDetermined
    @State private var isFocusGuidePresented = false
    @State private var notificationErrorMessage: String?
    @State private var orphanCommitmentToStop: UUID?
#if DEBUG
    @State private var isSchedulingDebugReminder = false
    @State private var debugReminderMessage: String?
#endif
    
    var body: some View {
        List {
            if CommitmentReminderFeature.isEnabled {
                Section(String(localized: "다시 만나기", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale)) {
                    LabeledContent(String(localized: "알림", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale), value: notificationStatusDescription)

                    Toggle(String(localized: "알림에 기록 내용 표시", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale), isOn: $showCommitmentPreview)

                    if notificationStatus == .notDetermined {
                        Button(String(localized: "다시 만나기 알림 허용", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale)) {
                            Task { await requestNotificationAuthorization() }
                        }
                    } else if notificationStatus == .denied {
                        Button(String(localized: "알림 설정 열기", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale), action: openAppSettings)
                    }
                }

                if !recordStore.commitments.isEmpty {
                    Section(String(localized: "간직한 결심", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale)) {
                        ForEach(recordStore.commitments, id: \.id) { commitment in
                            if let record = recordStore.record(withID: commitment.sourceRecordID) {
                                NavigationLink {
                                    RecordDetailView(record: record, recordStore: recordStore)
                                } label: {
                                    LabeledContent(commitment.name, value: commitmentStatus(commitment))
                                }
                                .accessibilityLabel(String(localized: "\(commitment.name), \(commitmentStatus(commitment)), 기록과 알림 관리", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
                            } else {
                                LabeledContent(commitment.name, value: String(localized: "원본 기록 없음", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
                                if commitment.lifecycleStatus() != .released {
                                    Button(String(localized: "이 결심 알림 중단", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale), role: .destructive) {
                                        orphanCommitmentToStop = commitment.id
                                    }
                                    .accessibilityLabel(String(localized: "\(commitment.name) 결심 알림 중단", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
                                }
                            }
                        }
                        Text(String(localized: "결심 알림은 원본 기록에서 쉬거나 중단할 수 있어요.", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                Section(String(localized: "집중 모드", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale)) {
                    Button(String(localized: "iPhone 집중 모드에 연결하기", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale)) {
                        isFocusGuidePresented = true
                    }
                }

#if DEBUG
                Section(String(localized: "결심 알림 테스트", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale)) {
                    Button {
                        Task { await scheduleDebugReminder() }
                    } label: {
                        HStack {
                            Text(String(localized: "10초 뒤 테스트 알림 보내기", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
                            Spacer()
                            if isSchedulingDebugReminder {
                                ProgressView()
                            }
                        }
                    }
                    .disabled(isSchedulingDebugReminder)

                    Button(String(localized: "예약된 테스트 알림 취소", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale), role: .destructive) {
                        Task { await cancelDebugReminders() }
                    }
                    .disabled(isSchedulingDebugReminder)

                    Text(
                        debugReminderMessage
                            ?? String(localized: "가장 최근에 기억한 결심으로 실제 알림 흐름을 테스트해요.", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale)
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
#endif
            }

            Section {
                Picker(String(localized: "앱 표시 언어", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale), selection: $languageSettings.selection) {
                    ForEach(WhisperAppLanguage.allCases) { language in
                        Text(language.title).tag(language)
                    }
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("settings.languagePicker")
            } header: {
                Text(String(localized: "언어", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
            } footer: {
                Text(String(localized: "선택한 언어는 앱에 바로 적용돼요. 작성한 기록은 원래 언어 그대로 남아요.", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
            }

            Section(String(localized: "앱 정보", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale)) {
                LabeledContent(String(localized: "기록 저장", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale), value: String(localized: "이 기기", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.whisperBackground)
        .navigationTitle(String(localized: "설정", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if CommitmentReminderFeature.isEnabled {
                await refreshNotificationStatus()
            }
        }
        .sheet(isPresented: $isFocusGuidePresented) {
            FocusFilterGuideView()
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .alert(
            String(localized: "알림을 설정할 수 없어요", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale),
            isPresented: Binding(
                get: { notificationErrorMessage != nil },
                set: { if !$0 { notificationErrorMessage = nil } }
            )
        ) {
            Button(String(localized: "확인", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale), role: .cancel) {}
        } message: {
            Text(notificationErrorMessage ?? String(localized: "잠시 후 다시 시도해 주세요.", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
        }
        .alert(
            String(localized: "원본이 없는 결심 알림을 중단할까요?", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale),
            isPresented: Binding(
                get: { orphanCommitmentToStop != nil },
                set: { if !$0 { orphanCommitmentToStop = nil } }
            )
        ) {
            Button(String(localized: "취소", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale), role: .cancel) { orphanCommitmentToStop = nil }
            Button(String(localized: "알림 중단", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale), role: .destructive) {
                stopOrphanCommitment()
            }
        } message: {
            Text(String(localized: "결심 상태와 예약을 중단해요. 남아 있는 다른 기록은 삭제하지 않아요.", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
        }
    }
    
    private var notificationStatusDescription: String {
        switch notificationStatus {
        case .authorized: String(localized: "허용됨", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale)
        case .provisional: String(localized: "조용히 허용됨", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale)
        case .denied: String(localized: "허용 안 됨", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale)
        case .notDetermined: String(localized: "설정 필요", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale)
        case .ephemeral: String(localized: "일시 허용", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale)
        @unknown default: String(localized: "확인 필요", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale)
        }
    }

    private func commitmentStatus(_ commitment: WhisperCommitment) -> String {
        switch commitment.lifecycleStatus() {
        case .active: String(localized: "알림 중", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale)
        case .paused: String(localized: "쉬는 중", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale)
        case .released: String(localized: "중단됨", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale)
        }
    }

    private func stopOrphanCommitment() {
        guard let id = orphanCommitmentToStop,
              let commitment = recordStore.commitments.first(where: { $0.id == id }),
              recordStore.record(withID: commitment.sourceRecordID) == nil else {
            orphanCommitmentToStop = nil
            return
        }
        orphanCommitmentToStop = nil
        guard recordStore.forgetCommitment(commitment) else {
            notificationErrorMessage = String(localized: "결심 상태를 저장하지 못했어요. 다시 시도해 주세요.", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale)
            return
        }
        Task {
            if !(await CommitmentReminderCoordinator.cancel(commitmentIDs: [id], in: recordStore)) {
                notificationErrorMessage = String(localized: "예약된 알림을 정리하지 못했어요. 다시 시도해 주세요.", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale)
            }
        }
    }
    
    private func requestNotificationAuthorization() async {
        do {
            let isAuthorized = try await UNUserNotificationCenter.current().requestAuthorization(
                options: [.alert, .sound]
            )
            await refreshNotificationStatus()
            if isAuthorized {
                await CommitmentReminderCoordinator.synchronize(with: recordStore)
            }
        } catch {
            notificationErrorMessage = error.localizedDescription
        }
    }
    
    private func refreshNotificationStatus() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        notificationStatus = settings.authorizationStatus
    }
    
    private func openAppSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

#if DEBUG
    private func scheduleDebugReminder() async {
        isSchedulingDebugReminder = true
        defer { isSchedulingDebugReminder = false }

        switch await CommitmentReminderCoordinator.scheduleDebugReminder(
            in: recordStore
        ) {
        case let .scheduled(date):
            debugReminderMessage = String(localized: "테스트 알림을 \(date.formatted(date: .omitted, time: .standard))에 보낼게요.", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale)
        case .noActiveCommitment:
            debugReminderMessage = String(localized: "먼저 기록에서 결심 하나를 간직해 주세요.", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale)
        case .authorizationUnavailable:
            debugReminderMessage = String(localized: "알림 권한을 허용한 뒤 다시 시도해 주세요.", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale)
            await refreshNotificationStatus()
        case .failed:
            debugReminderMessage = String(localized: "테스트 알림을 예약하지 못했어요. 잠시 후 다시 시도해 주세요.", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale)
        }
    }

    private func cancelDebugReminders() async {
        isSchedulingDebugReminder = true
        defer { isSchedulingDebugReminder = false }

        if await CommitmentReminderCoordinator.cancelDebugReminders(in: recordStore) {
            debugReminderMessage = String(localized: "예약된 테스트 알림을 취소했어요.", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale)
        } else {
            debugReminderMessage = String(localized: "테스트 알림을 취소하지 못했어요.", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale)
        }
    }
#endif
}

private struct FocusFilterGuideView: View {
    @Environment(\.dismiss) private var dismiss
    
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text(String(localized: "집중 모드가 시작될 때 Whisper가 연결된 기록을 다시 보여주려면 iPhone 설정에서 Focus Filter를 한 번 추가해 주세요.", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
                        .font(.whisperBody)
                        .foregroundStyle(Color.whisperTextSecondary)
                    
                    guideStep(
                        number: 1,
                        title: String(localized: "iPhone 설정에서 집중 모드 선택", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale),
                        description: String(localized: "설정 > 집중 모드에서 Whisper와 연결할 모드를 열어요.", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale)
                    )
                    guideStep(
                        number: 2,
                        title: String(localized: "집중 모드 필터에 Whisper 추가", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale),
                        description: String(localized: "화면 아래의 필터 추가를 누르고 Whisper를 선택해요.", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale)
                    )
                    guideStep(
                        number: 3,
                        title: String(localized: "다시 만날 마음 선택", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale),
                        description: String(localized: "이 집중 모드가 시작될 때 다시 만날 마음을 하나 이상 선택하고 추가해요.", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale)
                    )
                    guideStep(
                        number: 4,
                        title: String(localized: "Whisper 알림 허용", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale),
                        description: String(localized: "집중 모드의 알림 허용 앱에 Whisper를 넣으면 시작과 함께 알림을 받을 수 있어요.", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale)
                    )
                }
                .padding(.horizontal, WhisperLayout.screenHorizontalPadding)
                .padding(.vertical, 20)
            }
            .navigationTitle(String(localized: "집중 모드 연결 방법", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismiss() }
                        .accessibilityLabel(String(localized: "닫기", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
                }
            }
        }
    }
    
    private func guideStep(number: Int, title: String, description: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Text("\(number)")
                .font(.whisperControl)
                .foregroundStyle(Color.white)
                .frame(width: 30, height: 30)
                .background(Color.whisperButtonBackground, in: Circle())
            
            VStack(alignment: .leading, spacing: 5) {
                Text(title)
                    .font(.whisperBodyEmphasis)
                    .foregroundStyle(Color.whisperTextPrimary)
                
                Text(description)
                    .font(.whisperMetadata)
                    .foregroundStyle(Color.whisperTextSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
#Preview("첫 실행") { WelcomeView(onStart: {}) }
#Preview("앱") {
    MainTabView(recordStore: RecordStore(isStoredInMemoryOnly: true))
}
#Preview("설정") {
    SettingsView(recordStore: RecordStore(isStoredInMemoryOnly: true))
}
