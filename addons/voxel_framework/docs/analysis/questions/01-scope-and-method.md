# Scope and development method

## Q1 — Immediate scope and order

**Question:** Do we implement one complete vertical slice first (materials + animated frames +
torch + two shapes + greedy collision + voxel tags), then entities, then VFX, then fluids?

**Recommendation:** Yes, in that order; one finished and tested chantier at a time.

**Answer:**

## Q2 — Pure-generic boundary

**Question:** Does "pure generic" mean the addon contains only mechanisms/APIs/editor tools,
never concrete content (no "torch" material, no "explosion" effect, no sound, no predefined
"water" fluid, no demo scene), with all demos in `examples/mini_minecraft/` and `mods/`?
Are generic **shader presets** (flipbook, fresnel, dissolve…) written in addon code allowed
as tools, even though they ship visual behavior?

**Recommendation:** Yes to the strict content boundary. Shader presets in addon code are
allowed as generic tools; all concrete content stays in the games/examples.

**Answer:**

## Q3 — Existing tests and demo content

**Question:** When formats change (clean break, no backward compatibility), are we allowed to
break and rewrite current demo packs/scenes/tests so the whole suite stays green at each
step?

**Recommendation:** Yes.

**Answer:**

## Q4 — Godot stack and test expectations

**Question:** Do we stay on Godot 4.8 / C++23 GDExtension + GDScript, with every new feature
usable from GDScript and tested headless (plus Studio integration tests when UI is involved)?

**Recommendation:** Yes. Visual/screenshot checks are optional extras; headless and Studio
integration tests are mandatory.

**Answer:**
