#!/usr/bin/env bash
# Configure (first run) and build the voxel_framework GDExtension.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="${BUILD_DIR:-$ROOT/build}"
BUILD_TYPE="${BUILD_TYPE:-Release}"
JOBS="${JOBS:-$(nproc 2>/dev/null || echo 4)}"

if [[ ! -f "$BUILD_DIR/CMakeCache.txt" ]]; then
  args=(-S "$ROOT" -B "$BUILD_DIR" -G Ninja -DCMAKE_BUILD_TYPE="$BUILD_TYPE")
  if [[ -n "${GODOT_CPP_PATH:-}" ]]; then
    args+=(-DGODOT_CPP_PATH="$GODOT_CPP_PATH")
  fi
  cmake "${args[@]}"
fi

cmake --build "$BUILD_DIR" -j"$JOBS"
echo "Built: $(ls "$ROOT"/addons/voxel_framework/bin/* 2>/dev/null || echo 'no library found')"
