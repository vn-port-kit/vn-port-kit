#!/usr/bin/env bash
# Stage new packages away from previous builds until all requested checks pass.
set -euo pipefail
cd "$(dirname "$0")/.."
dest=build
if [[ "${PORT_PREVIEW:-0}" == 1 ]]; then dest=build/preview; fi
targets="${PORT_TARGETS:-macos windows}"
mkdir -p "$dest"
stage="$(mktemp -d "$dest/.export.XXXXXXXX")"
trap 'rm -rf "$stage"' EXIT

resolve_export_path() {
  python3 - "$1" <<'PY'
import sys
from pathlib import Path

preset_target = {"macos": "macOS", "windows": "Windows Desktop"}[sys.argv[1]]
defaults = {"macos": "build/macos/VNPortKit.zip", "windows": "build/windows/VNPortKit.exe"}
presets = Path("export_presets.cfg")
if presets.is_file():
    section = ""
    name = ""
    path = ""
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

python3 scripts/check_godot.py import godot --headless --path . --import
declare -a final_paths=()
for target in $targets; do
  case "$target" in
    macos) preset=macOS ;;
    windows) preset="Windows Desktop" ;;
    *) echo "Unsupported target $target" >&2; exit 1 ;;
  esac
  configured_path="$(resolve_export_path "$target")"
  file="$(basename "$configured_path")"
  if [[ "$dest" == build/preview ]]; then
    final_path="build/preview/$target/$file"
  else
    final_path="$configured_path"
  fi
  final_paths+=("$target|$file|$final_path")
  mkdir -p "$stage/$target"
  out="$stage/$target/$file"
  python3 scripts/check_godot.py export godot --headless --path . --export-release "$preset" "$out"
  test -s "$out"
  if [[ "$target" == macos && "$(uname -s)" == Darwin ]]; then
    check_dir="$(mktemp -d)"
    trap 'rm -rf "$stage" "$check_dir"' EXIT
    unzip -q "$out" -d "$check_dir"
    args=(--smoke)
    if [[ "$dest" == build/preview && -n "${PORT_CASE:-}" ]]; then args+=("--case=$PORT_CASE"); fi
    checker="$PWD/scripts/check_godot.py"
    (cd "$check_dir" && python3 "$checker" smoke "$check_dir/"*.app/Contents/MacOS/* --headless -- "${args[@]}")
  fi
done
for entry in "${final_paths[@]}"; do
  IFS='|' read -r target file final_path <<< "$entry"
  mkdir -p "$(dirname "$final_path")"
  mv "$stage/$target/$file" "$final_path"
  echo "Exported $final_path"
done
