# VN Port Kit

[English](README.md) | [한국어](README.ko.md)

[![CI](../../actions/workflows/ci.yml/badge.svg)](../../actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![Godot 4.7.2](https://img.shields.io/badge/Godot-4.7.2-478cbf.svg)](https://godotengine.org)
[![Python 3.11+](https://img.shields.io/badge/python-3.11%2B-3776ab.svg)](tools/pyproject.toml)

일본 비주얼 노벨(미연시)을 **macOS와 다국어 Windows로 포팅하기 위한 Godot 4 스타터 킷**입니다.
UI에 종속되지 않는 VN 런타임, 교체 가능한 UI 스켈레톤, 오프라인 어댑터 툴체인, 테스트와 CI까지
새 포팅 작업에 필요한 구성을 제공합니다. 참고용으로 바로 플레이할 수 있는 완성 데모가 함께
들어 있습니다.

## 왜 이 킷인가

일본 VN을 Mac + 다국어 Windows로 포팅할 때는 늘 같은 지점에서 실패합니다. Shift-JIS 가정,
CJK 폰트 누락, 작품마다 새로 만드는 메뉴와 게임플레이, 엔진을 넘나들 때 깨지는 세이브 등입니다.
VN Port Kit는 각 문제를 작고 명시적인 설계로 해결합니다.

- **하나의 정규화된 IR, 여러 어댑터.** 원본 스크립트를 오프라인에서 `.vns` JSON(플로우, 대사,
  스테이지, 오디오, 타이머, 챕터, 플러그인 훅의 26개 opcode)으로 컴파일합니다. 런타임은 IR만
  실행하므로 엔진 어댑터를 추가해도 코어와 UI를 건드리지 않습니다. [docs/IR_SPEC.md](docs/IR_SPEC.md) 참고.
- **UI 프레임워크가 아닌 UI 스켈레톤.** 모든 화면과 컴포넌트는 논리 ID(`screen:title`,
  `component:textbox` 등)로 주소가 지정되고, 작품별로 `.tscn` 또는 `.gd`로 오버라이드할 수
  있습니다. 작품에 필요한 것만 교체하면 됩니다. [docs/UI_CONTRACTS.md](docs/UI_CONTRACTS.md) 참고.
- **처음부터 끝까지 유니코드.** 텍스트는 어디서나 UTF-8/유니코드이고, CP932는 어댑터 경계에서만
  디코딩합니다. 에셋은 ASCII 매니페스트 키로 주소가 지정되므로 macOS NFC/NFD나 Windows 코드
  페이지 문제가 없습니다. 레지스트리, ANSI API, OS 로케일 호출도 쓰지 않습니다.
- **실제로 렌더링되는 루비(후리가나).** Godot 4.7의 `RichTextLabel`에는 루비 태그가 없어서
  `VNTextLabel` + `VNRubyEffect`(순수 GDScript)를 제공합니다. 읽기는 본문 글자 위에 가운데
  정렬되고 화면 밖으로 넘치지 않게 제한되며, 줄바꿈된 줄에서도 타자기 효과와 함께 나타납니다.
- **즉시 복원되는 세이브.** 게임 상태에 스크립트 커서, 호출 스택, 플래그, RNG 상태, 스테이지,
  오디오, 백로그, 대기 중인 입력까지 포함합니다. 로드는 스크립트를 재생하지 않고 스테이지,
  오디오, 대기 중인 대사/선택지/타이머/플러그인을 다시 맞춥니다. 챕터 변경과 선택지에서 자동
  세이브, 수동 슬롯 12개, PNG 썸네일, 스키마 버전 관리, 손상 슬롯 격리를 지원합니다.
- **런타임과 싸우지 않는 Mode B.** 미니게임이나 메뉴가 많은 작품은 일반 Godot 씬으로 유지합니다.
  `plugin` 명령이 등록된 핸들러에 제어를 넘기고(`ctx.ui_host` 경유) 결과와 함께 스크립트를
  재개합니다.
- **구조적으로 테스트 가능.** `VNContext`는 씬 트리 없이도 동작합니다. 저장소에는 헤드리스
  GDScript 테스트, 툴체인용 Python 테스트, 스크린샷을 캡처하는 창 모드 visual tour, macOS +
  Windows 빌드를 내보내는 CI가 포함되어 있습니다.

## 빠른 시작

요구 사항: [Godot 4.7.2](https://godotengine.org/download)(표준 빌드)와 Python 도구용
[uv](https://docs.astral.sh/uv/).

### 템플릿으로 사용하기

```bash
# 1. 새 작품 폴더 생성 (demo/를 game/으로 복사)
./scripts/new_title.sh

# 2. game/title.tres 수정 후 게임 데이터 빌드
uv run --project tools vnkit build-kirikiri <src|--xp3 game.xp3> --out game/data

# 3. 작품 실행
godot --path . --import
godot --path .
```

킷의 기본값(`VNConfig.data_root`, `asset_root`, `plugins_script`, 어댑터의 `--res-prefix`,
`VN` 오토로드의 기본 설정 경로)은 이미 포팅한 작품이 들어갈 `res://game/...`을 가정합니다.
전체 흐름은 [작품 포팅하기](#작품-포팅하기)와 [docs/PORTING_GUIDE.md](docs/PORTING_GUIDE.md)를
참고하세요.

### 번들 데모 실행하기

```bash
# 1. 데모 작품 실행 (res://demo/title.tres)
godot --path . --import
godot --path .

# 2. 테스트 스위트 실행
godot --headless --path . --script res://tests/run_tests.gd
uv sync --project tools
uv run --project tools pytest
uv run --project tools python tools/build_demo.py --check

# 3. (선택) 스크린샷 캡처 — --headless가 아닌 디스플레이 필요
godot --path . --script res://tests/visual_tour.gd
```

게임 내 조작: 클릭 / `Enter` / `Space`로 진행(첫 입력은 타자기 효과 완성), `A` 오토 모드,
`S` 또는 `Ctrl` 누른 채 스킵(읽은 내용 인식), `PageUp` / 마우스 휠 위로 백로그,
`Esc` / 오른쪽 클릭 메뉴, 디버그 빌드에서 `F1` 디버그 오버레이.

## 동작 방식

```
original data ──(adapter: XP3/KAG → IR)──▶ scripts/*.vns + text/*.json + manifest.json
                                                   │
┌────────────── VN Core (no UI, no scene tree required) ──────────────┐
│ VNRuntime · VNFlow · VNText · VNLocalization · VNSaveService        │
│ VNProfile · VNSettings · VNAssetResolver · VNAudioDirector · VNRNG  │
└───────────────┬─────────────────────────────────────▲───────────────┘
      events on VNEventBus                            │ intents / flow calls
                ▼                                     │
┌────────────── UI layer (title-owned, replaceable) ─────────────────┐
│ VNAppRoot · VNRegistry overrides · VNScreenBase contracts          │
│ default screens/components · VNTheme · demo/ui/* · demo/gameplay/* │
└────────────────────────────────────────────────────────────────────┘
```

- **Core** (`addons/vnkit/core/`): `VNRuntime`이 IR을 실행하고 `VNFlow`가 타이틀 ↔ 게임 ↔
  갤러리 흐름을 담당합니다. 서비스는 텍스트, 로케일 테이블, 세이브, 프로필/설정, 에셋, 오디오를
  다룹니다. `VN` 오토로드(`vn_game.gd`)는 설정된 `VNConfig`(여기서는 `res://demo/title.tres`,
  포팅한 작품은 `res://game/title.tres`)로 `VNContext`를 부팅하고 플러그인을 등록하며 런타임을
  진행시키기만 합니다.
- **Contracts** (`addons/vnkit/contracts/`): `VNRegistry`(오버라이드 해석), `VNScreenBase`,
  `VNTitleScreen`, `VNAdvScreen`, `VNGalleryScreen`, `VNUiIds`.
- **Default UI** (`addons/vnkit/ui_default/`): 테마, `VNTextLabel`(루비), 스테이지, 텍스트박스,
  선택지, 백로그, 세이브/로드, 설정, 일시정지 메뉴, 확인 대화상자, 별밭, 세 화면, 앱 루트.
- **Devtools** (`addons/vnkit/devtools/`): F1 디버그 오버레이와 골든 테스트용 이벤트 트레이스
  레코더.
- **Adapters** (`tools/vnkit/`): KiriKiri/KAG 서브셋 컴파일러, XP3 리더/라이터, 텍스트 테이블
  CSV 워크벤치, `vnkit` CLI.
- **Demo** (`demo/`): 번들 데모 작품 — 설정(`title.tres`), 생성된 데이터(`demo/data/`),
  생성된 에셋(`demo/assets/`), UI 오버라이드(`demo/ui/`), 플러그인(`demo/gameplay/`).

### 저장소 구조

```
addons/vnkit/
  core/            VNRuntime, VNFlow, VNText, VNLocalization, VNSaveService, …
  contracts/       VNRegistry, VNScreenBase, VNTitleScreen, VNAdvScreen, VNGalleryScreen
  ui_default/      theme, components, screens, app root
  devtools/        VNDebugOverlay, VNTraceRecorder
demo/              bundled demo title: title.tres, main.tscn, data/, assets/, ui/, gameplay/
tests/             GDScript test suite, golden trace, visual tour
tools/             Python package `vnkit`, CLI, demo source, art/audio generators, tests
docs/              DESIGN.md, PORTING_GUIDE.md, IR_SPEC.md, ADAPTERS.md, UI_CONTRACTS.md, images/
.github/workflows/ CI: tests on Linux/macOS/Windows, Python tests, macOS+Windows exports
```

번들 데모는 별도의 `demo/` 폴더에 있으므로 참고 자료로 남겨두거나 삭제해도 됩니다.
포팅한 작품은 `game/`에 들어갑니다.

## 작품 포팅하기

1. 작품 폴더 생성: `./scripts/new_title.sh`가 `demo/`를 `game/`으로 복사하고 복사된 파일과
   `project.godot`의 `res://demo/`를 `res://game/`으로 바꿉니다. `game/title.tres`(메타데이터,
   로케일, 캐릭터, UI 오버라이드, 플러그인 스크립트)를 수정합니다.
2. 원본 데이터 컴파일:
   `uv run --project tools vnkit build-kirikiri <src|--xp3 game.xp3> --out game/data`.
   KiriKiri가 아닌 엔진은 같은 산출물을 내는 어댑터를 구현합니다
   ([docs/ADAPTERS.md](docs/ADAPTERS.md)).
3. CSV 워크벤치로 번역:
   `vnkit text export-csv` → `ko`/`en`/… 및 `__ui.*` 행 번역 →
   `vnkit text import-csv`(또는 `build-kirikiri`에 `--translations` 전달).
4. UI 코드를 쓰기 전에 기본 스켈레톤으로 플레이하며 IR, 텍스트, 매니페스트, 세이브를 검증합니다.
5. `ui_overrides`로 작품에 필요한 것만 교체합니다. 테마, 컴포넌트, 화면을 대상으로 하며
   참고용 예시는 데모의 `demo/ui/title_screen.gd`, `textbox_view.gd`입니다(스캐폴드 스크립트가
   `game/ui/`로 복사합니다).
6. 작품 전용 게임플레이는 `plugin` 명령 뒤에 두고 `game/gameplay/`에 구현합니다
   (예시: `demo/gameplay/star_brew.gd`).
7. 테스트와 내보내기를 수행하고 [docs/PORTING_GUIDE.md](docs/PORTING_GUIDE.md)의 릴리스 체크리스트를
   확인합니다.

## 번들 데모 (레퍼런스 구현)

번들 데모 **星降るアトリエ (Atelier of Falling Stars)** 는 목업이 아닙니다. 실제 작품과 같은
포팅 흐름을 따릅니다. KiriKiri/KAG 소스를 XP3 아카이브로 묶고 Python 어댑터로 IR로 컴파일한 뒤,
템플릿으로 받는 것과 동일한 런타임과 기본 UI로 플레이됩니다. 일본어, 한국어, 영어 텍스트,
루비, 보이스, 선택지, 자동 세이브, Mode B 미니게임, CG 엔딩, UI 오버라이드 두 개를 포함합니다.
작품을 포팅할 때 참고 자료로 쓸 수 있고, 더 이상 필요 없으면 삭제해도 됩니다.

| 대사 | 세이브 / 로드 |
| --- | --- |
| ![대사](docs/images/adv_dialogue.png) | ![세이브 슬롯](docs/images/save_load.png) |

타이틀, 루비, 선택지, 미니게임, CG 엔딩, 설정, 갤러리, 백로그, 한국어 대사 등 더 많은
스크린샷은 [`docs/images/`](docs/images/)에 있습니다.

## 문서

| 문서 | 내용 |
| --- | --- |
| [docs/PORTING_GUIDE.md](docs/PORTING_GUIDE.md) | 단계별 포팅 워크플로, 플랫폼 참고, 릴리스 체크리스트 |
| [docs/DESIGN.md](docs/DESIGN.md) | 아키텍처, 설계 결정, 한계, 향후 작업 |
| [docs/IR_SPEC.md](docs/IR_SPEC.md) | IR v1 opcode, 조건 언어, 텍스트 마크업, 세이브 상태 스키마 |
| [docs/ADAPTERS.md](docs/ADAPTERS.md) | KAG 서브셋, XP3 포맷 지원, 매니페스트 키, 번역 워크벤치, 어댑터 추가 |
| [docs/UI_CONTRACTS.md](docs/UI_CONTRACTS.md) | 논리 UI ID, 화면/컴포넌트 계약, 루비 렌더링, 테마, 플러그인 UI |
| [docs/VERIFICATION.md](docs/VERIFICATION.md) | 현재 리비전의 테스트/내보내기/스크린샷 검증 로그 |
| [CHANGELOG.md](CHANGELOG.md) | 릴리스 이력 |

## 검증

아래 내용은 깨끗한 체크아웃에서 재현 가능합니다. 전체 로그는
[docs/VERIFICATION.md](docs/VERIFICATION.md)를 참고하세요.

- `godot --headless --path . --script res://tests/run_tests.gd` → **116 tests, 116 passed**
  (코어, 오디오, UI 컴포넌트, 골든 트레이스를 포함한 데모 엔드투엔드)
- `uv run --project tools pytest` → **76 passed** (XP3, 텍스트 테이블, KAG 컴파일러,
  IR/조건 파리티, CLI, 데모 최신성 및 번역 커버리지)
- `uv run --project tools python tools/build_demo.py --check` → `demo/data`가 데모 소스와
  최신 상태임
- 내보내기: macOS 유니버설 `.zip`(x86_64 + arm64, ad-hoc 서명)과 Windows x64 `.exe`.
  내보낸 macOS 앱이 헤드리스로 실행되고 정상 종료됨
- `tests/visual_tour.gd`가 실제 창 모드 게임에서 `docs/images/`의 모든 스크린샷을 캡처

## 한계와 로드맵

- 번들 어댑터는 암호화되지 않은 XP3 아카이브의 KiriKiri/KAG(엄격하고 문서화된 서브셋)를
  대상으로 합니다. 암호화 아카이브, 다른 엔진(System4, BGI, NScripter 등), 독자 이미지/오디오
  포맷은 어댑터 측 추출기가 필요합니다.
- 가로쓰기만 지원합니다. 세로쓰기와 완전한 금칙 처리는 향후 작업입니다.
- 폰트는 OS `SystemFont` 체인에서 해석합니다(폰트 파일 미번들). 픽셀 단위로 동일한 타이포그래피가
  필요하면 라이선스가 있는 폰트를 `game/assets/fonts/`(또는 `demo/assets/fonts/`)에 넣으세요.
- macOS 빌드는 기본적으로 ad-hoc 서명됩니다. 저장소 밖으로 배포하려면 `export_presets.cfg`에
  Developer ID와 공증을 설정하세요.

## 크레딧 및 라이선스

MIT — [LICENSE](LICENSE) 참고. 데모 일러스트는 이 저장소를 위해 AI 이미지 모델로 생성했고,
데모 음악, 효과음, 보이스는 `tools/demo_art/gen_audio.py`로 합성했습니다(macOS `say` 음성
"Kyoko"). [Godot Engine](https://godotengine.org) 4.7.2로 제작했습니다.
