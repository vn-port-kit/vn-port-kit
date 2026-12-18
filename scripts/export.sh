#!/usr/bin/env bash
# Exports standalone macOS and/or Windows builds from export_presets.cfg.
# On macOS hosts, automatically smoke-tests the exported macOS app in isolation.
set -euo pipefail
cd "$(dirname "$0")/.."

targets="${PORT_TARGETS:-macos windows}"
mkdir -p build
stage="$(mktemp -d "build/.export.XXXXXXXX")"
check_dir=""
trap 'rm -rf "$stage" ${check_dir:+"$check_dir"}' EXIT

resolve_export_path() {
  python3 - "$1" <<'PY'
import sys
from pathlib import Path

preset_target = {"macos": "macOS", "windows": "Windows Desktop"}[sys.argv[1]]
defaults = {"macos": "build/macos/VNPortKit.zip", "windows": "build/windows/VNPortKit.exe"}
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

python3 scripts/check_godot.py import godot --headless --path . --import
declare -a final_paths=()
for target in $targets; do
  case "$target" in
    macos) preset="macOS" ;;
    windows) preset="Windows Desktop" ;;
    *) echo "Unsupported target: $target" >&2; exit 1 ;;
  esac
  final_path="$(resolve_export_path "$target")"
  file="$(basename "$final_path")"
  final_paths+=("$target|$file|$final_path")
  mkdir -p "$stage/$target"
  out="$stage/$target/$file"
  python3 scripts/check_godot.py export godot --headless --path . --export-release "$preset" "$out"
  test -s "$out"
  if [[ "$target" == macos && "$(uname -s)" == Darwin ]]; then
    check_dir="$(mktemp -d)"
    unzip -q "$out" -d "$check_dir"
    checker="$PWD/scripts/check_godot.py"
    (cd "$check_dir" && python3 "$checker" smoke "$check_dir/"*.app/Contents/MacOS/* --headless -- --smoke)
  fi
done

for entry in "${final_paths[@]}"; do
  IFS='|' read -r target file final_path <<< "$entry"
  mkdir -p "$(dirname "$final_path")"
  mv "$stage/$target/$file" "$final_path"
  echo "Exported $final_path"
done
