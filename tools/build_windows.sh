#!/usr/bin/env bash
# Builds a Windows release to builds/windows/ProjectM2.exe (one .exe with the
# game data embedded). Needs the Godot 4.7 export templates: in the editor,
# Editor > Manage Export Templates > Download and Install.
# Uses $GODOT if set, else `godot` on PATH. Pass --debug for a debug build.
set -eu
cd "$(dirname "$0")/.."
GODOT_BIN="${GODOT:-godot}"
MODE="--export-release"
if [ "${1:-}" = "--debug" ]; then
  MODE="--export-debug"
fi
mkdir -p builds/windows
"$GODOT_BIN" --headless "$MODE" "Windows Desktop" builds/windows/ProjectM2.exe
echo "Built builds/windows/ProjectM2.exe"
