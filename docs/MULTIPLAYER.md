# Multiplayer & per-player world streaming

The framework is **multiplayer by default**: every game session runs an authoritative ENet
server and remote-source clients. Solo is simply multiplayer with a **hidden local dedicated
server** launched as a child process on `127.0.0.1`; a player can also **host** the server in
their own game process (listen server), or run a **dedicated program** headless.

## Session topologies

| Mode | Authoritative world | Transport | Entry point |
| --- | --- | --- | --- |
| **Solo (hidden multi)** | Hidden `--voxel-server` child process of the current project, on a free loopback UDP port; world has `local_observer_enabled=false`, a persistent spawn anchor observer and per-peer observers. | Real ENet client/server on `127.0.0.1` (no in-process shortcut). | Main menu *Solo* / `start_solo_game()` / `--solo`; launched by `VoxelServerLauncher`. |
| **Player-hosted (listen)** | The host player's own process: local observer `0` streams around the host player; local host player is peer id `1` (direct world access). Remote peers get observer id = their ENet peer id. | Real ENet server + client peers in other processes. | Main menu *Héberger* / pause menu / `--host 7777`. |
| **Dedicated program** | Headless process launched with `--voxel-server --port P` (or `--load-save slot`), no local player/UI, persistent anchor + peer observers. | ENet server for remote clients. | `godot --headless --path . -- --voxel-server --port 7777` or `scripts/test.sh` fixture/demo launcher. |
| **Client** | Server owns chunks, edits, journal and saves; client world runs `remote_source=true` and requests chunks. | ENet client. | Main menu *Rejoindre* / pause menu / `--join host:port`. |

`VoxelServerLauncher` (`runtime/net/voxel_server_launcher.gd`) picks a free UDP port, creates
the child process (`--headless [--path <project>] [scene] -- --voxel-server --port P
--ready-file <file> --parent-pid <pid> ...`), waits for the ready-file written by the server,
and kills the child on `stop()`. The child monitors its parent and exits if the parent dies
(`/proc/<pid>` on Linux). See [PROJECT_SKELETON.md](PROJECT_SKELETON.md) for the dedicated
contract a game's main scene must implement.

## Generic runtime classes (`addons/voxel_framework/runtime/net/`)

| Class | Role |
| --- | --- |
| `VoxelNetworkChannel` | Fixed-path RPC relay `/root/VoxelNetworkChannel`: reliable `_c2s`/`_s2c` (client→server any_peer / server→client authority) and unreliable-ordered `_c2s_fast`/`_s2c_fast`; emits `c2s_received(peer, kind, payload)` / `s2c_received(kind, payload)`. Both processes add it under the same root path so RPC paths match. |
| `VoxelServer` | Authoritative session attached to a `VoxelWorld`: handshake, peer table, per-player observers, request queue/throttle, edit intent validation + journal + broadcast, player states, events, custom messages, game-ready, save journal export/import. |
| `VoxelClient` | Remote-source client attached to a `VoxelWorld`: handshake, pending request queue, chunk supply, buffered/loaded edit application, remote player table, automatic remote-player observers, events/messages, save requests. |
| `VoxelServerLauncher` | Hidden local dedicated server process launcher + free-port picker, ready-file wait, parent liveness helper, arg parsing helpers. |
| `VoxelRemotePlayerProxy` | Optional lightweight avatar proxy (capsule/head/visor/label) driven by replicated player dictionaries. |

### Wire messages

Reliable (default channel) except where noted:

| Direction | Kind | Payload |
| --- | --- | --- |
| C→S | `hello` | `{protocol, pack_hash, name, position, ...join_data}` |
| S→C | `welcome` | `{protocol, peer_id, server_name, pack_hash, world: {seed, chunk_size, voxel_size, view_distance, vertical_radius, spawn}, players: [...], revision, game_ready, game_ready_meta}` |
| S→C | `reject` | `{reason, ...details}`; `pack_hash_mismatch` includes `server_hash` and `client_hash`; connection is closed after a short delay. |
| C→S | `player_state` (unreliable-ordered; reliable when requested) | `{position, yaw, pitch, third_person, ...extras}` — server updates observer + broadcasts to other peers; welcome/host state use same shape. |
| S→C | `player_joined` / `player_left` / `player_state` | peer info / `{id}` / updated state. |
| C→S | `chunk_request` | `Vector3i` coord. |
| S→C | `chunk` | `{coord, ids, orientations, hash, revision}` from `VoxelWorld.export_chunk_volume`. |
| C→S | `edit_intent` | `{edits: [{cell, id, turns, flip}]}` (validated, max 512/intent). |
| S→C | `chunk_edits` | `{revision, edits}` from the authoritative journal. |
| C→S | `event` | `{name, data}` — relayed as S→C `event` `{name, data, sender}` (policy hook can veto). |
| S→C | `game_ready` | metadata dict (also included in welcome for late joiners). |
| Both | `message` | `{kind, data}` custom application messages (`client.send_message` / `server.broadcast_message`); server emits `message_received(peer, kind, data)` for client messages. |

`VoxelServer` / `VoxelClient` expose signals for everything (`peer_joined`, `peer_left`,
`peer_rejected`, `player_state_updated`, `event_received`, `message_received`, `chunk_sent`,
`joined`, `rejected`, `disconnected`, `connection_failed`, `players_changed`, `player_updated`,
`game_ready`, `chunk_received`, `edit_received`, ...). Unknown client→server messages are
forwarded to `VoxelServer.message_received`; unknown server→client messages to
`VoxelClient.message_received`.

### Handshake and content hash

- `pack_hash` is the SHA-256 of the data-only content pack directory
  (`VoxelContentPack.hash_directory(pack.pack_dir)`; read-only, no rewrite). `content_hash()`
  still saves first by default (`content_hash(false)` skips).
- `hello` carries protocol version and pack hash. With `require_pack_match = true` (default),
  a mismatch is rejected with `pack_hash_mismatch` and the server hash; protocol mismatch and
  `server_full` are also rejected. Unauthenticated connections are dropped after 10 s.
- The addon handshake does not yet download packs over HTTP: the rejection payload is ready
  for a future HTTP pack requirement/download/update step (see remaining work below).

### Authoritative world & edits

- Server `VoxelWorld` emits `edits_applied(edits)` (normalized `{cell, id, turns, flip}` for
  cells that actually changed) for `set_voxel`, `set_voxel_oriented` and `apply_voxel_edits`.
  `voxel_changed` / `voxels_changed` keep their previous semantics.
- `VoxelServer` listens to `edits_applied`, stores edits in a **per-chunk journal**
  (cell → latest edit), bumps a monotonic revision and broadcasts one `chunk_edits` batch.
  Host direct world edits and remote `edit_intent`s both flow through this single path.
- Incoming client intents are normalized (bounded count, valid cells/ids, turn modulo 4);
  optional `edit_validator(peer_id, edits) -> bool|Array` can veto/filter, and
  `auto_apply_client_edits = false` lets the game apply edits itself.
- When the server reloads a chunk, `_on_world_chunk_loaded` silently replays the journal for
  that chunk (`_replaying` suppresses revision/broadcast). Generator streaming + journal
  therefore never lose edits across unload/reload.
- Clients apply `chunk_edits` to loaded chunks with `apply_voxel_edits`; edits for chunks not
  yet loaded are buffered per chunk and replayed by `chunk_loaded` (also when the chunk is
  supplied later). Clients never mutate their world directly: `VoxelClient.request_edits` /
  `request_voxel_edit` sends intents, no optimistic prediction by default.
- Server journal API: `export_journal_edits()`, `import_journal_edits(edits, revision)`,
  `get_chunk_journal(coord)`, `get_journal_edit_count()`, `reset_journal()`.

### Per-player streaming

**Server side** (`world.local_observer_enabled` can be `false` for dedicated servers):

1. Each authenticated peer gets an observer with id = ENet peer id via
   `world.set_stream_observer(peer_id, position, -1, -1, priority)` (position updated by
   `player_state`). A listen server also has local observer `0`; a dedicated server usually
   keeps a low-priority persistent anchor observer (demo id `1000000` at spawn/lobby).
2. The server world streams the **union** of all observers (own priority, hysteresis,
   worker meshing, cross-chunk occlusion).
3. Chunk requests from each peer are queued per peer (deduped, max 512 pending). Every server
   tick drains up to `chunks_per_tick` (default 4) per peer as chunks become loaded. By
   default (`allow_remote_interest = true`) a request is valid if the chunk is in the world's
   current wanted union (so a client may also stream around remote players it renders); set
   `allow_remote_interest = false` to restrict each peer strictly to its own observer set.
   Requests wait up to 600 ticks for generation/streaming and are dropped when unloaded.
4. `export_chunk_volume(coord)` sends ids/orientations/hash/revision in a reliable `chunk`
   payload; `chunk_sent(peer, coord)` fires for stats/hooks.

**Client side**:

1. `VoxelClient` attaches to a `VoxelWorld` with `set_remote_source(true)`, connects
   `chunk_requested` to a pending queue (`request_chunk` after join; wanted chunks already
   pending at attach time are queued) and sends `chunk_request`s.
2. `welcome` applies authoritative world config (seed, chunk size, voxel size, radii), spawn
   and existing players; the server sends chunks on request: client calls
   `world.supply_chunk_volume(coord, ids, orientations)` (meshed locally with the shared
   occlusion cache, neighbour remeshes included).
3. `VoxelClient.auto_remote_observers` (default true) registers every remote player from
   `welcome`/`player_joined`/`player_state` as an extra observer with id = peer id, and removes
   it on `player_left`. This streams chunks around **each player** on the client too (own
   local observer 0 + remote players), keeping remote areas loaded even when the server's
   interest differs.
4. Client `send_player_state(state)` is unreliable-ordered by default; pass
   `reliable = true` for critical transitions. Save requests carry a current state snapshot so
   a save never lags behind an in-flight movement packet.

### Events, players and game-ready

- Generator data (prefabs, generation profiles) lives in server-only `mods/`; clients only
  receive chunk volumes/edits and never need those server resources. Negative-Y chunks are
  streamed like any other vertical chunk.
- `VoxelServer.broadcast_event(name, data, sender=0)` emits `event_received` locally and sends
  `event` to authenticated clients; `VoxelClient.send_event(name, data)` is validated by the
  optional `event_policy(peer_id, name, data) -> bool` and relayed to all clients + the server
  signal. Clients emit `event_received(name, data, sender)`.
- Host player state: `register_host(name, state)` + `set_local_player_state(state)` merge and
  broadcast only when fields change; late joiners receive it in `welcome.players`. Dedicated
  servers have no host entry.
- `mark_game_ready(meta)` stores readiness and broadcasts `game_ready`; late joiners get
  `game_ready` + `game_ready_meta` in `welcome`. In the demo, dedicated/host servers mark
  ready once the spawn prefab chunks (spawn room, physics course, trees/rocks generated by
  `MiniVoxelWorldGenerator`) are resident on the authoritative world.

### Save/load over multiplayer

- `VoxelSaveStore` (see [PROJECT_SKELETON.md](PROJECT_SKELETON.md)) captures the server's
  world config, terrain profile, primary player, journal edits and game metadata into JSON
  slots. Saves are written on the **authoritative server's** filesystem.
- Host: pause menu *Sauvegarder* writes locally. Remote client: sends `save_game` with its
  current state snapshot; server merges it, writes the slot and broadcasts `save_result`
  `{ok, slot, edits, error}`. Dedicated servers handle the same `save_game` message.
- Loading always launches a fresh hidden local server with `--load-save <slot>` (or a
  dedicated program can be started with `--load-save`). The server loads the slot before
  world creation: world seed/sizes/terrain profile from the save, journal imported silently,
  saved player position used as default spawn + anchor; chunks loaded later replay player
  edits. Spawn room/course/trees/rocks are generated deterministically by the pass pipeline,
  so the journal only stores actual player edits; `structure_built` meta remains as a
  session/game-ready flag.

## Remaining work (not yet built)

- **Pack distribution**: HTTP requirement/download/update after `pack_hash_mismatch` with
  capability manifests, `client_hash`, zip transfer, atomic extraction, multi-pack layering.
- **Prediction/reconciliation**: client-side edit prediction, rejection/correction messages;
  periodic chunk hash checks for divergence resync.
- **Server-side mods**: loading game GDScript outside data-only packs on dedicated servers
  with a capability/trust model. Current dedicated servers run the project's own main scene.
- **Delta compression/chunk batching** (varint/zstd, interest-based push subscriptions instead
  of request polling) and bandwidth accounting beyond `chunks_per_tick`.
- **Gameplay replication layer**: generic data-driven entities/interactions/UI/effects are
  still planned; current entity replication is the player table + custom messages/events.

## Tests

- `tests/multiplayer_test.gd` (44 checks): real ENet dedicated subprocess launched with
  `VoxelServerLauncher` + two real client subprocesses at different positions (chunk streaming
  union + per-peer sets + remote-player auto observers, cross-player edit replication, events,
  player table, pack hash mismatch rejection, launcher cleanup); in-process listen server
  (local observer 0 + peer observer, host direct edits, client edit intent, host state,
  events, save/host stats); world journal checks.
- `tests/save_load_test.gd` (45 checks): addon save store/journal replay, full demo solo
  save→load→menu flow with hidden `--load-save` server, and player-hosted main + real client
  subprocess (edit/geometry replication, remote proxies, host save).
- `tests/studio_test.gd` (56 checks): default main menu, Solo hidden multiplayer startup and
  pack-save restart of the local server.
