# Visual effects and particles

## Q35 — Research spikes before format/runtime

**Question:** Do short research spikes first (Godot native capabilities, schema↔runtime
prototype of 5 example effects, Studio preview UX, network/anchors, performance/budgets)
before freezing the format and implementing the runtime?

**Recommendation:** Yes: native spike → schema → 5-effect prototype → preview → V1.

**Answer:**

## Q36 — Runtime technology

**Question:** Wrappers around native Godot nodes (`GPUParticles3D`, `CPUParticles3D`,
`MeshInstance3D`, lights, shaders, audio nodes) rather than a custom C++ particle engine?

**Recommendation:** Yes, native Godot nodes wrapped by the data runtime.

**Answer:**

## Q37 — V1 layer types

**Question:** Which layer types are mandatory for V1?
- particles, surface (quad/ring/hemisphere/capsule/arc), mesh/model, billboard, light,
  sound, trail (basic);
- or reduced to particles + surface + mesh + light first?

**Recommendation:** Clarify whether the full proposed list is acceptable for V1 or a smaller
subset is preferred.

**Answer:**

## Q38 — Composition and curves timing

**Question:** Curves/params in V1; child-effect rules (`on_start`, `at_end`,
`every_seconds`, `every_meters`, `on_event`) in V2? Or children required in V1?

**Recommendation:** Curves/params in V1; child rules in V2.

**Answer:**

## Q39 — Effect editor depth

**Question:** V1 editor: layer list + inspector + timeline play/scrub + 3D preview; simple
curve editing (not a full graph editor); flipbook sheet as rows/cols/fps parameters + preview,
no image/sheet authoring tool yet?

**Recommendation:** Yes; advanced curve editor and sheet tooling later.

**Answer:**

## Q40 — Shader presets scope

**Question:** Generic shader presets in the addon (fresnel, flipbook, UV scroll, dissolve,
dome/hex, soft fade…) + registration of custom game shaders by id; no shader code in packs.
Should all presets ship in the addon, or only the mechanism + 3–4 base presets (extras
game-side)?

**Recommendation:** Mechanism + 3–4 base presets; additional presets can be added later or
registered by games.

**Answer:**

## Q41 — Effect network triggering

**Question:** Provide a generic `voxel_effect` payload in the addon (play/stop/params/seed/
follow entity+anchor) and a server broadcast helper; clients play locally. Reliable by default
for gameplay play/stop, optional unreliable for purely cosmetic bursts?

**Recommendation:** Yes to both.

**Answer:**

## Q42 — Projectile four moments

**Question:** Confirm zero projectile/moment logic in the addon: the framework only provides
the reusable effect editor + trigger/anchor/sound APIs. Projectiles and the choice of
windup/action/trail/impact stay 100% example/game layer.

**Recommendation:** Yes, confirmed.

**Answer:**
