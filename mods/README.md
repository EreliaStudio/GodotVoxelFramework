# Server-only `mods/`

`mods/` holds **server-only** data/resources: it stays on the authoritative server (host or
dedicated process) and is never distributed to players nor included in the content-pack hash.
Typical contents:

- prefabs (`mods/<game>/prefabs/*.json`) used by generator placement/scatter passes;
- world generation data profiles (`mods/<game>/generation/*.json`), loaded by
  `VoxelDataTerrainPass` / `VoxelGenerationData`;
- server-side script timelines (`mods/<game>/scripts/*.json`), e.g. cutscenes, forced player
  movement, scripted events, executed by `VoxelScriptRunner` on the authoritative server and
  replicated to all clients as `voxel_script` payloads (see
  [docs/SCRIPTS.md](../docs/SCRIPTS.md));
- future server-side gameplay data that clients do not need to render.

The **player pack** (`starter_pack/`, copied to `user://pack`) is the distributed data-only
content: shapes, voxels, parts, models, animations, visual entities and other client-visible
pack files. See [docs/GENERATION.md](../docs/GENERATION.md) and
[docs/PROJECT_SKELETON.md](../docs/PROJECT_SKELETON.md).
