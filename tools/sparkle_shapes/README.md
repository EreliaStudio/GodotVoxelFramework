# Sparkle voxel shape fixtures

These JSON files (`cube.json`, `slab.json`, `slope.json`, `stair.json`) are copied from
`Sparkle/tests/resources/voxel/shapes/` and are used by `tools/make_starter_pack.gd` to build
the default `slab`, `slope` and `stairs` shapes of the starter pack.

They define the canonical geometry of the half-height slab, the wedge slope and the two-step
staircase, and document Sparkle's orientation convention (horizontal 90° turns around Y plus
an optional vertical flip preserving UVs), which the C++ `VoxelRegistry` and `VoxelWorld`
implement for oriented voxel placement.
