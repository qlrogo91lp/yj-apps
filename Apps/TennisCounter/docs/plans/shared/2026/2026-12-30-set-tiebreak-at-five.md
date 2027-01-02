# 5:5 타이브레이크 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 6게임 세트에서 5:5가 되면 7점 타이브레이크를 하고 6:5로 끝내는 규칙을 고를 수 있게 한다.

**Architecture:** `MatchOptions` 가 타이를 시작하는 게임 수 `tieBreakAt: Int?`(nil = 타이 없음)를 갖고, 예전 `noTieRule` 은 여기서 계산한다. 고르기·저장·옛 설정 읽기는 두 앱이 같이 쓰는 `TieBreakPreference` 하나가 맡는다. 두 `ScoreViewModel` 은 타이 시작과 타이 종료만 `tieBreakAt` 으로 판정하고 일반 승리·무승부는 `gameThreshold` 를 그대로 쓴다.

**Tech Stack:** SwiftUI, Swift Testing, WatchConnectivity(`ConnectivityCore`)

**Spec:** Linear [YJ-99](https://linear.app/yj-workpace/issue/YJ-99) 의 "1. 5:5 타이"와 "시안 확정" 댓글(1안)

## Global Constraints

- 저장 모델(SwiftData·CloudKit), 다른 앱, YJKit, 앱 버전·빌드 번호는 바꾸지 않는다
- 저장된 값이 없으면 "타이 없음"이다. 게임 수 4·5·6 모두 같다 (2026-12-30 윤재 확정. 시안의 "처음 값 6:6"은 따르지 않는다)
- 고를 수 있는 값: 6게임 없음·5:5·6:6 / 5게임 없음·5:5 / 4게임 없음·4:4
- 메시지는 예전 키 `noTieRule`·`gameThreshold` 를 계속 보내고, 새 키 `tieBreakAt`(Int)는 타이가 있을 때만 더한다
- 문구 ko / en: `6:4면 끝 · 5:5면 타이` / `6-4 wins · tiebreak at 5-5`. 타이 없음은 `6:4면 끝 · 6:6이면 무승부` / `6-4 wins · draw at 6-6`

## Review Focus

- 스위치를 만지지 않고 쓰던 사람: 게임 수를 무엇으로 두었든 "타이 없음"이 유지된다 (Task 2)
- 메시지의 `tieBreakAt` 이 게임 수와 맞지 않는 값(3, 7): 무시하고 예전 뜻으로 읽는다 (Task 1)
- 5:5 를 고르고 게임 수를 5 → 6 으로 되돌림: 5:5 가 남는다. 6게임에서 없음을 고른 뒤에는 되살아나지 않는다 (Task 2)
- 타이 마지막 포인트를 되돌림: 5:5, 6:0 상태로 돌아가고 다시 이길 수 있다 (Task 3)
- 3세트 + 매치 타이브레이크에서 6:5 로 끝난 세트: 1:1 이면 10점 매치 타이로 간다 (Task 3)

---

### Task 1: 규칙 값과 시작 메시지

**Files:**
- Modify: `Shared/Models/MatchOptions.swift`, `Shared/Services/ConnectivityMessages.swift`
- Test: `iosTests/Shared/ConnectivityMessagesTests.swift`, `iosTests/Shared/MatchOptionsTests.swift`(새로)

**Interfaces (Produces):**
- `MatchOptions.tieBreakAt: Int?`, `var noTieRule: Bool { tieBreakAt == nil }`
- `init(mode:noAdRule:tieBreakAt: Int?, gameThreshold: = 6, matchTieBreak: = false)`; 기존 `init(…noTieRule:…)` 은 `tieBreakAt = noTieRule ? nil : gameThreshold` 로 유지
- `static func tieBreakChoices(gameThreshold: Int) -> [Int]` — 6 → [5, 6], 그 외 → [gameThreshold]

- [ ] 실패하는 테스트: 5:5 왕복 `tieBreakAt == 5`; 5:5 메시지의 `noTieRule == false`·`gameThreshold == 6`; 키가 없는 옛 메시지는 6:6 / 없음 / 5게임 5:5; `tieBreakAt` 3·7 은 옛 뜻으로; 타이 없음 메시지에는 새 키가 없고 `noTieRule == true`
- [ ] 실패 확인 → 구현 → 통과

### Task 2: 고르기와 저장

**Files:**
- Create: `Shared/Models/TieBreakPreference.swift`
- Modify: 두 `ModeViewModel.swift` (`init(defaults: UserDefaults = .standard)`, `tieBreakAt: Int?` get/set, `tieBreakChoices: [Int?]`, `selectNextTieBreak()`)
- Test: `iosTests/Shared/TieBreakPreferenceTests.swift`, `iosTests/WorkoutSession/Match/ModeViewModelTests.swift`, `watchosTests/WorkoutSession/Match/ModeViewModelTests.swift`

**Interfaces (Produces):** `struct TieBreakPreference: Equatable`
- `init(defaults: UserDefaults)`, `func save(to: UserDefaults)`
- `func tieBreakAt(gameThreshold: Int) -> Int?`, `mutating func select(_ tieBreakAt: Int?, gameThreshold: Int)`
- `static func choices(gameThreshold: Int) -> [Int?]` — 없음이 맨 앞
- `static func ruleKey(tieBreakAt: Int?, gameThreshold: Int) -> String` — `mode_tie_rule_<게임 수>_<none|시작 게임>`

키: 예전 `lastNoTieRule` 그대로, 6게임 5:5 는 새 `lastTieBreakAtFive`. `lastNoTieRule` 이 없으면 타이 없음, `lastTieBreakAtFive` 가 없으면 false.

- [ ] 실패하는 테스트: 저장값 `lastNoTieRule` false/true × 게임 수 4·5·6 이 예전과 같은 규칙; 빈 저장소 → 게임 수 4·5·6 모두 없음; 5:5 → 게임 수 4 → 6 에서 5; 없음 선택 후 되살아나지 않음; 재실행 뒤 유지; 워치 순환 6 → 없음 → 5 → 6
- [ ] 실패 확인 → 구현 → 통과

### Task 3: 판정

**Files:** Modify 두 `ScoreViewModel.swift` 의 `checkSetUpdate()`; Test 두 `ScoreViewModelTests.swift`

- [ ] 실패하는 테스트(양쪽 같게): 5:3 계속 · 6:4 끝 · 5:5 타이 · 7:5 로 이기면 (6,5) 승 · 지면 (5,6) 패 · 6:6 까지 가면 2점 차까지 계속 · 되돌리기(마지막 포인트, 타이 진입) · 3세트에서 6:5 뒤 다음 세트 · 6:5/5:6 뒤 매치 타이브레이크 10점 · 6:6 과 없음은 전과 같음
- [ ] 실패 확인 → 구현 → 통과

### Task 4: 화면

**Files:** 두 `ModeView.swift`, 두 `Localizable.xcstrings`, 두 `Features/WorkoutSession/README.md`

- [ ] 타이 줄을 게임 수 바로 아래에 둔다. 워치는 누를 때마다 바뀌는 버튼(60×32), iPhone 은 폭 160 세그먼트. 규칙 줄은 회색 작은 글씨
- [ ] 문구: 라벨 `mode_tie`(워치 타이 / Tiebreak, iPhone 타이브레이크 / Tiebreak), `mode_tie_none`(없음 / None), `mode_tie_value_format`(`%1$lld:%1$lld` / `%1$lld-%1$lld`), 규칙 7개. 안 쓰게 된 `mode_no_tie` 삭제

### Task 5: 확인과 PR

- [ ] 6:5 기록이 목록·상세·결과·공유에서 맞게 보이는지 확인. 40mm·울트라 × 한국어·영어, iPhone 화면
- [ ] iPhone·워치 테스트, 두 앱 빌드, `make lint`·`make format`, PR (머지 안 함)
