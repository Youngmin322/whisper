import SwiftUI

/// The shelf: every sealed day is a jar, one shelf frame per month. Flames drift inside the jars.
/// Four ways back in, on one screen: browse month by month, light up one feeling, the jar taken out
/// at the front (a year, a month or a week ago today), and the calendar for an exact date.
struct JarShelfView: View {
    let recordStore: RecordStore

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Namespace private var zoom
    @State private var selectedEmotion: WhisperEmotion?
    @State private var isCalendar = false
    @State private var monthID: String?
    @State private var isScrolling = false
    @State private var openedJar: DayJar?
    @State private var isLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled

    init(recordStore: RecordStore, initialEmotion: WhisperEmotion? = nil, showsCalendar: Bool = false) {
        self.recordStore = recordStore
        _selectedEmotion = State(initialValue: initialEmotion)
        _isCalendar = State(initialValue: showsCalendar)
        // Set before the first layout, so the shelf opens on this month rather than scrolling there.
        _monthID = State(initialValue: String(JournalDay(date: .now, calendar: JournalDayKey.calendar(timeZone: .current)).key.prefix(7)))
    }

    /// At most this many jars drift at once; the rest rest.
    static let maximumMoving = 12

    private var calendar: Calendar { JournalDayKey.calendar(timeZone: .current) }
    /// "2026-11": the shelf opens on this month.
    private var currentMonthID: String { String(JournalDay(date: .now, calendar: calendar).key.prefix(7)) }
    private var isLarge: Bool { dynamicTypeSize.isAccessibilitySize }
    private var columns: Int { isLarge ? 4 : 6 }
    private var jarWidth: CGFloat { isLarge ? 54 : 40 }
    private var isStill: Bool { reduceMotion || isLowPower || scenePhase != .active }

    var body: some View {
        let jars = DayJarShelf.jars(records: recordStore.records, journals: recordStore.journals, calendar: calendar)
        let months = Self.months(for: jars, today: JournalDay(date: .now, calendar: calendar), calendar: calendar)
        Group {
            if isCalendar {
                JournalShelfView(recordStore: recordStore, isEmbedded: true)
            } else {
                shelf(jars: jars, months: months)
            }
        }
        .background(Color.whisperBackground.ignoresSafeArea())
        .navigationTitle(String(localized: "선반", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    withAnimation(.easeInOut(duration: 0.25)) { isCalendar.toggle() }
                } label: {
                    Image(systemName: isCalendar ? "square.grid.3x2" : "calendar").frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel(isCalendar
                    ? String(localized: "선반으로 보기", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale)
                    : String(localized: "달력으로 보기", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
                .accessibilityIdentifier("shelf.calendarButton")
                NavigationLink {
                    JournalMemorySearchView(recordStore: recordStore)
                } label: {
                    Image(systemName: "magnifyingglass").frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel(String(localized: "기억 찾기", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
                .accessibilityIdentifier("archive.searchButton")
            }
        }
        .navigationDestination(item: $openedJar) { jar in
            JournalArchiveDayView(day: jar.day, recordStore: recordStore, opensJar: true)
                .navigationTransition(.zoom(sourceID: jar.id, in: zoom))
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
            isLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
    }

    // MARK: Shelf

    private func shelf(jars: [DayJar], months: [ShelfMonth]) -> some View {
        let today = JournalDay(date: .now, calendar: calendar)
        let featured = FeaturedJar.pick(today: today, jars: jars)
        let visible = months.first { $0.id == (monthID ?? currentMonthID) } ?? months.last!
        return ScrollView {
            VStack(alignment: .leading, spacing: WhisperSpacing.large) {
                chips
                frontArea(featured: featured, jars: jars)
                monthHeader(visible: visible, months: months)
                monthPages(months: months, jars: jars, featuredID: featured?.jar.id, today: today)
                Text(summary(for: visible))
                    .font(.whisperHandwriting(isLarge ? 26 : 21))
                    .foregroundStyle(Color.whisperTextSecondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, WhisperLayout.screenHorizontalPadding)
            }
            .padding(.top, WhisperSpacing.xSmall)
            .padding(.bottom, WhisperSpacing.xxLarge)
            .frame(maxWidth: 700)
            .frame(maxWidth: .infinity)
        }
        .onAppear { if monthID == nil { monthID = currentMonthID } }
    }

    private var chips: some View {
        ScrollView(.horizontal) {
            HStack(spacing: WhisperSpacing.xSmall) {
                chip(nil)
                ForEach(WhisperEmotion.selectableCases) { chip($0) }
            }
            .padding(.horizontal, WhisperLayout.screenHorizontalPadding)
        }
        .scrollIndicators(.hidden)
    }

    private func chip(_ emotion: WhisperEmotion?) -> some View {
        let isSelected = selectedEmotion == emotion
        let title = emotion?.displayName ?? String(localized: "전체", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale)
        return Button {
            withAnimation(.easeInOut(duration: 0.25)) {
                // Tapping the chosen feeling again lets go of it.
                selectedEmotion = emotion == nil || isSelected ? nil : emotion
            }
        } label: {
            HStack(spacing: 5) {
                if let emotion { FlameCharacter(emotion: emotion.rawValue, size: 16) }
                Text(title).font(.whisperControl)
            }
            .foregroundStyle(isSelected ? Color.whisperBackground : Color.whisperTextPrimary)
            .padding(.horizontal, WhisperSpacing.small)
            .frame(minHeight: isLarge ? 48 : 40)
            .background(Capsule().fill(isSelected ? Color.whisperTextPrimary : Color.whisperSurfaceDefault))
            .overlay(Capsule().stroke(Color.whisperBorderSubtle, lineWidth: isSelected ? 0 : 1))
            .contentShape(Capsule())
            .frame(minHeight: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("shelf.chip.\(emotion?.rawValue ?? "all")")
    }

    // MARK: The jar at the front, or the chosen feeling

    @ViewBuilder
    private func frontArea(featured: (kind: FeaturedJarKind, jar: DayJar)?, jars: [DayJar]) -> some View {
        if let emotion = selectedEmotion {
            let count = jars.filter { $0.contains(emotion) }.count
            VStack(spacing: WhisperSpacing.xSmall) {
                Text(String(localized: "\(DayJarText.subject(emotion.displayName)) 담긴 날 \(count)개", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
                    .font(.whisperHandwriting(isLarge ? 28 : 24))
                    .foregroundStyle(Color.whisperTextPrimary)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                Text(String(localized: "빛나는 병을 눌러 열어 보세요. 다른 병은 잠시 흐려져요.", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
                    .font(.whisperCaption)
                    .foregroundStyle(Color.whisperTextSecondary)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 120)
            .padding(WhisperSpacing.medium)
            .background(Color.whisperSurfaceFocus.opacity(0.7), in: RoundedRectangle(cornerRadius: WhisperRadius.card))
            .padding(.horizontal, WhisperLayout.screenHorizontalPadding)
            .accessibilityElement(children: .combine)
        } else if let featured {
            Button { openedJar = featured.jar } label: { featuredCard(featured) }
                .buttonStyle(.plain)
                .matchedTransitionSource(id: featured.jar.id, in: zoom)
                .padding(.horizontal, WhisperLayout.screenHorizontalPadding)
                .accessibilityLabel(String(localized: "\(featured.kind.title), \(DayJarText.accessibilityLabel(for: featured.jar))", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
                .accessibilityHint(String(localized: "두 번 탭하면 열려요", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
                .accessibilityIdentifier("shelf.featuredJar")
        }
    }

    private func featuredCard(_ featured: (kind: FeaturedJarKind, jar: DayJar)) -> some View {
        Group {
            if isLarge { largeFeaturedCard(featured) } else { regularFeaturedCard(featured) }
        }
    }

    /// At accessibility sizes the words come first and the jar sits small at the side.
    private func largeFeaturedCard(_ featured: (kind: FeaturedJarKind, jar: DayJar)) -> some View {
        HStack(alignment: .top, spacing: WhisperSpacing.small) {
            VStack(alignment: .leading, spacing: 4) {
                Text(featured.kind.title)
                    .font(.whisperHandwriting(30))
                    .foregroundStyle(Color.whisperAccentText)
                Text(verbatim: [DayJarText.labelDate(featured.jar.day), featured.jar.labelLine]
                    .filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.whisperHandwriting(21))
                    .foregroundStyle(Color.whisperTextSecondary)
            }
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            DayJarView(flames: featured.jar.flames, width: 54)
        }
        .padding(WhisperSpacing.medium)
        .background(Color.whisperSurfaceFocus.opacity(0.7), in: RoundedRectangle(cornerRadius: WhisperRadius.card))
    }

    private func regularFeaturedCard(_ featured: (kind: FeaturedJarKind, jar: DayJar)) -> some View {
        HStack(spacing: WhisperSpacing.medium) {
            TimelineView(.animation(minimumInterval: 1 / 30, paused: isStill)) { timeline in
                DayJarView(flames: featured.jar.flames, width: 72,
                           time: isStill ? nil : timeline.date.timeIntervalSinceReferenceDate)
            }
            .padding(WhisperSpacing.small)
            .background(Circle().fill(Color(red: 1, green: 0.83, blue: 0.47).opacity(0.28)).padding(-6))
            .overlay(alignment: .bottom) { plank.frame(width: 110).offset(y: 6) }
            VStack(alignment: .leading, spacing: WhisperSpacing.xSmall) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(featured.kind.title)
                        .font(.whisperHandwriting(isLarge ? 30 : 26))
                        .foregroundStyle(Color.whisperAccentText)
                    Text(verbatim: [DayJarText.labelDate(featured.jar.day), featured.jar.labelLine]
                        .filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.whisperHandwriting(isLarge ? 21 : 17))
                        .foregroundStyle(Color.whisperTextSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(WhisperSpacing.small)
                .background(Color.whisperSurfaceElevated, in: RoundedRectangle(cornerRadius: 4))
                .rotationEffect(.degrees(-2))
                Text(String(localized: "눌러서 열어 보기", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
                    .font(.whisperCaption)
                    .foregroundStyle(Color.whisperTextSecondary)
            }
            Spacer(minLength: 0)
        }
        .padding(WhisperSpacing.large)
        .background(Color.whisperSurfaceFocus.opacity(0.7), in: RoundedRectangle(cornerRadius: WhisperRadius.card))
    }

    // MARK: Months

    private func monthHeader(visible: ShelfMonth, months: [ShelfMonth]) -> some View {
        let index = months.firstIndex { $0.id == visible.id } ?? 0
        return HStack(alignment: .firstTextBaseline) {
            Text(visible.title)
                .font(.whisperHandwriting(isLarge ? 30 : 26))
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(Color.whisperTextPrimary)
                .accessibilityLabel(visible.title)
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: step(by: 1, months: months)
                    case .decrement: step(by: -1, months: months)
                    @unknown default: break
                    }
                }
                .accessibilityHint(String(localized: "위아래로 쓸어 다른 달로 가요", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
                .accessibilityAddTraits(.isHeader)
            Spacer()
            HStack(spacing: 2) {
                monthStep(index > 0 ? months[index - 1] : nil, systemName: "chevron.left") { step(by: -1, months: months) }
                Text(verbatim: "·").foregroundStyle(Color.whisperTextSecondary).accessibilityHidden(true)
                monthStep(index + 1 < months.count ? months[index + 1] : nil, systemName: "chevron.right") { step(by: 1, months: months) }
            }
        }
        .padding(.horizontal, WhisperLayout.screenHorizontalPadding)
    }

    /// "‹ 10월" and "12월 ›": the month names say where a tap goes, in full ink, each a 44 pt target.
    @ViewBuilder
    private func monthStep(_ month: ShelfMonth?, systemName: String, action: @escaping () -> Void) -> some View {
        if let month {
            Button(action: action) {
                HStack(spacing: 3) {
                    if systemName == "chevron.left" { Image(systemName: systemName).font(.system(size: 12, weight: .semibold)) }
                    Text(month.shortTitle).font(.whisperControl)
                    if systemName == "chevron.right" { Image(systemName: systemName).font(.system(size: 12, weight: .semibold)) }
                }
                .foregroundStyle(Color.whisperTextPrimary)
                .padding(.horizontal, WhisperSpacing.xSmall)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .accessibilityLabel(systemName == "chevron.left"
                ? String(localized: "이전 달, \(month.title)", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale)
                : String(localized: "다음 달, \(month.title)", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
            .accessibilityIdentifier(systemName == "chevron.left" ? "shelf.previousMonth" : "shelf.nextMonth")
        }
    }

    private func step(by offset: Int, months: [ShelfMonth]) {
        guard let current = months.firstIndex(where: { $0.id == (monthID ?? currentMonthID) }) else { return }
        let next = min(max(0, current + offset), months.count - 1)
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.3)) { monthID = months[next].id }
    }

    /// Month frames side by side; the next one's edge shows at the right.
    private func monthPages(months: [ShelfMonth], jars: [DayJar], featuredID: String?, today: JournalDay) -> some View {
        ScrollViewReader { proxy in
        ScrollView(.horizontal) {
            // Not lazy: every month frame takes its full height. Only the visible one moves.
            HStack(alignment: .top, spacing: 10) {
                ForEach(months) { month in
                    let monthJars = jars.filter { $0.day.key.hasPrefix(month.id) }
                    let isActive = month.id == (monthID ?? currentMonthID) && !isScrolling && !isStill
                    shelfFrame(month: month, jars: monthJars, moving: isActive ? movingIDs(monthJars, featuredID: featuredID) : [],
                               today: today)
                        // Centred: the container already leaves the 20 pt margins out, so the frame
                        // fills what is left and the neighbouring months' edges just show.
                        .containerRelativeFrame(.horizontal)
                        .id(month.id)
                }
            }
            .scrollTargetLayout()
        }
        .contentMargins(.horizontal, WhisperLayout.screenHorizontalPadding, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
        .scrollPosition(id: $monthID)
        .scrollIndicators(.hidden)
        .onScrollPhaseChange { _, phase in isScrolling = phase != .idle }
        .task {
            // The first layout starts at the oldest month; open on this one without an animation.
            await Task.yield()
            proxy.scrollTo(monthID ?? currentMonthID, anchor: .leading)
        }
        }
    }

    /// Which jars drift: lit by the chosen feeling first, then the most recent, at most 12.
    private func movingIDs(_ jars: [DayJar], featuredID: String?) -> Set<String> {
        let candidates = jars.filter { selectedEmotion.map($0.contains) ?? true }
        let budget = Self.maximumMoving - (featuredID == nil ? 0 : 1)
        return Set(candidates.sorted { $0.day.key > $1.day.key }.prefix(max(0, budget)).map(\.id))
    }

    private func shelfFrame(month: ShelfMonth, jars: [DayJar], moving: Set<String>, today: JournalDay) -> some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: moving.isEmpty)) { timeline in
            let time = moving.isEmpty ? nil : timeline.date.timeIntervalSinceReferenceDate
            VStack(spacing: 0) {
                if jars.isEmpty {
                    VStack(spacing: WhisperSpacing.xSmall) {
                        Text(String(localized: "이 달은 아직 비어 있어요", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
                            .font(.whisperHandwriting(22))
                            .foregroundStyle(Color.whisperTextPrimary)
                        Text(String(localized: "하루를 정리하면 병이 여기 놓여요", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
                            .font(.whisperBody)
                            .foregroundStyle(Color.whisperTextSecondary)
                    }
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, minHeight: 140)
                    .padding(.vertical, WhisperSpacing.medium)
                    plank
                } else {
                    ForEach(Array(stride(from: 0, to: jars.count, by: columns)), id: \.self) { start in
                        HStack(alignment: .bottom, spacing: 0) {
                            ForEach(jars[start..<min(start + columns, jars.count)]) { jar in
                                jarCell(jar, time: moving.contains(jar.id) ? time : nil, today: today)
                                    .frame(maxWidth: .infinity)
                            }
                            ForEach(0..<(columns - min(columns, jars.count - start)), id: \.self) { _ in
                                Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
                            }
                        }
                        .padding(.top, WhisperSpacing.small)
                        .overlay(alignment: .bottom) { plank.offset(y: -(isLarge ? 26 : 19)) }
                    }
                }
            }
            .padding(.horizontal, 6)
            .padding(.bottom, WhisperSpacing.small)
            .background(Color(red: 0.96, green: 0.91, blue: 0.85), in: RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color(red: 0.76, green: 0.58, blue: 0.42), lineWidth: 8))
            .padding(4)
        }
    }

    private func jarCell(_ jar: DayJar, time: TimeInterval?, today: JournalDay) -> some View {
        let lit = selectedEmotion.map(jar.contains)
        let day = calendar.component(.day, from: jar.day.date)
        return Button { openedJar = jar } label: {
            VStack(spacing: 6) {
                DayJarView(flames: jar.flames, width: jarWidth, time: lit == false ? nil : time)
                    .background {
                        if lit == true {
                            Circle().fill(Color(red: 1, green: 0.83, blue: 0.47).opacity(0.28)).padding(-8)
                        }
                    }
                Text(verbatim: "\(day)")
                    .font(.whisperHandwriting(isLarge ? 19 : 13))
                    // Fixed sizes (19 pt at accessibility sizes) so the number stays under its board.
                    .dynamicTypeSize(.large)
                    .foregroundStyle(jar.day.key == today.key ? Color.whisperAccentText : Color.whisperTextPrimary)
                    .padding(.top, 8)
            }
            .opacity(lit == false ? 0.22 : 1)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .matchedTransitionSource(id: jar.id, in: zoom)
        .accessibilityLabel(DayJarText.accessibilityLabel(for: jar))
        .accessibilityHint(String(localized: "두 번 탭하면 열려요", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
        .accessibilityIdentifier("shelf.jar.\(jar.day.key)")
    }

    /// A shelf board; a simple shape until the hand-drawn one arrives.
    private var plank: some View {
        RoundedRectangle(cornerRadius: 3)
            .fill(Color(red: 0.86, green: 0.71, blue: 0.55))
            .frame(height: 7)
            .overlay(alignment: .top) { Rectangle().fill(Color.white.opacity(0.25)).frame(height: 1.5).padding(.horizontal, 8) }
            .accessibilityHidden(true)
    }

    private func summary(for month: ShelfMonth) -> String {
        String(localized: "\(month.shortTitle)에 \(month.count)개의 하루를 담았어요", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale)
    }

    // MARK: Months on the shelf

    struct ShelfMonth: Identifiable, Equatable {
        /// "2026-11"
        let id: String
        let title: String
        let shortTitle: String
        let count: Int
    }

    /// From the first sealed month (at least last month) to next month, oldest first.
    static func months(for jars: [DayJar], today: JournalDay, calendar: Calendar) -> [ShelfMonth] {
        let counts = Dictionary(grouping: jars) { String($0.day.key.prefix(7)) }.mapValues(\.count)
        guard let todayMonth = calendar.dateInterval(of: .month, for: today.date)?.start else { return [] }
        // There is always a month on each side of this one, so ‹ › always have somewhere to go.
        let previous = calendar.date(byAdding: .month, value: -1, to: todayMonth) ?? todayMonth
        let last = calendar.date(byAdding: .month, value: 1, to: todayMonth) ?? todayMonth
        let firstKey = counts.keys.min() ?? String(today.key.prefix(7))
        var start = JournalDayKey.date(for: firstKey + "-01", timeZone: calendar.timeZone) ?? previous
        if start > previous { start = previous }
        var months: [ShelfMonth] = []
        var cursor = start
        while cursor <= last {
            let key = String(JournalDay(date: cursor, calendar: calendar).key.prefix(7))
            let style = Date.FormatStyle(locale: WhisperLocalization.locale, calendar: calendar, timeZone: calendar.timeZone)
            months.append(ShelfMonth(id: key, title: cursor.formatted(style.year().month(.wide)),
                                     shortTitle: cursor.formatted(style.month(.wide)), count: counts[key] ?? 0))
            guard let next = calendar.date(byAdding: .month, value: 1, to: cursor) else { break }
            cursor = next
        }
        return months
    }
}
