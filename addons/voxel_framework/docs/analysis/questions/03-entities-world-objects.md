# Entities and world objects

## Q21 — Entity visual catalogue vs game prototypes

**Question:** Keep `entity` as a **pure visual** catalogue (model + scale + animations), and
let each game define its own content types/prototypes (monster, projectile, pickup…) that
reference a visual + components? No rule schema in the addon.

**Recommendation:** Yes.

**Answer:**

## Q22 — Entity extension model

**Question:** Game-registered **components** as the main extension mechanism (factory +
server/client hooks + serializable state; optional replication), with subclassing
`VoxelEntity` also allowed for special cases?

**Recommendation:** Components first; subclassing allowed.

**Answer:**

## Q23 — Generic entity runtime responsibilities

**Question:** Should the generic runtime own only instance id, definition/visual reference,
transform, anchors, lifecycle, streaming/loading, replication and persistence — and nothing
gameplay-related? Should visual be optional with components attached, or should every entity
be a visual entity?

**Recommendation:** Visual optional + components; generic runtime owns plumbing only.

**Answer:**

## Q24 — Entity replication timing

**Question:** Implement client placement of static visual props first, then authoritative
replication as a second step? Replication model: reliable spawn/despawn, unreliable-ordered
transform/state, no client authority, world/chunk interest, late-join snapshot.

**Recommendation:** Yes; local/static placement first, then replication.

**Answer:**

## Q25 — Entity persistence

**Question:** Static generated entities are not saved; dynamic entities are persisted in a
per-world `world_state` module with component state. Later after base runtime?

**Recommendation:** Yes, after the base runtime.

**Answer:**

## Q26 — Prefab markers and object placement

**Question:** Use enriched prefab markers (`rotation`, `scale`, `params`, stable id) for
logical points **and** data-only object placements for props/entities/lights/effects/sounds?
Or only one of the two?

**Recommendation:** Both: enriched markers for logical points, object placements for spawned
objects.

**Answer:**

## Q27 — Placed lights/effects/sounds model

**Question:** Should placed lights, effect emitters and sound sources be generic entity
objects with framework-provided components (visual, light, effect emitter, sound source),
using one placement/streaming system? Or separate systems?

**Recommendation:** Generic entity objects with framework components, one unified placement
and streaming system.

**Answer:**
