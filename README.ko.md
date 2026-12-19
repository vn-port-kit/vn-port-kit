# VN Port Kit

[English](README.md) | [한국어](README.ko.md)

[![CI](../../actions/workflows/ci.yml/badge.svg)](../../actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![Godot 4.7.2](https://img.shields.io/badge/Godot-4.7.2-478cbf.svg)](https://godotengine.org)
[![Python 3.11+](https://img.shields.io/badge/python-3.11%2B-3776ab.svg)](tools/pyproject.toml)

**원본 게임을 [original/](original/README.md)에 넣고 AI에게 포팅을 요청하세요.**
원하는 운영체제와 번역 언어를 알려주시면 AI가 분석·변환·Godot 구현·검증·로컬 패키징까지 직접 처리합니다.

고정된 26개 opcode 가상머신이나 획일적인 기본 UI 틀에 모든 미연시를 억지로 끼워 맞추는 대신, **재사용 가치가 높은 얇은 Godot 4 핵심 부품(라이브러리)**과 **확실한 검증·GPU 캡처·독립 익스포트 하네스**만 제공합니다. 게임 구조·연출·UI·스크립트 실행기는 AI가 원본 작품(16:9/4:3, ADV, NVL, 레이어 합성 스탠딩, 연애·육성 시뮬, 하이브리드 RPG 등)에 맞춰 Godot 4로 자유롭게 구현합니다.

[에이전트 규칙](AGENTS.md) · [툴킷 레퍼런스](docs/TOOLKIT.md) · [설계 철학](docs/DESIGN.md)

## 표준 포팅 프롬프트

원본 게임 파일을 `original/`에 넣은 뒤, 아래 프롬프트에서 대괄호(`[...]`) 부분만 바꿔서 AI 에이전트에게 그대로 전달하세요.

```text
original/에 있는 게임을 AGENTS.md 규칙에 따라 Godot 4 독립 실행 게임으로 포팅해줘.

- 지원 언어: [일본어(원어), 한국어] (원어 유지 + 번역 포함 / 원어만 원하면 "원어만"으로 수정)
- 타깃 OS: [macOS, Windows]
- 기본 요구사항:
  1. 코딩 전에 원본 화면·옵션·단축키·명령어·엔딩/엑스트라 인벤토리를 정적 분석해서 game/PORT_NOTES.md에 체크리스트로 정리하고 진행해줘.
  2. 원본 UI 아트·레이아웃·옵션·단축키·세이브/로드·백로그를 런타임 동작까지 충실하게 재현해줘.
  3. UI 이미지에 박힌 텍스트 번역과 누락 UI 그래픽은 image-cli로 제작하되, NSFW/민감 이미지가 섞이지 않도록 로컬에서 크롭 검수 후 진행해줘.
  4. 레거시 디코더·번역 UI·주요 화면은 ./scripts/capture.sh 실제 GPU 캡처로 직접 육안 검수하고, ./scripts/verify.sh 및 ./scripts/export.sh(로컬 실행 가능한 OS 격리 스모크 포함)까지 완료해줘.
  5. 포팅 결과물·원본 파일은 절대 커밋/푸시하지 말고, 완료 보고 시 검증된 결과와 미검증 대상을 명확히 분리해서 알려줘.
```

## 구성

- **선택적 GDScript 핵심 부품 (`addons/vnkit/`):**
  - **루비(후리가나) 렌더링 (`VNTextLabel` + `VNRubyEffect`)**: Godot 4에 없는 루비를 줄바꿈·타자기 효과와 함께 순수 GDScript로 렌더링.
  - **중립 텍스트 마크업 (`VNText`)**: `[ruby]`, `[br]`, `[w=N]`, `[wc]`, `[b]`, `[i]`, `[color]`, `[size]`, `[name]`, `[var=k]` 변수 치환·이스케이프·타이핑 플랜.
  - **유니코드 다국어 (`VNLocalization`)**: `text/<locale>.json` 평면 테이블, 실시간 언어 전환, 폴백 체인, `__var.*` 기본값.
  - **원자적 세이브 & 영구 프로필 (`VNStorage`, `VNSaveStore`, `VNProfile`)**: `.tmp`→rename 원자 저장, 게임별 자유로운 상태 딕셔너리, 번호/이름 슬롯(자동·퀵세이브·대용량 슬롯), PNG 썸네일, 손상 슬롯 격리, 자유 설정, 기독 DB, 범용 해금(`cg`/`bgm`/`scene`/`ending`), 시스템 플래그(`sf.*`).
  - **미연시용 오디오 (`VNAudio`)**: `BGM`/`BGS`/`SE`/`Voice` 버스, 인트로 루프 포인트(`loop_offset`)를 지원하는 BGM/BGS 크로스페이드, SE 풀, 동시 발화·캐릭터별 음량 배율을 지원하는 멀티채널 보이스.
  - **CJK 폰트 체인 (`VNFonts`)** 및 **확정적 RNG (`VNRNG`)**.
- **비침투적 검증 · GPU 캡처 · 빌드 하네스 (`PortKit` + `scripts/`):**
  - `scripts/check_godot.py`: Godot `--headless`가 `SCRIPT ERROR:`를 내고도 exit 0으로 끝나는 문제를 차단.
  - `PortKit`: `--smoke` 실행 시 임시 `user://`로 저장을 격리하고 `game/main.tscn`의 `port_smoke(runner)`를 실행. `./scripts/capture.sh`로 실제 OpenGL3 GPU 스크린샷 PNG를 캡처.
  - `./scripts/export.sh`: macOS universal `.app` 번들과 Windows x64 `.exe` 독립 실행 파일을 빌드하고, macOS에서는 `codesign --verify --deep --strict` 서명 검증과 격리 스모크 테스트를 수행.
- **표준 라이브러리 기반 Python 보조 CLI (`tools/vnkit/`):**
  - `vnkit check` (프로젝트 구조, 중복 JSON 키, 다국어 누락·마크업 검사, 선택적 매니페스트 검증)
  - `vnkit text export-csv` / `import-csv` (번역용 CSV 워크벤치)
  - `vnkit inspect-image` / `compare-images` (PNG 무결성·픽셀 비교)
  - `vnkit extract-xp3` / `pack-xp3` (비암호화 표준 XP3 스트리밍 추출/패킹)

## 빠른 시작

요구 사항: [Godot 4.7.2](https://godotengine.org/download)(표준 빌드), [uv](https://docs.astral.sh/uv/).

```bash
# 1. 전체 검증 (import, 헤드리스 스모크, GDScript/Python 테스트, vnkit check)
./scripts/verify.sh

# 2. 포팅 중 빠른 타이틀 전용 검증
./scripts/verify.sh --port-only

# 3. 실제 GPU 렌더링 PNG 스크린샷 캡처
./scripts/capture.sh --out build/captures

# 4. 대화형 실행
godot --path .

# 5. macOS + Windows 독립 실행 파일 익스포트
./scripts/export.sh
```

## 저장소 구조

```
AGENTS.md            AI 진입 규칙: 원칙, 자율 설계 범위, 워크플로, 완료 기준
original/            사용자가 제공하는 원본 게임 파일 (git/Godot 무시 입력)
game/                포팅 대상 게임 (최소 실행 스타터 포함; 자유롭게 교체)
addons/vnkit/        선택적 GDScript 핵심 부품 + PortKit 스모크/캡처 오토로드
tools/
  vnkit/             check, texttable (CSV), markup, imagediff, xp3, cli
  tests/             Python 보조 도구 테스트
tests/               addons/vnkit/ 헤드리스 GDScript 단위 테스트
docs/                DESIGN.md, TOOLKIT.md, VERIFICATION.md
scripts/             verify.sh, capture.sh, export.sh, check_godot.py
.github/workflows/   CI: Linux/macOS/Windows GDScript 테스트, Python 테스트, 익스포트
```

## 라이선스

MIT — [LICENSE](LICENSE) 참고. [Godot Engine](https://godotengine.org) 4.7.2 기반.
