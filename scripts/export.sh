#!/usr/bin/env bash
# Exports standalone macOS and/or Windows builds from export_presets.cfg.
# Exports macOS directly to an uncompressed `.app` bundle by default (avoiding
# zip/Archive Utility filename normalization issues); `.zip` remains supported
# via `export_path="build/macos/Title.zip"` or `PORT_MACOS_FORMAT=zip`.
# On macOS hosts, checks ASCII bundle/executable/.pck names, verifies
# `codesign --verify --deep --strict`, and smoke-tests the app in isolation.
set -euo pipefail
cd "$(dirname "$0")/.."

targets="${PORT_TARGETS:-macos windows}"
MACOS_FORMAT="${PORT_MACOS_FORMAT:-}"
case "$MACOS_FORMAT" in
  ""|app|zip) ;;
  *) echo "error: unsupported PORT_MACOS_FORMAT: $MACOS_FORMAT (expected 'app' or 'zip')" >&2; exit 2 ;;
esac
STRICT_EXPORT="${PORT_STRICT_EXPORT:-0}"
EXPECTED_GODOT="${VN_GODOT_VERSION:-4.7.2}"
GODOT_VERSION="$(godot --version 2>/dev/null || true)"
case "$GODOT_VERSION" in
  "$EXPECTED_GODOT"|"$EXPECTED_GODOT".*) ;;
  *) echo "error: expected Godot ${EXPECTED_GODOT}, found: ${GODOT_VERSION:-not found}" >&2; exit 1 ;;
esac

mkdir -p build
stage="$(mktemp -d "build/.export.XXXXXXXX")"
check_dir=""
trap 'rm -rf "$stage" ${check_dir:+"$check_dir"}' EXIT

resolve_export_path() {
  python3 - "$1" <<'PY'
import sys
from pathlib import Path

preset_target = {"macos": "macOS", "windows": "Windows Desktop"}[sys.argv[1]]
defaults = {"macos": "build/macos/VNPortKit.app", "windows": "build/windows/VNPortKit.exe"}
presets = Path("export_presets.cfg")
if presets.is_file():
    section = name = path = ""
    for raw in presets.read_text(encoding="utf-8", errors="replace").splitlines():
        line = raw.strip()
        if line.startswith("[") and line.endswith("]"):
            if section.startswith("[preset.") and not section.endswith(".options]") and name == preset_target and path:
                print(path)
                sys.exit(0)
            section, name, path = line, "", ""
            continue
        if not (section.startswith("[preset.") and not section.endswith(".options]")):
            continue
        k, sep, v = line.partition("=")
        if not sep:
            continue
        k, v = k.strip(), v.strip().strip('"')
        if k == "name":
            name = v
        elif k == "export_path":
            path = v
    if section.startswith("[preset.") and not section.endswith(".options]") and name == preset_target and path:
        print(path)
        sys.exit(0)
print(defaults[sys.argv[1]])
PY
}

check_macos_bundle_names() {
  python3 - "$1" "$2" "$STRICT_EXPORT" <<'PY'
import plistlib
import sys
from pathlib import Path

app_path = Path(sys.argv[1])
export_file = sys.argv[2]
strict = sys.argv[3] == "1"

issues: list[str] = []
if not export_file.isascii():
    issues.append(f"macOS export filename {export_file!r} contains non-ASCII characters (risks APFS NFD/NFC codesign seal failures)")
if not app_path.name.isascii():
    issues.append(f"macOS app bundle name {app_path.name!r} contains non-ASCII characters (keep project.godot config/name and export_path ASCII; localize window titles at runtime via get_window().title)")

plist_path = app_path / "Contents" / "Info.plist"
exe_name = ""
if plist_path.is_file():
    try:
        info = plistlib.loads(plist_path.read_bytes())
        exe_name = str(info.get("CFBundleExecutable", ""))
        bundle_id = str(info.get("CFBundleIdentifier", ""))
        if exe_name and not exe_name.isascii():
            issues.append(f"CFBundleExecutable {exe_name!r} contains non-ASCII characters (set ASCII config/name in project.godot)")
        if bundle_id and not bundle_id.isascii():
            issues.append(f"CFBundleIdentifier {bundle_id!r} contains non-ASCII characters")
    except Exception as exc:
        issues.append(f"failed to parse Info.plist: {exc}")

resources_dir = app_path / "Contents" / "Resources"
if resources_dir.is_dir():
    for pck in sorted(resources_dir.glob("*.pck")):
        if not pck.name.isascii():
            issues.append(f"macOS resource pack {pck.name!r} contains non-ASCII characters (set ASCII config/name in project.godot)")

for msg in issues:
    prefix = "error" if strict else "warning"
    print(f"{prefix}: {msg}", file=sys.stderr)

if issues and strict:
    sys.exit(1)

if exe_name:
    exe_path = app_path / "Contents" / "MacOS" / exe_name
    if exe_path.is_file():
        print(exe_path)
        sys.exit(0)

macos_dir = app_path / "Contents" / "MacOS"
if macos_dir.is_dir():
    for candidate in sorted(macos_dir.iterdir()):
        if candidate.is_file():
            print(candidate)
            sys.exit(0)

print(f"error: could not locate executable inside {app_path}", file=sys.stderr)
sys.exit(1)
PY
}

python3 scripts/check_godot.py import godot --headless --path . --import
declare -a final_paths=()
for target in $targets; do
  case "$target" in
    macos) preset="macOS" ;;
    windows) preset="Windows Desktop" ;;
    *) echo "Unsupported target: $target" >&2; exit 1 ;;
  esac
  final_path="$(resolve_export_path "$target")"
  if [[ "$target" == macos && "$MACOS_FORMAT" == "app" && "$final_path" == *.zip ]]; then
    final_path="${final_path%.zip}.app"
  elif [[ "$target" == macos && "$MACOS_FORMAT" == "zip" && "$final_path" == *.app ]]; then
    final_path="${final_path%.app}.zip"
  fi
  file="$(basename "$final_path")"
  final_paths+=("$target|$file|$final_path")
  mkdir -p "$stage/$target"
  out="$stage/$target/$file"
  python3 scripts/check_godot.py export godot --headless --path . --export-release "$preset" "$out"
  if [[ "$target" == macos && "$out" == *.app ]]; then
    test -d "$out"
  else
    test -s "$out"
  fi
  if [[ "$target" == macos && "$(uname -s)" == Darwin ]]; then
    if [[ -n "$check_dir" ]]; then
      rm -rf "$check_dir"
    fi
    check_dir="$(mktemp -d)"
    if [[ "$out" == *.app ]]; then
      ditto "$out" "$check_dir/$file"
      app_bundle="$check_dir/$file"
    else
      unzip -q "$out" -d "$check_dir"
      app_bundle="$(find "$check_dir" -maxdepth 1 -name '*.app' -print | head -n 1)"
    fi
    if [[ -z "$app_bundle" || ! -d "$app_bundle" ]]; then
      echo "error: exported macOS .app bundle not found in $check_dir" >&2
      exit 1
    fi
    app_exe="$(check_macos_bundle_names "$app_bundle" "$file")"
    if ! codesign --verify --deep --strict "$app_bundle"; then
      echo "error: codesign verification failed for $(basename "$app_bundle")." >&2
      echo "hint: keep project.godot config/name and macOS export_path ASCII (localize via get_window().title), or re-sign with 'codesign --force --deep --sign - <app>' if a non-ASCII bundle name is unavoidable." >&2
      exit 1
    fi
    echo "Verified codesign: $(basename "$app_bundle")"
    checker="$PWD/scripts/check_godot.py"
    (cd "$check_dir" && python3 "$checker" smoke "$app_exe" --headless -- --smoke)
  fi
done

for entry in "${final_paths[@]}"; do
  IFS='|' read -r target file final_path <<< "$entry"
  final_dir="$(dirname "$final_path")"
  mkdir -p "$final_dir"
  if [[ "$target" == macos ]]; then
    if [[ "$final_path" == *.app ]]; then
      stale_alt="${final_path%.app}.zip"
    elif [[ "$final_path" == *.zip ]]; then
      stale_alt="${final_path%.zip}.app"
    else
      stale_alt=""
    fi
    if [[ -n "$stale_alt" && -e "$stale_alt" && ! -e "$stage/$target/$(basename "$stale_alt")" ]]; then
      rm -rf "$stale_alt"
    fi
  elif [[ "$target" == windows ]]; then
    stem="${final_path%.*}"
    for sidecar in "${stem}.pck" "${stem}.console.exe"; do
      if [[ -e "$sidecar" && ! -e "$stage/$target/$(basename "$sidecar")" ]]; then
        rm -f "$sidecar"
      fi
    done
  fi
  shopt -s nullglob
  for artifact in "$stage/$target"/*; do
    dest="$final_dir/$(basename "$artifact")"
    rm -rf "$dest"
    mv "$artifact" "$dest"
    echo "Exported $dest"
  done
  shopt -u nullglob
done
