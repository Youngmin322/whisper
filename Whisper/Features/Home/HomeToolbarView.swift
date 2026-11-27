import SwiftUI

struct HomeToolbarView: View {
    let day: JournalDay
    let onOpenSettings: () -> Void
    let onOpenCollection: () -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) {
                settingsButton.frame(width: 76, alignment: .leading)
                Spacer(minLength: 8)
                dateLabel.fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 8)
                collectionButton.frame(width: 76, alignment: .trailing)
            }
            VStack(spacing: WhisperSpacing.small) {
                HStack { settingsButton; Spacer(); collectionButton }
                dateLabel
            }
        }
        .padding(.horizontal, 21)
        .padding(.top, 8)
        .padding(.bottom, 12)
    }

    private var settingsButton: some View {
        Button(action: onOpenSettings) {
            Image(systemName: "gearshape")
                .resizable()
                .scaledToFit()
                .frame(width: 22, height: 22)
                .frame(width: 48, height: 48)
                .contentShape(Rectangle())
        }
        .foregroundStyle(Color.whisperTextSecondary)
        .accessibilityLabel(String(localized: "설정", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
        .accessibilityIdentifier("home.settingsButton")
    }

    private var collectionButton: some View {
        Button(action: onOpenCollection) {
            HStack(spacing: 4) {
                Image("Jar")
                    .resizable().aspectRatio(contentMode: .fit)
                    .frame(width: 19, height: 23)
                    .accessibilityHidden(true)
                Text(String(localized: "선반", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale)).font(.whisperControl).lineLimit(1).minimumScaleFactor(0.85)
            }
            .frame(minWidth: 76, minHeight: 48)
            .contentShape(Rectangle())
            // Where a sealed jar lands.
            .background {
                GeometryReader { proxy in
                    Color.clear.preference(key: ShelfButtonFrameKey.self, value: proxy.frame(in: .named(FlameHomeScreen.space)))
                }
            }
        }
        .foregroundStyle(Color.whisperTextSecondary)
        .accessibilityLabel(String(localized: "선반", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
        .accessibilityHint(String(localized: "담아 둔 하루의 병을 봐요.", bundle: WhisperLocalization.bundle, locale: WhisperLocalization.locale))
        .accessibilityIdentifier("home.collectionButton")
    }

    private var dateLabel: some View {
        // "11월 26일 수요일", with the weekday as in the design.
        Text(DayJarText.dayDescription(day))
            .font(.whisperHandwriting(27))
            .foregroundStyle(Color.whisperTextPrimary)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .padding(.horizontal, 6)
            .background(alignment: .bottom) {
                Capsule().fill(Color.whisperSurfaceHighlight).frame(height: 7).offset(y: 2)
            }
            .accessibilityIdentifier("home.dateLabel")
    }
}
