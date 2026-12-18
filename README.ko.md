# VN Port Kit

[English](README.md) | [한국어](README.ko.md)

[![CI](../../actions/workflows/ci.yml/badge.svg)](../../actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![Godot 4.7.2](https://img.shields.io/badge/Godot-4.7.2-478cbf.svg)](https://godotengine.org)
[![Python 3.11+](https://img.shields.io/badge/python-3.11%2B-3776ab.svg)](tools/pyproject.toml)

**원본 게임을 [original/](original/README.md)에 넣고 AI에게 포팅을 요청하세요.**
사용자가 코드를 수정하거나 빌드 명령을 실행할 필요가 없습니다. 원하는 운영체제와 언어가 있다면 함께 알려주세요.

AI가 원본을 조사하고 작품별 변환기와 게임 로직을 작성합니다. 대사 중심 게임은 기본 VN 엔진(A) 또는 미니게임을 포함한 엔진(B)으로 실행합니다. 시뮬레이션이나 액션 게임은 공통 서비스를 사용하는 독립 장면(C) 또는 자체 런타임을 갖춘 Godot 장면(D)으로 구현할 수 있습니다.

AI는 원본에서 기록한 결과와 포팅 결과를 비교하고, 실패 원인을 수정한 뒤 다시 검사합니다. 실제 지원 범위는 원본 형식과 확보한 검증 자료에 따라 달라집니다. 모든 게임을 자동으로 해석하는 변환기는 포함되어 있지 않습니다.

AI는 원본 데이터를 일괄 분석해 스토리·규칙·에셋은 물론 특이한 메뉴 구성과 타이틀 등 작품 고유의 개성을 임의로 훼손하지 않고 포팅하며, 실제 GPU 렌더링 캡처로 화면을 검증합니다. 최종 검수에서는 GPU 캡처 검수(`VERIFIED_EXPORT`), 선택적 원본 비교(`VERIFIED_DIRECT`), 자동 검사, 동일 유형 대표 검증을 구분합니다. 완성된 게임은 원본 실행 파일이나 Wine 없이 독립적으로 실행되어야 합니다.

[에이전트 작업 규칙](AGENTS.md) · [모드 선택과 검증 절차](docs/AGENT_WORKFLOW.md)

## 구성

- **A/B 모드의 공통 IR.** 원본 스크립트를 `.vns` JSON(플로우, 대사, 스테이지,
  오디오, 타이머, 챕터, 플러그인 훅의 26개 opcode)으로 변환합니다. 런타임은 IR만 실행하고,
  원본 엔진을 아는 코드는 작품별 변환 스크립트에만 존재합니다. [docs/IR_SPEC.md](docs/IR_SPEC.md),
  [docs/ADAPTERS.md](docs/ADAPTERS.md) 참고.
- **UI 프레임워크가 아닌 UI 스켈레톤.** 모든 화면과 컴포넌트는 논리 ID(`screen:title`,
  `component:textbox` 등)로 주소가 지정되고, 작품별로 `.tscn` 또는 `.gd`로 오버라이드합니다.
  [docs/UI_CONTRACTS.md](docs/UI_CONTRACTS.md) 참고.
- **처음부터 끝까지 유니코드.** 텍스트는 UTF-8/유니코드이고 CP932/Shift-JIS 등은 변환 경계에서만
  디코딩합니다. 에셋은 ASCII 매니페스트 키로 주소가 지정되어 macOS NFC/NFD나 Windows 코드 페이지
  문제가 없습니다.
- **실제로 렌더링되는 루비(후리가나).** Godot 4.7의 `RichTextLabel`에는 루비 태그가 없어
  `VNTextLabel` + `VNRubyEffect`(순수 GDScript)를 제공합니다. 줄바꿈과 타자기 효과에서도 동작합니다.
- **즉시 복원되는 세이브.** 스크립트 커서, 호출 스택, 플래그, RNG 상태, 스테이지, 오디오,
  백로그, 대기 중인 입력을 저장하고 로드 시 스크립트를 재생하지 않고 동기화합니다. 자동 세이브,
  수동 슬롯 12개, PNG 썸네일, 스키마 필드, 손상 슬롯 격리를 지원합니다. 세이브는 instruction
  index 기반이므로 스크립트를 수정하면 기존 세이브가 깨질 수 있습니다(`AGENTS.md` 참고).
- **런타임과 싸우지 않는 Mode B.** 미니게임/메뉴가 많은 작품은 일반 Godot 씬으로 두고
  `plugin` 명령으로 런타임과 연결합니다.
- **에이전트용 계약 도구.** `vnkit audit`이 설정, IR, 텍스트 표, 매니페스트, 에셋, 화자,
  UI 오버라이드, 플러그인 등록을 교차 검증합니다. `validate-ir`, CSV 번역 워크벤치,
  XP3 아카이브 도구도 포함합니다. `scripts/verify.sh`가 단일 완료 조건 명령입니다.

## 에이전트용 실행 예시

요구 사항: [Godot 4.7.2](https://godotengine.org/download)(표준 빌드)와 Python 도구용
[uv](https://docs.astral.sh/uv/).

저장소에는 바로 실행 가능한 최소 `game/` 스켈레톤(대사 한 줄, 에셋 없음)이 들어 있어
프로젝트가 바로 부팅되고 audit도 통과합니다. 실제 포팅은 [AGENTS.md](AGENTS.md)를 따라
`game/`을 교체하세요.

```bash
# 1. 스타터 스켈레톤 검증 (import, 스모크 플레이, 테스트, audit)
./scripts/verify.sh

# 2. 스타터 실행
godot --path .

# 3. 포팅 중 계약 검사
uv run --project tools vnkit audit --root . --config res://game/title.tres

# 4. macOS + Windows 익스포트
./scripts/export.sh
```

게임 내 조작: 클릭 / `Enter` / `Space` 진행(첫 입력은 타자기 완성), `A` 오토, `S` 또는 `Ctrl`
누르고 스킵(읽은 대사 인식), `PageUp` / 휠 업 백로그, `Esc` / 우클릭 메뉴, 디버그 빌드에서 `F1`
디버그 오버레이.

## VN 모드 구조

```
원본 데이터 ──(에이전트가 작성한 작품별 변환 스크립트)──▶ scripts/*.vns
                                                          text/<locale>.json
                                                          manifest.json
                                                    │
┌────────────── VN Core (UI/씬 트리 비의존) ──────────────────────────┐
│ VNRuntime · VNFlow · VNText · VNLocalization · VNSaveService        │
│ VNProfile · VNSettings · VNAssetResolver · VNAudioDirector · VNRNG  │
└───────────────┬─────────────────────────────────────▲───────────────┘
      VNEventBus 이벤트                              │ intent / flow 호출
                ▼                                     │
┌────────────── UI 레이어 (작품 소유, 교체 가능) ────────────────────┐
│ VNAppRoot · VNRegistry 오버라이드 · VNScreenBase 계약               │
│ 기본 화면/컴포넌트 · VNTheme · game/ui/* · game/gameplay/*          │
└────────────────────────────────────────────────────────────────────┘
```

### 저장소 레이아웃

```
AGENTS.md            AI 진입 계약: 규칙, 작업 순서, 결정 기준, 완료 조건
original/            사용자가 제공하는 원본 작품 파일 (git/Godot 무시 입력)
game/                포팅 작품(스켈레톤): title.tres, main.tscn, data/, assets/, gameplay/, ui/
addons/vnkit/
  core/              VNRuntime, VNFlow, VNText, VNLocalization, VNSaveService, …
  contracts/         VNRegistry, VNScreenBase, VNTitleScreen, VNAdvScreen, VNGalleryScreen, VNUiIds
  ui_default/        테마, 컴포넌트, 화면, 앱 루트
  devtools/          VNDebugOverlay, VNTraceRecorder
tools/
  vnkit/             audit, ir, imagediff, texttable, xp3, cli
  tests/             계약 도구 Python 테스트
examples/            최소 Mode A/B 변환기·플러그인·UI 오버라이드 레퍼런스 (익스포트 제외)
tests/               헤드리스 GDScript 테스트 (런타임, UI 계약)
docs/                DESIGN.md, PORTING_GUIDE.md, IR_SPEC.md, ADAPTERS.md, UI_CONTRACTS.md
scripts/             verify.sh, capture.sh, export.sh
.github/workflows/   CI: Linux/macOS/Windows GDScript 테스트, Python 테스트 + audit, 익스포트
```

## 문서

| 문서 | 내용 |
| --- | --- |
| [AGENTS.md](AGENTS.md) | AI 에이전트 진입 계약: 규칙, 작업 순서, 데이터 계약, 완료 조건, 보고 형식 |
| [docs/PORTING_GUIDE.md](docs/PORTING_GUIDE.md) | 상세 포팅 절차, 설정 레퍼런스, 플랫폼 노트, 릴리스 체크리스트 |
| [docs/DESIGN.md](docs/DESIGN.md) | 아키텍처, 설계 결정, 한계와 향후 작업 |
| [docs/IR_SPEC.md](docs/IR_SPEC.md) | IR v1 opcode, 조건 언어, 텍스트 마크업, 세이브 스키마 |
| [docs/ADAPTERS.md](docs/ADAPTERS.md) | 데이터 계약, 매니페스트 키, 작품별 변환기 가이드, KiriKiri 노트, 번역 워크벤치 |
| [docs/UI_CONTRACTS.md](docs/UI_CONTRACTS.md) | 논리 UI ID, 화면/컴포넌트 계약, 루비 렌더링, 테마, 플러그인 UI |
| [docs/VERIFICATION.md](docs/VERIFICATION.md) | 현재 리비전 테스트/익스포트 증빙 로그 |
| [CHANGELOG.md](CHANGELOG.md) | 릴리스 이력 |

## 검증

로컬 환경에서 실행한 스타터와 합성 게임 검증 결과입니다. 자세한 내용은
[docs/VERIFICATION.md](docs/VERIFICATION.md) 참고.

- `godot --headless --path . -- --smoke` → **OK** (스타터 타이틀 자동 플레이)
- `godot --headless --path . --script res://tests/run_tests.gd` → **123 tests,
  123 passed** (코어, 오디오, UI 컴포넌트, 레지스트리/계약)
- `uv run --project tools pytest -q` → **116 passed** (IR/조건 파리티, XP3,
  PNG 검사/diff, 텍스트 표, CLI, audit, 포팅 워크플로우/증빙, 레퍼런스 변환기)
- `uv run --project tools vnkit audit --root . --config res://game/title.tres`
  → `audit ok`
- 익스포트: macOS universal `.zip`(x86_64 + arm64, ad-hoc 서명), Windows x64 `.exe`;
  익스포트된 macOS 앱을 `--smoke`로 헤드리스 실행 검증

## 한계와 로드맵

- 번들 엔진 어댑터 없음: 암호화 아카이브, 독자 이미지/오디오/스크립트 포맷은 작품별 변환기 책임.
- 원본 게임 파일은 사용자가 `original/`에 직접 넣어야 합니다. 킷은 원본 게임 데이터를 다운로드하거나 포함하지 않습니다.
- 가로쓰기만 지원; 세로쓰기와 완전한 kinsoku는 향후 작업.
- 폰트는 OS `SystemFont` 체인 사용(폰트 파일 미번들). 동일한 타이포그래피가 필요하면
  `game/assets/fonts/`에 라이선스 폰트를 넣고 테마를 오버라이드.
- 세이브가 instruction index 기반이라 릴리스 후 스크립트 수정 시 주의 필요.
- macOS 빌드는 기본 ad-hoc 서명; 배포용으로는 `export_presets.cfg`에 Developer ID/notarization 설정.

## 라이선스

MIT — [LICENSE](LICENSE). [Godot Engine](https://godotengine.org) 4.7.2 기반.
