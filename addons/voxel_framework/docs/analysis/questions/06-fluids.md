# Fluids

## Q43 — Fluid priority and first slice

**Question:** Are fluids developed after the voxel vertical slice and entities/VFX, or do we
want static water early? First stage = water voxel with no collision shape + animated
material, no simulation?

**Recommendation:** After voxels/entities/VFX; first stage static water voxel (no collision),
then simulation.

**Answer:**

## Q44 — Fluid data model

**Question:** Optional per-cell fluid metadata (level/falling byte; fluid voxel id → fluid
profile) vs a separate fluid volume layer? One fluid (water) used in V1 or multiple fluid
types from the start? Waterlogging now or never in first phases?

**Recommendation:** Per-cell metadata, generic profiles but only water exercised initially;
no waterlogging initially.

**Answer:**

## Q45 — Simulation ownership and rules

**Question:** Should the generic tick/queue/budget/flow simulation live in the framework or
first in the game layer for validation then extracted? V1 behaviour: source/flow 0–7, falling,
drain, optional infinite sources, chunk-border propagation; no slope preference at first?
Should slope preference be included if feasible without complexity?

**Recommendation:** Generic service in the framework (data + simulation), gameplay hooks in
games; include slope preference if feasible without overcomplicating V1.

**Answer:**

## Q46 — Fluid physics and hooks

**Question:** Addon exposes fluid queries/events; swimming/buoyancy/damage/extinguish/buckets
stay game-layer; water voxel has no collision shape. Should `physics_hints`
(density/drag/buoyancy) live in the fluid profile for game controllers, or only game
constants?

**Recommendation:** Hints in the fluid profile, read by game controllers; no gameplay rules
in the addon.

**Answer:**
