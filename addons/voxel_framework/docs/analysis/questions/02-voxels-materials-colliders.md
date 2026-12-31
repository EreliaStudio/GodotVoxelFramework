# Voxels, materials, shapes, collisions, tags

## Q5 — Two shapes per voxel

**Question:** Confirm `render.shape` is required and `collision.shape` is optional; both are
`shape` assets handled by the same editor/geometry kernel, but collision shapes require no
slots, UVs or materials.

**Recommendation:** Yes; collision mode in the shape editor uses simplified convex
polygons/CSG without slots/UVs/materials.

**Answer:**

## Q6 — Import render shape into collision shape

**Question:** Should "Import from render shape" be an explicit **copy** (no runtime link) that
copies geometry into the collision shape, then the author simplifies it manually, with an
explicit re-import/replace possible?

**Recommendation:** Yes, copy only; visual edits never silently change physics.

**Answer:**

## Q7 — Collision shape primitives

**Question:** Should collision shapes contain only render-like polygons/CSG, or also dedicated
simplified boxes/convex primitives?

**Recommendation:** Same shape kernel plus box/convex helpers in the editor (easy
simplification and greedy merging).

**Answer:**

## Q8 — Material-owned textures

**Question:** Every voxel/slot/render piece references a material id; each material owns its
texture (PNG) or flipbook sheet — no global pack atlas. Should a material optionally own a
small atlas, or only a single texture/sheet initially?

**Recommendation:** Single texture/standalone sheet first; optional per-material atlas later
if needed.

**Answer:**

## Q9 — Per-slot materials

**Question:** Can a voxel define `default_material` plus `slot_materials` (e.g. wood handle /
animated flame)?

**Recommendation:** Yes.

**Answer:**

## Q10 — Cross-plane flame placement

**Question:** Where should flame cross planes live:
- inside `render.shape` itself (two crossed quads as render polygons),
- or as a separate voxel-level `render_parts` entry (`cross_planes`)?

**Recommendation:** Both capabilities exist, but the primary path is inside `render.shape` (or
a Studio helper adding the crossed quads to the render shape); `render_parts` stays an
optional helper. Confirm your preference.

**Answer:**

## Q11 — Animated frame types

**Question:** Which animation types are required at minimum — `flipbook` (rows×cols, fps,
loop, start frame, optional ping-pong) and `uv_scroll`? Is per-voxel phase (deterministic
staggered frames) needed?

**Recommendation:** `flipbook` + `uv_scroll`, with optional per-cell hash phase.

**Answer:**

## Q12 — Scope of animated frames

**Question:** Should frame animation be carried only by materials (thus applying to shape
faces and cross-plane render geometry), or must a voxel also declare global/per-face "render
frames"?

**Recommendation:** Everything through material profiles; a voxel can have multiple
slots/render pieces with different animated materials.

**Answer:**

## Q13 — Emission vs dynamic light

**Question:** Confirm `emission` (visible glow/bloom) and `light` (dynamic light illuminating
the world) are separate settings; a torch declares both, a glowing block can have emission
only.

**Recommendation:** Yes, separate.

**Answer:**

## Q14 — Dynamic light budget and shadows

**Question:** Client pool of `OmniLight3D`/`SpotLight3D` derived from voxel/material `light`
definitions with color/energy/range/attenuation/offset/flicker/optional shadows, global
budget and distance culling. How many dynamic shadowed lights max by default?

**Recommendation:** Yes to the pooled system; a small budget (e.g. 4–8) of shadowed lights
for nearest/highest-priority lights, others unshadowed.

**Answer:**

## Q15 — Greedy collision meshing

**Question:** Confirm greedy collision optimization:
- merge full-cube/box collider cells into larger boxes,
- greedily merge coplanar faces for partial shapes,
- cache/rebuild per chunk,
- comparative tests against naive per-cell collision.

Is a mixed final physics representation (`BoxShape3D` / `ConvexPolygonShape3D` /
`ConcavePolygonShape3D`, chosen per collider type) acceptable?

**Recommendation:** Yes to both.

**Answer:**

## Q16 — Per-voxel collision layers/flags

**Question:** Do we need collision layers/flags (one-way, climbable, etc.) now, or is every
obstacle on the same static world layer initially?

**Recommendation:** One static layer initially; gameplay/targeting uses voxel tags. If
collision layers are added later, include them in the greedy merge key.

**Answer:**

## Q17 — Traversable voxels

**Question:** Confirm a voxel without `collision.shape` simply has **no collision mesh** and
is traversable; no separate `solid`/`obstacle` flag.

**Recommendation:** Yes; absence of collision shape is the whole rule.

**Answer:**

## Q18 — Voxel tags

**Question:** Generic data-only `tags: [String]` on voxel definitions, editable in Studio,
with no implicit engine semantics. Keep all tags as game-defined conventions, or reserve a
few standard tags (e.g. `non_targetable`) in the addon?

**Recommendation:** No reserved tags; `get_voxel_tags` / `has_voxel_tag` helpers, conventions
owned by games/Studio docs.

**Answer:**

## Q19 — Targeting raycast filtering

**Question:** Should `raycast_voxel` accept an ignore-tag list only, or also a custom
predicate/callable variant in GDScript?

**Recommendation:** Ignore-tag list in the C++ raycast option + GDScript helper variant
accepting a callable filter when needed.

**Answer:**

## Q20 — Collision shape file format

**Question:** Must collision shapes be strictly stored without slots/UVs (dedicated collision
format), or may they reuse the render shape format while ignoring those fields?

**Recommendation:** Dedicated collision shape format with geometry only; import copies only
geometry.

**Answer:**
