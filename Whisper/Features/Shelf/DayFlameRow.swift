import SwiftUI

/// "오늘의 불꽃": the day's flames above the diary while it is written. They stay; nothing is collected yet.
/// Tapping one shows that moment's time, feeling and words in a bubble below the row.
struct DayFlameRow: View {
    let records: [WhisperRecord]
    let calendar: Calendar
    /// Moments added since the diary was last saved; marked so the writer sees what goes in now.
    var newIDs: Set<UUID> = []
    /// The writer tapped a flame (or let go of it with nil), so the editor can show its paragraph.
    var onSelect: (UUID?) -> Void = { _ in }
    @State private var selectedID: UUID?

    init(records: [WhisperRecord], calendar: Calendar, selectedID: UUID? = nil,
         newIDs: Set<UUID> = [], onSelect: @escaping (UUID?) -> Void = { _ in }) {
        self.records = records
        self.calendar = calendar
        self.newIDs = newIDs
        self.onSelect = onSelect
        _selectedID = State(initialValue: selectedID)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: WhisperSpacing.xSmall) {
            Text(String(localized: "오늘의 불꽃 \(records.count)", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
                .font(.whisperMetadata)
                .foregroundStyle(Color.whisperTextSecondary)
                .accessibilityAddTraits(.isHeader)
            ScrollView(.horizontal) {
                HStack(spacing: WhisperSpacing.small) {
                    ForEach(records) { record in flameButton(record) }
                }
                .padding(.vertical, 2)
            }
            .scrollIndicators(.hidden)
            if let record = records.first(where: { $0.id == selectedID }) {
                bubble(for: record)
                    .transition(.opacity.combined(with: .offset(y: -6)))
            }
            // The diary below starts from these moments; the writer trims it into the day.
            Text(String(localized: "모인 순간을 다듬어 하루를 정리해 보세요. 불꽃을 누르면 그 순간에서 온 문장이 잠깐 밝아져요.", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
                .font(.whisperCaption)
                .foregroundStyle(Color.whisperTextSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(WhisperSpacing.medium)
        .background(Color.whisperSurfaceFocus.opacity(0.7), in: RoundedRectangle(cornerRadius: WhisperRadius.card))
        .animation(.easeOut(duration: 0.18), value: selectedID)
        .sensoryFeedback(.selection, trigger: selectedID)
    }

    private func flameButton(_ record: WhisperRecord) -> some View {
        let isSelected = selectedID == record.id
        let isNew = newIDs.contains(record.id)
        return Button {
            selectedID = isSelected ? nil : record.id
            onSelect(selectedID)
        } label: {
            FlameCharacter(emotion: record.emotion, size: 40)
                .frame(width: 56, height: 56)
                .background(Circle().fill(Color.whisperSurfaceElevated).opacity(isSelected ? 1 : 0))
                .overlay(alignment: .topTrailing) {
                    if isNew {
                        Text(String(localized: "새로", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
                            .font(.whisperLabel)
                            .foregroundStyle(Color.whisperTextOnAccent)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Color.whisperAccentText))
                            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                            .fixedSize()
                    }
                }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isNew
            ? String(localized: "새 순간, \(spoken(record))", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale)
            : spoken(record))
        .accessibilityHint(String(localized: "두 번 탭하면 이 순간과, 일기에서 이 순간이 들어간 문장을 보여 줘요", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("journal.dayFlame.\(record.id.uuidString)")
    }

    private func bubble(for record: WhisperRecord) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: "\(time(record)) · \(DayJarEmotion.displayName(record.emotion))")
                .font(.whisperCaption)
                .foregroundStyle(Color.whisperBackground.opacity(0.8))
            Text(record.content)
                .font(.whisperBodyEmphasis)
                .foregroundStyle(Color.whisperBackground)
                .lineLimit(4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(WhisperSpacing.small)
        .background(Color.whisperTextPrimary, in: RoundedRectangle(cornerRadius: WhisperRadius.small))
        .accessibilityElement(children: .combine)
    }

    private func time(_ record: WhisperRecord) -> String {
        record.createdAt.formatted(Date.FormatStyle(locale: WhisperLocalization.locale, calendar: calendar,
                                                    timeZone: calendar.timeZone).hour().minute())
    }

    private func spoken(_ record: WhisperRecord) -> String {
        "\(time(record)), \(DayJarEmotion.displayName(record.emotion)), \(record.content)"
    }
}
