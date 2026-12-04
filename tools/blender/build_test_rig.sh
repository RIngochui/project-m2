#!/usr/bin/env bash
# Rebuilds tests/fixtures/test_rig.glb (+ .expected.json) from scratch in
# Blender and reimports it in Godot. Run after changing export_glb.py or
# make_test_rig.py, then run tools/run_tests.sh (tests/import_tests.gd).
# Uses $BLENDER (path to blender.exe) and $GODOT (else `godot` on PATH).
set -eu
cd "$(dirname "$0")/../.."
BLENDER_BIN="${BLENDER:-blender}"
GODOT_BIN="${GODOT:-godot}"
"$BLENDER_BIN" --background --factory-startup \
  --python tools/blender/make_test_rig.py \
  --python tools/blender/export_glb.py -- --out tests/fixtures/test_rig.glb
"$GODOT_BIN" --headless --import --path . >/dev/null 2>&1
echo "Rebuilt tests/fixtures/test_rig.glb; now run tools/run_tests.sh"
