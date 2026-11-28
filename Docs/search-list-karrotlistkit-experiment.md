# 검색 결과 목록: SwiftUI List와 KarrotListKit 비교 실험

브랜치: `experiment/karrot-listkit` · 측정일: 2026-11-25 · 환경: Xcode 27.2, iPhone 18 Pro 시뮬레이터

## 목적

같은 검색 결과 화면을 SwiftUI `List`와 UIKit 기반 [KarrotListKit](https://github.com/daangn/KarrotListKit) 4.7.0으로 각각 그리고, 같은 데이터·같은 동작에서 프레임 끊김을 비교한다.

## 구현

| 파일 | 역할 |
|---|---|
| `SearchList/JournalSearchResultComponent.swift` | 검색 결과 한 줄을 그리는 컴포넌트와 UIKit 셀 화면 |
| `SearchList/JournalSearchResultsCollectionView.swift` | UICollectionView와 KarrotListKit 어댑터를 SwiftUI에 넣는 연결부, 페이지 단위 로딩 |
| `SearchList/WhisperUIKitStyle.swift` | 디자인 시스템 폰트·색의 UIKit 버전, 불꽃 아이콘 이미지 캐시 |
| `JournalMemorySearchView.swift` | 검색창·빈 화면·화면 이동은 SwiftUI 그대로 두고 목록만 교체 |

- 실행 인자 `-WhisperSearchListEngine swiftui`를 주면 기존 SwiftUI `List`로 그린다. 기본값은 KarrotListKit이다.
- 빌드할 때 KarrotListKit 매크로를 한 번 신뢰(Trust & Enable)해야 한다.

## 측정 방법

`WhisperTests/Features/Journal/SearchListPerformanceTests.swift`

- **데이터:** 순간 기록 3,000건. 모두 '산책'이 들어 있어서 '산책'으로 검색하면 3,000건이 나온다.
- **입력 단계:** 검색어를 9번 바꾼다(`산 → 산책 → … → 기억 → 산책`). 한 번 바꿀 때마다 180ms 간격을 둔다.
- **스크롤 단계:** 매 프레임 45pt씩, 360프레임 동안 내린다(약 16,000pt, 빠르게 넘기는 속도).
- **지표:** CADisplayLink로 프레임 시각을 기록한다. 목표 간격의 1.5배를 넘긴 시간을 hitch로 보고, 초당 hitch ms(hitch ratio)를 쓴다.
- **반복:** 두 방식을 번갈아 3라운드 실행한다. 라운드마다 순서를 바꾼다.
- **실행 방법:** 평소 CI에서는 꺼져 있다. 아래처럼 실행한다.

```bash
TEST_RUNNER_WHISPER_PERF=1 xcodebuild test -scheme Whisper \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' \
  -only-testing:"WhisperTests/SearchListPerformanceTests/compareEngines()"
```

> 시뮬레이터는 실제 기기와 CPU·GPU가 다르다. 절대값보다 두 방식의 상대 차이로 읽는다.

## 1차 결과: KarrotListKit이 더 느렸다

| 단계 | SwiftUI List | KarrotListKit (1차) |
|---|---|---|
| 입력: 초당 hitch | 445~467ms/s | 784~820ms/s |
| 입력: 가장 긴 프레임 | 112~121ms | **499~711ms** |
| 스크롤: 초당 hitch | 5~19ms/s | 35~182ms/s |

### 원인 (`SearchListBreakdownTests`로 단계별 측정)

1. **화면용 문자열을 결과 전체에 대해 미리 만들었다.** 날짜 형식, 번역 문구, 접근성 라벨을 3,000건 모두 미리 만드는 데 143ms가 들었다. SwiftUI `List`는 화면에 보이는 행만 계산하므로 이 비용이 없다.
2. **결과 3,000건을 한 섹션에 한꺼번에 넣었다.** KarrotListKit의 세로 레이아웃은 섹션의 셀 전체를 하나의 그룹으로 계산한다. 그래서 셀 크기가 하나 확정될 때마다 3,000개를 다시 배치했다.
3. **셀을 다시 보여 줄 때마다 크기를 새로 쟀다.** KarrotListKit의 크기 캐시(`usesCachedViewSize`)가 기본으로 꺼져 있다.

## 개선

1. **ViewModel 줄이기:** ViewModel에는 비교에 필요한 원본 값만 담는다. 화면용 문자열은 셀이 실제로 나올 때 만든다. ViewModel 생성 시간이 143ms에서 1ms로 줄었다.
2. **페이지 단위 로딩:** 60건씩 붙이고, 끝에 가까워지면 `onReachEnd`로 다음 묶음을 붙인다. 당근 피드와 같은 방식이다.
3. **크기 캐시 켜기:** `KarrotListKitFeatureFlag`로 `usesCachedViewSize`를 켰다.
4. **폰트 재사용:** 손글씨 폰트를 셀마다 만들지 않고 한 번만 만든다.

목록 갱신(apply + layout) 시간:

| 시점 | 1차 | 개선 후 |
|---|---|---|
| 첫 결과 3,000건 | 187ms | 30ms |
| 500건으로 바뀜 | 43ms | 11ms |
| 다시 3,000건 | 154ms | 1.3ms |

## 2차 결과

| 단계 | SwiftUI List | KarrotListKit (개선 후) |
|---|---|---|
| 입력: 초당 hitch | 432~503ms/s | 449~517ms/s |
| 입력: 가장 긴 프레임 | 119~134ms | 116~143ms |
| 스크롤: 초당 hitch | 2.7 / 13.5 / 54.4ms/s | **0 / 0 / 0ms/s** |
| 스크롤: 가장 긴 프레임 | 33.3ms (3라운드 모두) | 16.7ms (3라운드 모두) |

## 해석

- **스크롤:** KarrotListKit 쪽은 3라운드 모두 끊긴 프레임이 없었다. SwiftUI `List`는 라운드마다 2.7~54ms/s 사이로 흔들렸다.
  - 단, KarrotListKit은 페이지 단위로 셀을 붙이고 SwiftUI `List`는 전체 3,000건을 받는다. 그래서 이 차이는 렌더링 엔진만의 차이가 아니라 **"페이지 로딩을 포함한 구조"의 차이**다.
- **입력:** 두 방식이 같은 수준이다. 남은 비용(가장 긴 프레임 약 120ms)은 목록이 아니라 검색 화면이 body를 계산할 때마다 `JournalArchiveIndex`를 새로 만드는 데서 나온다(약 71ms + 검색 15ms). 이 부분은 목록 방식과 관계없이 고칠 수 있는 다음 과제다.
- **배운 점:** 라이브러리를 바꾸는 것만으로 빨라지지 않았다. 1차 구현은 오히려 느렸다. 측정으로 원인을 나눠 보고, 라이브러리가 전제한 사용 방식(보이는 셀만 계산, 페이지 단위 로딩, 크기 캐시)에 맞췄을 때 차이가 생겼다.

## 남은 일

- [ ] 실제 기기(ProMotion 120Hz)에서 같은 측정
- [ ] 검색 인덱스를 데이터가 바뀔 때만 다시 만들도록 바꾸고 입력 단계 다시 측정
- [ ] SwiftUI `List`에도 같은 페이지 단위 로딩을 적용해 엔진 차이만 따로 비교
- [ ] VoiceOver로 목록 탐색과 선택을 실제로 확인(자동 테스트는 화면 글자만 확인함)
