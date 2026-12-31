#!/usr/bin/env bash
# Full headless validation: build, import, contract tests, physics/studio integration tests, starter pack validation.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GODOT="${GODOT:-godot}"
LOG_DIR="${LOG_DIR:-/tmp/opencode}"
mkdir -p "$LOG_DIR"

if [[ ! -x "$GODOT" ]] && ! command -v "$GODOT" >/dev/null 2>&1; then
  echo "Godot binary not found. Set GODOT=/path/to/godot." >&2
  exit 2
fi

"$ROOT/scripts/build.sh"

echo "== Import project resources (first run may abort once: known Godot 4.8 headless quirk)"
if ! "$GODOT" --headless --path "$ROOT" --import > "$LOG_DIR/vf_import.log" 2>&1; then
  timeout 90 "$GODOT" --headless --path "$ROOT" --import > "$LOG_DIR/vf_import.log" 2>&1 || true
fi
grep -nE "SCRIPT ERROR|Parse Error" "$LOG_DIR/vf_import.log" && { echo "Import reported script errors." >&2; exit 1; } || true

echo "== Headless contract tests"
"$GODOT" --headless --path "$ROOT" -s tests/tests.gd > "$LOG_DIR/vf_tests.log" 2>&1 || {
  grep -nE "FAIL|SCRIPT ERROR|ERROR:" -A3 "$LOG_DIR/vf_tests.log" | head -60 >&2
  exit 1
}
grep -E "\[test\] (RESULT|PASS|FAIL)" "$LOG_DIR/vf_tests.log"

echo "== Occlusion mesher tests (exact clipping, orientations, inner shells, cross-volume)"
"$GODOT" --headless --path "$ROOT" -s tests/occlusion_test.gd > "$LOG_DIR/vf_occlusion.log" 2>&1 || {
  grep -nE "FAIL|SCRIPT ERROR|ERROR:" -A3 "$LOG_DIR/vf_occlusion.log" | head -40 >&2
  exit 1
}
grep -E "\[occ\] (RESULT|PASS|FAIL)" "$LOG_DIR/vf_occlusion.log"

echo "== Voxel vertical slice tests (materials, flipbook, collision, tags/raycast, lights)"
"$GODOT" --headless --path "$ROOT" -s tests/voxel_slice_test.gd > "$LOG_DIR/vf_voxel_slice.log" 2>&1 || {
  grep -nE "FAIL|SCRIPT ERROR|ERROR:" -A3 "$LOG_DIR/vf_voxel_slice.log" | head -60 >&2
  exit 1
}
grep -E "\[voxel\] (RESULT|PASS|FAIL)" "$LOG_DIR/vf_voxel_slice.log"

echo "== Multi-observer streaming / remote chunk source tests"
"$GODOT" --headless --path "$ROOT" -s tests/world_streaming_test.gd > "$LOG_DIR/vf_streaming.log" 2>&1 || {
  grep -nE "FAIL|SCRIPT ERROR|ERROR:" -A3 "$LOG_DIR/vf_streaming.log" | head -40 >&2
  exit 1
}
grep -E "\[stream\] (RESULT|PASS|FAIL)" "$LOG_DIR/vf_streaming.log"

echo "== Extensibility tests (custom content types, custom creator pages, schema page)"
"$GODOT" --headless --path "$ROOT" -s tests/extensibility_test.gd > "$LOG_DIR/vf_extensibility.log" 2>&1 || {
  grep -nE "FAIL|SCRIPT ERROR|ERROR:" -A3 "$LOG_DIR/vf_extensibility.log" | head -40 >&2
  exit 1
}
grep -E "\[ext\] (RESULT|PASS|FAIL)" "$LOG_DIR/vf_extensibility.log"

echo "== Shared foundation tests (models, prefab runtime, data-driven terrain)"
"$GODOT" --headless --path "$ROOT" -s tests/shared_foundation_test.gd > "$LOG_DIR/vf_shared.log" 2>&1 || {
  grep -nE "FAIL|SCRIPT ERROR|ERROR:" -A3 "$LOG_DIR/vf_shared.log" | head -40 >&2
  exit 1
}
grep -E "\[shared\] (RESULT|PASS|FAIL)" "$LOG_DIR/vf_shared.log"

echo "== Generic visual entity catalogue tests (entities, no effects, previews, Studio page)"
"$GODOT" --headless --path "$ROOT" -s tests/visual_test.gd > "$LOG_DIR/vf_visual.log" 2>&1 || {
  grep -nE "FAIL|SCRIPT ERROR|ERROR:" -A3 "$LOG_DIR/vf_visual.log" | head -50 >&2
  exit 1
}
grep -E "\[visual\] (RESULT|PASS|FAIL)" "$LOG_DIR/vf_visual.log"

echo "== Pass-based world generator tests (context, passes, prefab scatter, streaming)"
"$GODOT" --headless --path "$ROOT" -s tests/generator_test.gd > "$LOG_DIR/vf_generator.log" 2>&1 || {
  grep -nE "FAIL|SCRIPT ERROR|ERROR:" -A3 "$LOG_DIR/vf_generator.log" | head -40 >&2
  exit 1
}
grep -E "\[gen\] (RESULT|PASS|FAIL)" "$LOG_DIR/vf_generator.log"

echo "== Script runtime tests (VoxelScriptRunner + example server-side scripts/cutscene)"
"$GODOT" --headless --path "$ROOT" -s tests/script_test.gd > "$LOG_DIR/vf_script.log" 2>&1 || {
  grep -nE "FAIL|SCRIPT ERROR|ERROR:" -A3 "$LOG_DIR/vf_script.log" | head -60 >&2
  exit 1
}
grep -E "\[script\] (RESULT|PASS|FAIL)" "$LOG_DIR/vf_script.log"

echo "== Real ENet multiplayer tests (dedicated subprocess, listen host, 2 clients, streaming, edits)"
"$GODOT" --headless --path "$ROOT" -s tests/multiplayer_test.gd > "$LOG_DIR/vf_multiplayer.log" 2>&1 || {
  grep -nE "FAIL|SCRIPT ERROR|ERROR:" -A3 "$LOG_DIR/vf_multiplayer.log" | head -60 >&2
  exit 1
}
grep -E "\[mp\] (RESULT|PASS|FAIL)" "$LOG_DIR/vf_multiplayer.log"

echo "== Save/load tests (data-only slots, journal replay, solo save -> load -> menu)"
"$GODOT" --headless --path "$ROOT" -s tests/save_load_test.gd > "$LOG_DIR/vf_save_load.log" 2>&1 || {
  grep -nE "FAIL|SCRIPT ERROR|ERROR:" -A3 "$LOG_DIR/vf_save_load.log" | head -60 >&2
  exit 1
}
grep -E "\[save\] (RESULT|PASS|FAIL)" "$LOG_DIR/vf_save_load.log"

echo "== Walkability integration test (spawn room + physics course prefabs)"
"$GODOT" --headless --path "$ROOT" -s tests/walk_test.gd > "$LOG_DIR/vf_walk.log" 2>&1 || {
  grep -nE "FAIL|SCRIPT ERROR|ERROR:" -A3 "$LOG_DIR/vf_walk.log" | head -40 >&2
  exit 1
}
grep -E "\[walk\] (ok|RESULT|PASS|FAIL)" "$LOG_DIR/vf_walk.log" | tail -8

echo "== Voxel Studio integration test (open-files tabs, prefab save/load with markers)"
"$GODOT" --headless --path "$ROOT" -s tests/studio_test.gd > "$LOG_DIR/vf_studio.log" 2>&1 || {
  grep -nE "FAIL|SCRIPT ERROR|ERROR:" -A3 "$LOG_DIR/vf_studio.log" | head -40 >&2
  exit 1
}
grep -E "\[studio\] (RESULT|PASS|FAIL)" "$LOG_DIR/vf_studio.log" | tail -4

echo "== Starter pack validation"
"$GODOT" --headless --path "$ROOT" -s tools/validate.gd > "$LOG_DIR/vf_validate.log" 2>&1 || {
  cat "$LOG_DIR/vf_validate.log" >&2
  exit 1
}
sed -n '/^{/,$p' "$LOG_DIR/vf_validate.log"

echo "All checks passed."
