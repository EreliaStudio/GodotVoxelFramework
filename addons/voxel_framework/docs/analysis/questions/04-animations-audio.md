# Animations and audio

## Q28 — Mandatory articulation names

**Question:** No node/slot fallback anymore: every model node used by animations/anchors
declares an articulation; animation tracks target articulation names only; strict validation
(model missing articulation = error, animation with missing articulation on a model = error).
Should the addon impose a naming convention (`root`, `head`, `hand_r`…) or only document a
suggested vocabulary?

**Recommendation:** Articulations mandatory and strict; vocabulary documented and free, not
enforced.

**Answer:**

## Q29 — Animation format break

**Question:** Confirm we break the current animation format to remove node/slot tracks and
add events; no runtime migration; rewrite demo animations.

**Recommendation:** Yes.

**Answer:**

## Q30 — Sound cues in animations

**Question:** Generic animation events `{time, type: "sound", cue: "hurt", sound?: id}`; the
runtime emits a generic signal; cue→sound resolution via bindings (instance > entity > model
> cue's fallback sound). Who actually plays the sound: framework optional binder, or game
only via signal?

**Recommendation:** Signal + optional framework binder; the game decides/owns playback.

**Answer:**

## Q31 — Sound binding storage

**Question:** Store sound bindings on the entity visual definition and/or the model?

**Recommendation:** Both; entity overrides model.

**Answer:**

## Q32 — Generic animation events beyond sound

**Question:** Make the animation event format extensible (`type` open; e.g. `effect`,
`hitbox` later) from the start without implementing those types now? Only `sound` and the
generic signal are implemented initially.

**Recommendation:** Yes.

**Answer:**

## Q33 — Audio V1 scope

**Question:** Audio V1: data-only `sound` definitions (OGG/WAV in pack), named buses,
variants/pitch/volume/polyphony/3D fields, pooled playback kit, server→client sound events
for discrete sounds. Ambience/music zones and material sounds later? Should ambience zones
already be in V1?

**Recommendation:** Base catalogue + kit + sound events in V1; zones/material sounds next.

**Answer:**

## Q34 — Default audio content

**Question:** No default sounds in the addon (only schema, kit, buses, Studio preview); all
concrete sounds live in game packs/examples.

**Recommendation:** Yes.

**Answer:**
