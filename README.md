# DuplexSwitch

메뉴 막대에서 프린터를 고르고 단면/양면 기본값을 바꾸는 macOS 유틸리티입니다.
`lpoptions`로 CUPS 사용자 기본값을 바꾸기 때문에, 이후 어떤 앱에서 인쇄해도 그 설정이 기본으로 적용됩니다.

- 메뉴 막대에만 표시 (Dock 없음, `LSUIElement`)
- 앱 샌드박스 없음 (`lpoptions` 실행에 필요)
- 메뉴 막대 아이콘이 현재 기본값을 반영 (단면 = `printer`, 양면 = `printer.fill`)
- 프리셋(프린터 + 모드)을 메뉴에서 한 번에 전환
- 로그인 시 자동 실행은 **기본 꺼짐**, 메뉴에서 직접 켜고 끔
- Xcode 프로젝트(`DuplexSwitch.xcodeproj`)와 Swift Package, 두 가지로 빌드 가능

## 빌드와 실행

```bash
./build.sh                 # dist/DuplexSwitch.app 생성 (Xcode가 있으면 Xcode로, 없으면 Swift Package로)
open dist/DuplexSwitch.app
```

Xcode에서 열어 실행/디버깅하려면:

```bash
open DuplexSwitch.xcodeproj
```

- 스킴: `DuplexSwitch` (shared), 타깃: macOS 앱, 배포 대상 14.0
- `Info.plist`는 `Resources/Info.plist`를 그대로 쓰고(`GENERATE_INFOPLIST_FILE = NO`), 샌드박스 엔타이틀먼트가 없습니다.
- 서명은 `Sign to Run Locally`(ad-hoc)입니다. 배포하려면 Signing & Capabilities에서 팀을 지정하세요.
- Xcode를 새로 설치한 직후 `xcodebuild`가 "required plug-in failed to load"로 실패하면 한 번만 `xcodebuild -runFirstLaunch`를 실행하세요.
- 새 Swift 파일을 추가할 때는 Xcode에서 타깃에 추가해야 합니다(프로젝트를 폴더 동기화 그룹이 아닌 명시적 파일 목록으로 구성했습니다).

Swift Package 빌드(`swift build`)는 Xcode 없이도 동작하지만, `Info.plist`가 없는 실행 파일이라 메뉴 막대 앱으로 쓰려면 `build.sh`가 만드는 앱 번들을 쓰세요.

상시 사용하려면 `/Applications`로 복사한 뒤 실행하세요.

```bash
cp -R dist/DuplexSwitch.app /Applications/
open /Applications/DuplexSwitch.app
```

## 현재 상태 확인

앱이 실제로 무엇을 감지하는지 메뉴를 열지 않고 확인할 수 있습니다.

```bash
./dist/DuplexSwitch.app/Contents/MacOS/DuplexSwitch --probe
```

예시 출력:

```
Office_Printer                          CNDuplex=DuplexFront (사용자 설정)  양면
HP_LaserJet_M404                        Duplex=None (프린터 기본)           단면
```

## 로그인 시 자동 실행

기본값은 **꺼짐**입니다. 메뉴의 `로그인 시 자동 실행` 항목으로 켜고 끄며, 켜져 있으면 체크 표시가 보입니다.
시스템 설정에서 사용자가 차단한 경우(`.requiresApproval`)에는 항목 제목 뒤에 `(승인 필요)`가 붙습니다.

```bash
./dist/DuplexSwitch.app/Contents/MacOS/DuplexSwitch --autostart status   # 꺼짐/켜짐/승인 필요
./dist/DuplexSwitch.app/Contents/MacOS/DuplexSwitch --autostart on
./dist/DuplexSwitch.app/Contents/MacOS/DuplexSwitch --autostart off
```

`SMAppService.mainApp`은 **앱 번들 경로** 기준으로 등록됩니다. `dist/`나 Xcode 빌드 산출물에서 켜면 그 경로가 등록되므로, 상시 사용할 때는 `/Applications`에 복사한 뒤 거기서 켜세요.

```bash
cp -R dist/DuplexSwitch.app /Applications/ && open /Applications/DuplexSwitch.app
```

## 프리셋

메뉴의 `현재 설정을 프리셋으로 추가`를 누르면 지금 선택된 프린터·모드가 프리셋이 됩니다. 목록에서 프리셋을 클릭하면 그 프린터의 기본값이 바로 바뀌고, 아이콘과 상태 문구도 함께 갱신됩니다. `프리셋 삭제`로 지웁니다.

- **프린터당 하나**입니다. 같은 프린터로 다시 추가하면 기존 프리셋을 교체합니다. 최대 20개.
- 프리셋에는 옵션 채널(`sides` / `Duplex` / `CNDuplex`)도 함께 저장합니다. 그래서 클릭했을 때 `lpoptions -l` 조회(느린 경로) 없이 바로 씁니다.
- 저장 위치는 `UserDefaults`(`presets.v1`)입니다.
- **전역 단축키는 넣지 않았습니다.** Carbon `RegisterEventHotKey`로 `⌃⌥1`~`⌃⌥9`를 붙여 봤지만, 포커스가 다른 앱에 있을 때 동작이 불안정하고 충돌 관리 비용만 남아서 걷어냈습니다. 필요해지면 그때 다시 검토하는 편이 낫습니다.

### 기본 프린터까지 함께 바꾸기

메뉴의 `프리셋 적용 시 기본 프린터도 변경`을 켜면, 프리셋을 적용할 때 그 프린터를 시스템 기본 프린터로도 지정합니다(`lpoptions -d`). 끄면 듀플렉스 설정만 바뀝니다. 기본값은 꺼짐입니다.

순서를 **듀플렉스 설정 → 기본 프린터**로 잡았습니다. 그래서 큐가 옵션을 무시하거나 실패하면 시스템 기본 프린터는 건드리지 않고, 메뉴에 실패 사유만 남습니다. 기본 프린터 변경도 `lpstat -d`로 다시 읽어 확인합니다.

```bash
BIN=/Applications/DuplexSwitch.app/Contents/MacOS/DuplexSwitch
$BIN --preset default on      # 켜기 (끄기는 off)
$BIN --preset apply 1         # 설정대로 기본 프린터까지 변경
```

>`lpoptions -d`는 사용자 설정 파일뿐 아니라 스케줄러의 기본 대상도 바꿔서 `lpstat -d`에 즉시 반영됩니다. 되돌릴 때는 설정 파일을 되돌리는 것으로는 부족하고 `lpoptions -d <원래 프린터>`를 다시 실행해야 합니다.

```bash
BIN=/Applications/DuplexSwitch.app/Contents/MacOS/DuplexSwitch
$BIN --preset list
$BIN --preset add Office_Printer longEdge    # simplex | longEdge | shortEdge
$BIN --preset apply 1
$BIN --preset clear
```

## 디버깅

메뉴 구성이 기대와 다를 때, 메뉴 항목을 로그로 덤프할 수 있습니다.

```bash
DUPLEX_SWITCH_LOG_MENU=1 /Applications/DuplexSwitch.app/Contents/MacOS/DuplexSwitch
# DuplexSwitch: menu → 프린터 | *Office_Printer | … | 인쇄 방식 | *단면 | 양면 | 현재 기본값: 단면 (CNDuplex=None) | --- | 새로 고침 | 로그인 시 자동 실행 | --- | 종료
```

`*`는 체크 표시된 항목입니다. 아이콘 변경 로그(`DuplexSwitch: icon -> printer.fill`)도 같은 방식으로 확인됩니다.

## 어떻게 동작하나

프린터마다 양면 설정을 표현하는 CUPS 옵션 이름이 다릅니다. 앱은 `lpoptions -p <프린터> -l`(프린터가 지원하는 옵션)을 읽어 아래 순서로 판단합니다.

| 채널 | 사용 조건 | 값 |
| --- | --- | --- |
| `sides` | IPP/AirPrint 큐 | `one-sided`, `two-sided-long-edge`, `two-sided-short-edge` |
| `Duplex` | 일반 PPD 큐 (HP, Brother 등) | `None`, `DuplexNoTumble`, `DuplexTumble` |
| `CNDuplex` | Canon 드라이버 큐 | `None`, `DuplexFront` (긴/짧은 쪽 구분 없음) |

- 사용자가 바꾼 값은 `lpoptions -p X`(덮어쓴 값만 출력)에서, 아직 안 바꿨으면 `-l` 출력의 `*` 표시(프린터 기본값)에서 읽습니다.
- 값을 쓴 뒤 반드시 다시 읽어 확인하고, 반영되지 않았으면 메뉴에 경고를 표시합니다.
- `lpoptions -l`은 프린터에 따라 1초 이상 걸리고, 꺼진 프린터는 응답이 없습니다. 그래서 이 조회만 백그라운드에서 하고 8초 타임아웃을 둡니다.

## 알아둘 점

- **일부 앱은 자기 설정을 우선합니다.** 인쇄 대화상자가 이전에 쓴 프리셋을 기억하면 기본값이 반영되지 않을 수 있습니다. 특히 macOS의 `최근 사용한 설정` 프리셋은 프린터 이름(`CNPrinterID`)까지 고정하므로, 그때는 대화상자에서 프리셋을 `기본 설정`으로 바꿔 보세요.
- **프린터를 시스템 설정에서 다시 등록하면 큐 이름이 바뀔 수 있습니다.** 예: `Office_Printer` → `Office_Printer_1`. 이때 기존 프리셋은 `(프린터 없음)`으로 비활성화되고, 목록에서 그 프린터를 선택해 프리셋을 다시 추가해야 합니다. 앱은 없는 큐에 값을 쓰지 않고 오류를 표시합니다.
- 메뉴에는 **스케줄러에 등록된 큐**(`lpstat -p`)만 나옵니다. 예전에 쓰던 큐가 `lpstat -e`에 남아 있어도 표시하지 않습니다.
- 되돌리기: `lpoptions -p <프린터> -x sides` (또는 `-x Duplex`, `-x CNDuplex`)로 덮어쓴 값을 지우면 프린터 기본값으로 돌아갑니다. 기본 프린터는 `lpoptions -d <프린터>`로 바꿉니다.
- 시스템 설정에 보이는 이름과 CUPS 큐 이름은 다를 수 있습니다.

## 다음 단계로 남겨둔 것

- 프리셋에 "시스템 기본 프린터도 함께 바꾸기" 옵션 (`lpoptions -d`)
- 양면 아이콘에 긴 쪽/짧은 쪽 구분 표시 (현재는 양면 = `printer.fill` 하나)
- 큐 이름 대신 사용자 지정 이름 붙이기 (지금은 CUPS 큐 이름 그대로 표시)
- (보류) 전역 단축키 — 포커스 이동 시 불안정해서 제거함

## 구조

```
DuplexSwitch.xcodeproj/   Xcode 앱 타깃 (Release/Debug, 공유 스킴)
Package.swift             Xcode 없는 환경용 Swift Package
Resources/Info.plist      LSUIElement = YES
build.sh                  dist/DuplexSwitch.app 생성
Sources/DuplexSwitch/
  AppMain.swift        앱 시작 (+ --probe, --autostart, --preset 분기)
  AppDelegate.swift    상태 아이템, 메뉴 구성, 아이콘 상태, 프리셋 메뉴
  PrinterController.swift  lpstat/lpoptions 호출, 캐시, 적용/검증
  DuplexMode.swift     옵션 채널 감지와 모드 매핑
  Preset.swift         프리셋 저장(UserDefaults) + --preset 명령
  AutoStart.swift      로그인 항목 등록/해제 (SMAppService)
  Shell.swift          Process 실행 + 타임아웃
  Probe.swift          --probe 출력
```

## 배포할 때 주의

`/Applications`에 앱을 다시 복사하면, 이전에 한 번 승인된 로그인 항목(BTM 기록)이 되살아나 `로그인 시 자동 실행`이 켜질 수 있습니다. 배포 후 메뉴에서 상태를 확인하고, 필요 없으면 꺼 주세요(`--autostart off`).
