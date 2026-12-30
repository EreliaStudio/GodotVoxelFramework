# Multiplayer & world streaming architecture

The framework targets an **authoritative server** model: the server owns simulation, voxel
edits, collision and chunk streaming; clients render chunks supplied by the server and send
edit intents. Solo play will run the same authoritative server as a local subprocess over ENet
on `127.0.0.1`, so single-player and multiplayer share one code path.

The **streaming foundation is implemented in C++ today** (`VoxelWorld` + occlusion mesher).
The ENet transport, RPC layer and entity replication described below are the next platform
milestone.

## Implemented: multi-observer streaming

`VoxelWorld` no longer streams around a single camera target. It keeps one **local observer**
(id `0`: `stream_target` / `stream_center`, `view_distance`, `vertical_radius`,
`stream_priority`) and any number of **extra observers** (ids `> 0`) — typically networked
players, party members or spectators:

```gdscript
# Server: one world, one observer per connected player.
world.set_stream_observer(peer_id, player_position, 3, 2, 0)
# or follow the replicated player node directly:
world.set_stream_observer_target(peer_id, remote_player.get_path(), 3, 2, 0)

# Moving a player each tick is cheap: streaming recomputes only when a chunk center changes.
world.set_stream_observer(peer_id, tick_position, 3, 2, 0)
```

What the streamer does:

- **Union of interests** — a chunk is wanted if any observer's horizontal/vertical radius
  covers it (`dx² + dz² <= h² + h`, `|dy| <= vertical_radius`, `y >= 0`). Chunks stay loaded
  while any observer still wants them; they unload only when no observer keeps them.
- **Per-observer priority** — each observer has a priority in `[-1000, 1000]`. Chunk request
  cost is `(dx² + dz² + 2·dy²) × clamp(1000 - priority, 1, 2000)`, so high-priority observers'
  chunks are generated/meshed first while close chunks still beat far ones. Requests are kept
  in a priority heap consumed by the worker pool (`worker_threads`, 1–4, default 2).
- **Hysteresis** — unload uses a one-chunk margin (`h + 1`, `v + 1`) to avoid loading/unloading
  churn when a player walks along a chunk border. While a border chunk unloads, exposed faces
  of kept neighbours are re-meshed asynchronously; loading a chunk re-meshes affected interior
  faces of its loaded neighbours.
- **Per-observer chunk sets** — `get_observer_chunks(id)` returns the chunks wanted by one
  observer; `get_wanted_chunks()` returns the sorted union (the server's simulation/interest
  set); `get_loaded_chunks()` returns what is currently resident. `get_stream_observers()`
  reports each observer's position, target, center chunk, radii, priority and wanted count.
- **Immutable volume snapshots** — published chunks are `shared_ptr<const Volume>`. Workers
  mesh from snapshots without copying or locking the live world, and a chunk is re-meshed only
  when edits or neighbours actually change its boundary planes.
- **Cross-chunk occlusion** — the occlusion mesher reads neighbour volumes for boundary cells
  and clips faces against shapes in adjacent chunks (see below), so chunk borders are
  seamless and hidden faces are not emitted on either side.

## Implemented: remote chunk source (client side)

A client world can run with `set_remote_source(true)`: it does not generate terrain. Instead
of creating generation jobs it emits `chunk_requested(coord)` for each wanted chunk that is
not loaded, then waits for the network layer to call:

```gdscript
# Server side, answering a chunk request:
var packet: Dictionary = server_world.export_chunk_volume(coord)
# {"loaded": true, "size": Vector3i(16,16,16), "ids": PackedInt32Array,
#  "orientations": PackedByteArray, "hash": "<volume hash>"}

# Client side, when the packet arrives:
client_world.supply_chunk_volume(coord, packet.ids, packet.orientations)
```

`supply_chunk_volume` validates size/counts, meshes the chunk synchronously with the shared
occlusion cache, publishes it, emits `chunk_loaded` and schedules neighbour remeshes exactly
like a generated chunk. Supplying an unwanted or already-loaded chunk returns `false`.
`chunk_unloaded` fires when the client's observers move away or a remote player leaves the
interest area; the network layer can use it to release server-side subscription state.

Remote players also become observers on the **client** so their area stays loaded even when
the server sends chunks around them:

```gdscript
client_world.set_remote_source(true)
client_world.chunk_requested.connect(func(coord): net.request_chunk(coord))
client_world.set_stream_observer_target(remote_peer_id, remote_player.get_path(), 2, 1, 0)
```

## Planned network layer (next milestone)

### Transport and session

- ENet (Godot high-level multiplayer or direct `ENetMultiplayerPeer`) for reliable control
  messages and unordered/unreliable state updates.
- Solo = the game starts the authoritative server as a local subprocess on `127.0.0.1`; the
  client connects over the same ENet protocol as online play.
- Dedicated headless server: same C++ `VoxelWorld` running local generation with `worker_threads`
  sized to the host CPU and `collision_enabled` on for server-side physics/raycast.
- Pack handshake runs over HTTP before joining: client sends `client_hash` + capability
  manifest; server answers with pack requirement/download/update (SHA-256 verified, atomic
  extraction). Packs stay data-only; server-side mods are GDScript loaded outside packs.

### Chunk subscription protocol

1. **Observers**: on each server tick, update `set_stream_observer(peer_id, pos, radius,
   vertical_radius, priority)` for every connected player (and party/spectator observers if
   desired). `get_wanted_chunks()` is the server's active simulation set;
   `get_observer_chunks(peer_id)` is the base interest set for that client. A game can add
   extra observers to a client's set (e.g. party members) before subscribing.
2. **Subscribe/unsubscribe**: the server compares each client's interest set against the set
   already sent. New chunks are queued for that peer with a priority derived from the observer
   cost; leaving chunks are unsubscribed (the client unloads them on its next observer update
   or on an explicit `chunk_unloaded` message).
3. **Chunk transfer**: request/response (client-driven `chunk_requested` → server
   `export_chunk_volume`) or server push with delta/interest tracking. Chunk volumes are
   compressed in the transport layer (integer/byte arrays compress well with zstd/RLE or
   varint; `hash` verifies integrity and can serve as a delta base key). The client applies
   packets with `supply_chunk_volume`; meshing runs on the client's worker pool for later
   chunks, while initial chunks can be supplied directly.
4. **Ordering**: spawn/interest priority orders chunk transfer deterministically; edits below
   carry a monotonic server revision so a client that receives an edit before its chunk volume
   can buffer it and replay it after `supply_chunk_volume`.

### Voxel edits and consistency

- Clients never mutate the authoritative world directly: they send edit intents
  (`cell`, `id`, `turns`, `flip`). The server validates reach/rules and calls
  `apply_voxel_edits` / `set_voxel_oriented`, which synchronously re-meshes the edited chunk
  and any boundary neighbour whose faces interact, bumping volume and mesh revisions so stale
  worker results are discarded.
- The server broadcasts applied edits with a revision number. Clients apply them with
  `apply_voxel_edits` when the chunk is loaded; edits for chunks not yet received are buffered
  by the game/network layer and applied after supply. `voxel_changed` / `voxels_changed`
  signals provide the hook for game logic (particles, sounds, prefab markers, etc.).
- Periodic chunk hash comparison (`export_chunk_volume(coord).hash`) or revision handshakes
  provide resynchronisation if a client's predicted state diverges.

### Occlusion mesher in a multiplayer world

The occlusion mesher is already neighbour-aware, which is what makes streaming clean in
multiplayer:

- Every chunk is meshed against its loaded neighbours (`NeighbourVolumes`), including chunks
  loaded around **other players**. Faces hidden across a chunk border are culled and partially
  covered faces are clipped exactly, on both sides, regardless of voxel orientation
  (`turns 0–3`, vertical flips `4–7`).
- Boundary classification, exact 2D clipping, per-shape/orientation templates and a
  world-lifetime thread-safe occlusion cache are shared by all workers and by the main-thread
  edit remesher, so loading many chunks around several players or applying remote edits reuses
  cached pair results instead of recomputing polygons.
- Remeshing is limited to dirty chunks; a newly loaded chunk only triggers neighbour remeshes
  when both boundary layers contain solid cells. Render and collision shapes come from the same
  occlusion-clipped triangle list.

### Entity and interaction replication (later)

- Player/entity transforms are replicated separately from chunk volumes; the client creates
  lightweight remote player nodes and registers them as stream observers
  (`set_stream_observer_target`) so chunk interest follows them automatically.
- Interactions (doors, chests, prefab marker anchors) are server-authoritative data-driven
  messages; the world layer only needs chunk/volume replication and edit events.
- Late joiners and reconnects start with an empty remote world; the server sends their
  observer's wanted chunks first, then nearby chunks by priority, then recent edits.
