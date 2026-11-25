# Whisper

순간의 생각과 감정을 글·사진으로 남기고, 하루가 끝나면 그 순간들을 모아 한 편의 일기로 정리하는 iOS·iPadOS 앱입니다.

[App Store에서 보기](https://apps.apple.com/kr/app/id6804648460) · 개인 프로젝트(기획·디자인·개발·출시·운영) · 2026.08 ~

| 항목 | 내용 |
| --- | --- |
| 플랫폼 | iOS / iPadOS 26 이상 |
| 언어·UI | Swift 6, SwiftUI (글쓰기 영역 일부 UIKit) |
| 데이터 | SwiftData + `SchemaMigrationPlan` |
| 동시성 | Swift Concurrency (`async/await`, `actor`, `Task` 취소) |
| 테스트 | Swift Testing, 단위·뷰 테스트 208개 |
| 자동화 | GitHub Actions, fastlane, Cloudflare Worker, Slack |
| 지원 언어 | 한국어, 영어 (앱 내 언어 선택) |

## 주요 기능

- **순간 남기기**: 글, 여러 장의 사진(앨범·카메라), 감정을 함께 기록합니다.
- **하루 일기**: 오늘 남긴 순간들을 모아 한 편의 일기로 엮습니다.
- **작성 중인 기록 이어 쓰기**: 닫은 초안은 각각 보관되고, 홈에서 골라 다시 이어 쓸 수 있습니다.
- **보관함과 검색**: 날짜별 보관함, 본문·감정 검색과 일치 위치 미리보기를 제공합니다.
- **감정 불꽃**: 감정마다 다른 불꽃 캐릭터가 홈에서 움직이고, 하루를 마치면 병에 담깁니다(Metal 셰이더, 햅틱).
- **iPad 전용 레이아웃**: 사이드바, 넓은 편집기, 읽기 화면을 따로 구성했습니다.

## 출시 후 해결한 문제

출시 이후 사용자 피드백과 코드 점검에서 발견한 문제를 버전 업데이트로 고쳐 왔습니다. 문제마다 회귀 테스트를 함께 추가했습니다.

### 1. 늦게 도착한 사진이 최신 선택을 덮어쓰는 문제

- **문제**: 사진을 고른 뒤 로딩이 끝나기 전에 다른 사진을 고르거나 첨부 영역을 접으면, 이전 요청의 결과가 늦게 도착해 최신 선택을 덮어쓰거나 사진이 기록에서 빠졌습니다.
- **해결**
  - 로딩 작업의 주인을 첨부 영역이 아닌 작성 화면으로 옮겨, 영역을 접어도 전송이 취소되지 않게 했습니다.
  - 요청마다 `generation` UUID를 발급하고, 결과를 반영하기 전에 현재 요청과 같은지 확인합니다. 새 요청이 오면 이전 `Task`를 취소합니다.
  - 무거운 이미지 처리는 `Task.detached`로 분리하고, `withTaskCancellationHandler`로 취소를 전파합니다.
  - 로딩이 끝나기 전에는 저장할 수 없게 막았습니다.
- **코드**: [`PhotoAttachmentLoader.swift`](Whisper/Shared/Photos/PhotoAttachmentLoader.swift), 테스트 [`PhotoAttachmentLoaderTests.swift`](WhisperTests/Shared/Photos/PhotoAttachmentLoaderTests.swift)

### 2. 업데이트 후 기존 기록을 열 수 없는 문제

- **문제**: 1.0에서 1.1.0으로 업데이트한 뒤 기존 기록을 열 수 없었습니다. 데이터 이전 단계에서 구버전 저장 형식을 처리하는 과정이 빠져 있었습니다.
- **해결**
  - 데이터를 초기화하지 않고, 구버전과 새 형식을 함께 다루는 **중간 스키마(`WhisperLegacyBridgeSchema`)**를 추가했습니다.
  - 구버전 → 중간 스키마는 lightweight로, 중간 스키마 → V1은 custom 단계에서 기록과 결심 데이터를 새 모델로 복사합니다.
  - 이후 모델이 바뀔 때마다 버전을 추가해, 지금은 구버전부터 V7까지 단계별로 이전됩니다.
- **코드**: [`WhisperSchema.swift`](Whisper/Data/WhisperSchema.swift)의 `WhisperMigrationPlan`, 테스트 [`WhisperMigrationTests.swift`](WhisperTests/Data/WhisperMigrationTests.swift), [`LegacyJournalSnapshotTests.swift`](WhisperTests/Features/Journal/LegacyJournalSnapshotTests.swift)

### 3. 알림 예약과 저장 기록이 어긋나는 문제

- **문제**: OS 알림 예약과 앱 데이터 저장이 따로 처리돼, 한쪽만 성공하면 실제 예약과 앱에 저장된 기록이 달라질 수 있었습니다. AI 도구를 활용한 코드 점검에서 발견했습니다.
- **해결**
  - 저장에 실패하면 새로 예약한 알림을 취소하고 이전 예약을 복원하는 **보상 처리(rollback)**를 추가했습니다.
  - `actor` 기반 게이트(`WhisperNotificationScheduleGate`)로 예약 변경을 **직렬화**해, 동시에 들어온 변경이 서로 덮어쓰지 않게 했습니다.
  - OS에 실제로 예약된 알림과 저장 기록을 대조해 불일치를 정리합니다.
- **코드**: [`CommitmentReminderScheduler.swift`](Whisper/Features/Reminders/CommitmentReminderScheduler.swift), [`RecordStore.swift`](Whisper/Data/RecordStore.swift), 테스트 [`RecordStoreReminderTests.swift`](WhisperTests/Features/Reminders/RecordStoreReminderTests.swift)

### 4. 손상된 초안 하나 때문에 모든 초안을 잃는 문제 (v2.0.x, #50)

- **문제**: 저장된 초안 중 하나라도 디코딩에 실패하면 정상 초안까지 복구되지 않을 수 있었습니다.
- **해결**: 초안을 하나씩 디코딩해 실패한 초안만 '읽을 수 없는 초안'으로 격리하고, 나머지는 정상적으로 복구합니다. 격리한 초안도 지우지 않고 원본과 사진을 기기에 그대로 보관하며, 화면에서 그 사실을 안내합니다.
- **코드**: [`WritingDraftStore.swift`](Whisper/Data/WritingDraftStore.swift), 테스트 [`WritingDraftStoreTests.swift`](WhisperTests/Data/WritingDraftStoreTests.swift)

### 5. 저장 도중 실패해도 글을 잃지 않기

- 최종 저장 전에 초안을 먼저 저장하고, 기록 삽입·사진 반영·초안 삭제를 같은 `ModelContext`에서 한 번에 저장합니다.
- 최종 저장이 실패하면 `rollback`으로 먼저 저장한 초안을 유지합니다.
- 구조도: [새 순간의 초안 저장과 확정 흐름](Docs/architecture/moment-save.png)

## 구조

![Whisper 기록과 일기 구조](Docs/architecture/overview.png)

- 화면에서 작성한 내용은 `WritingDraftStore`가 초안으로 보관하고, `RecordStore`가 기록·일기로 확정합니다. 두 저장소는 같은 SwiftData `ModelContext`를 공유합니다.
- 폴더는 `App`, `Features`(Home, Journal, Moments, Reminders), `Shared`, `Data`, `DesignSystem`, `iPad`로 나눴습니다.
- 디자인 시스템은 한때 로컬 Swift Package(`WhisperCore`, `WhisperDesignSystem`)로 분리해 색상·폰트는 public API로, 폰트 등록은 내부 구현으로 두었습니다. 이후 앱 하나에서만 쓰는 구조라 앱 내부로 다시 통합했습니다.
- 구조도 원본과 재생성 방법: [Docs/architecture](Docs/architecture/README.md)

## 배포 자동화

```text
Slack /testflight dev  →  Cloudflare Worker(요청 검증)  →  GitHub Actions(workflow_dispatch)
                                                              ↓
Slack 결과 알림  ←  Incoming Webhook  ←  fastlane(빌드·서명·TestFlight 업로드)
```

- Slack에서 `/testflight [dev|main]`으로 내부 TestFlight 빌드를 올리고, `/review 버전 빌드번호`로 기존 빌드를 App Store 심사에 제출합니다.
- Worker와 Slack 알림 스크립트, fastlane 설정에도 테스트가 있습니다.
- 업로드 후 TestFlight 그룹 연결이 실패한 빌드를 다시 연결하는 복구 절차를 마련했습니다.
- 설정 방법: [Docs/slack-deploy.md](Docs/slack-deploy.md)
- PR과 `main`·`dev` 푸시마다 [iOS CI](.github/workflows/ios-ci.yml)가 macOS 26 러너에서 빌드와 테스트를 실행합니다.

## 현지화

- 한국어(기본)와 영어를 지원합니다. 앱 설정에서 '시스템 설정 따르기 / 한국어 / English'를 고르면, 앱을 다시 시작하지 않아도 문구와 날짜에 바로 반영됩니다.
- 화면을 다시 만들지 않아서, 언어를 바꿔도 탐색 위치와 작성 중인 초안이 유지됩니다.
- 저장용 날짜 키와 감정 식별값은 언어와 분리해, 언어를 바꿔도 기존 기록과 검색이 그대로 동작합니다.

## 실행과 테스트

- Xcode 26 이상(Swift 6.2 이상), iOS 26 이상 시뮬레이터가 필요합니다.
- `Whisper.xcodeproj`를 열고 실행합니다. 별도 패키지 설치는 필요 없습니다.

```sh
bash Scripts/test-ios.sh
```

설치된 iPhone 시뮬레이터를 자동으로 고릅니다. 특정 기기는 `WHISPER_SIMULATOR_ID`, 빌드 경로는 `WHISPER_DERIVED_DATA` 환경 변수로 지정합니다.

## 버전 기록

| 버전 | 주요 변경 |
| --- | --- |
| 1.0 | 첫 출시: 결심 리마인드 중심의 기록 앱 |
| 1.1 ~ 1.3 | 1.0 저장소 데이터 이전 복구, 사진 첨부 로딩·저장 안정화, 여러 장 사진 첨부 |
| 2.0 | 사용자 피드백을 반영해 '순간 기록 + 하루 일기' 구조로 개편, 감정 불꽃 홈, Slack 배포 자동화 |
| 2.0.x | 손상된 초안 격리와 복구 |
| 2.1 | 앱 내 언어 선택과 현지화 개선 |

## 개발 방식

구현, 테스트 작성, 코드 점검에 AI 개발 도구를 활용했습니다. 제안된 변경은 직접 검토하고 테스트로 확인한 뒤 반영했습니다.
