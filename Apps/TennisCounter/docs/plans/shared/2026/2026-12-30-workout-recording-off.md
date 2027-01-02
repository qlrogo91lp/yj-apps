# 워치 건강 권한이 꺼져 있을 때의 안내 (YJ-99, YJ-61의 Ralli 부분)

**목표:** 운동 기록이 안 되는 까닭을 알리고, 점수와 경기 시간은 그대로 센다.

**구조:** 공용 `WorkoutSessionService` 는 수집 상태와 권한 조회만 새로 알린다. 시작·종료 순서는 그대로다.
Ralli 워치의 `WorkoutRecording` 이 권한, 기록 상태, 안내, 이어지는 시계, 앞 구간의 값을 소유하고
`WorkoutSessionViewModel` 은 여기에 맡긴다. 화면은 값과 콜백만 받는다.

**기준:** Linear YJ-99 댓글(2026-12-30), 확정 그림 `ralli-final-4-health.png`

## 지킬 것

- 하루치핏·골프의 동작은 그대로. 실패한 세션을 공용 패키지가 스스로 지우지 않는다
- SwiftData·CloudKit 모델, 앱 버전은 바꾸지 않는다
- `sharingAuthorized` 가 아니면 꺼진 것으로 본다
- 권한을 켠 사람의 화면·시간·저장값은 지금과 같다

## 놓치기 쉬운 것 (테스트로 묶는다)

1. 거부한 뒤 켜고 돌아오면 시간이 0으로 돌아가지 않는다
2. 멈췄다 다시 시작하면 앞 구간의 칼로리가 사라지거나 두 번 더해지지 않는다
3. 다시 시작하는 중에 운동을 끝내면 새 세션이 남지 않는다
4. 정지 중에 켜고 돌아와도 정지가 풀리지 않는다
5. 정말 0인 칼로리는 0으로, 재지 못한 것은 "–"로 남는다

## 작업

### 1. YJKit — 시작 실패를 알린다
- `WorkoutCore/WorkoutCollectionState.swift` (새 파일): `idle, starting, collecting, failedToStart, interrupted` 와 `failing()`
- `WorkoutSessionService`: `@Published collectionState`, `isRecordingAuthorized`, `shouldRequestAuthorization()`, `resetLiveMetrics()`
- `WorkoutMetricsMessage`: `isMeasured`(없으면 true, false 일 때만 싣는다)
- 테스트: `failing()` 전이, 메시지 왕복과 옛 페이로드
- 확인: `make kit-test`

### 2. Ralli 공유·iPhone — 재지 못한 칼로리는 nil
- `MatchEndMessage.calories` 를 optional 로. `kcalAtEnd == nil` 이면 nil
- `workoutEndMessage(isMeasured:otherHealthKitUUIDs:)`. 재지 못했으면 칼로리·심박 nil, 시간은 남긴다
- iPhone VM: `isMeasured == false` 이면 `kcalAtEnd` nil
- `WorkoutSessionRecorder`: 이어 붙인 앞 구간의 건강 앱 운동을 따로 보이지 않게 숨긴다(기존 `HiddenTennisWorkout`)
- 테스트: 정말 0 과 nil 구분, 옛 페이로드, 숨김

### 3. Ralli 워치 — 기록 상태
- `WorkoutSession/Recording/WorkoutRecordingState.swift`: `resolve(isAuthorized:collection:)`
- `Recording/RecordingOffNoticeStore.swift`: 한 번만 알림, 켜진 것을 보면 다시 알릴 수 있게
- `Recording/WorkoutRecording.swift`: start / appBecameActive / retry / keepScoreOnly / pause / resume / end
- `WorkoutSessionViewModel` 연결, `ScoreViewModel.isBeforeFirstPoint`
- 테스트: 상태 표, 안내 횟수, 위 1~4, VM 저장값

### 4. Ralli 워치 — 화면
- `HomeView` 두 줄, `Recording/Components/RecordingNotice`, `Recording/RecordingHowToView`, `Recording/RecordingOffMetricsView`, `Score/Components/RecordingOffBadge`, 문구
- 확인: 40mm·울트라 × 한국어·영어, 권한을 켠 화면 비교

### 5. 마무리
- iPhone·워치 테스트와 빌드, 하루치핏·골프 테스트와 빌드, 한잔 테스트(YJKit 변경), lint·format, PR
