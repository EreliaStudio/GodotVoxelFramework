# Multiplayer transport & per-player world streaming

The addon provides **network transport classes only**: an authoritative `VoxelServer`, a
`VoxelClient` and their RPC channel. It does **not** define session modes: solo, listen host,
dedicated program, join, menus, CLI flags and process launching are game-layer orchestration.
The classes can be embedded in any game process: headless, with a co-located local player, or
as a remote client whose world streams chunks from the server.

`examples/mini_minecraft/` shows one way to compose them (Solo = hidden local server child
process; player-hosted listen server; dedicated headless program; remote client).

## Example session topologies (`examples/mini_minecraft/`)

These modes are **example-game behavior**, not framework concepts:

| Mode | Authoritative world | Transport | Entry point |
| --- | --- | --- | --- |
| **Solo (hidden multi)** | Hidden `--voxel-server` child process of the current project, on a free loopback UDP port; world has `local_observer_enabled=false`, a persistent spawn anchor observer and per-peer observers. | Real ENet client/server on `127.0.0.1` (no in-process shortcut). | Main menu *Solo* / `start_solo_game()` / `--solo`; launched by `MiniServerLauncher`. |
| **Player-hosted (listen)** | The host player's own process: local observer `0` streams around the host player; the game registers a co-located local player (`VoxelServer.LOCAL_PLAYER_ID = 1`) for direct world access. Remote peers get observer id = their ENet peer id. | Real ENet server + client peers in other processes. | Main menu *Héberger* / pause menu / `--host 7777`. |
| **Dedicated program** | Headless process launched with `--voxel-server --port P` (or `--load-save slot`), no local player/UI, persistent anchor + peer observers. | ENet server for remote clients. | `godot --headless --path . -- --voxel-server --port 7777` or `scripts/test.sh` fixture/demo launcher. |
| **Client** | Server owns chunks, edits, journal and saves; client world has no local generation, requests chunks via `chunk_requested` and receives volumes from the server. | ENet client. | Main menu *Rejoindre* / pause menu / `--join host:port`. |

`MiniServerLauncher` (`examples/mini_minecraft/mini_server_launcher.gd`, game layer) picks a
free UDP port, creates the child process (`--headless [--path <project>] [scene] --
--voxel-server --port P --ready-file <file> --parent-pid <pid> ...`), waits for the ready-file
written by the server, and kills the child on `stop()`. The child monitors its parent and
exits if the parent dies (`/proc/<pid>` on Linux). See [PROJECT_SKELETON.md](PROJECT_SKELETON.md)
for the dedicated contract a game's main scene must implement.

## Framework transport classes (`addons/voxel_framework/runtime/net/`)

| Class | Role |
| --- | --- |
| `VoxelNetworkChannel` | Fixed-path RPC relay `/root/VoxelNetworkChannel`: reliable `_c2s`/`_s2c` (client→server any_peer / server→client authority) and unreliable-ordered `_c2s_fast`/`_s2c_fast`; emits `c2s_received(peer, kind, payload)` / `s2c_received(kind, payload)`. Both processes add it under the same root path so RPC paths match. |
| `VoxelServer` | Authoritative server hosting one or more `VoxelWorld`s by `world_id`: handshake, peer table, optional co-located local player (`LOCAL_PLAYER_ID`), per-player observers, request queue/throttle, edit intent validation + per-world journal/revision + world-scoped broadcast, player states/world, optional server-authoritative player state (`server_authoritative_players`, `set_player_state`), events, custom messages, game-ready per world, world switching, save journal export/import. |
| `VoxelClient` | Network client attached to an external-chunk `VoxelWorld`: handshake, pending request queue, chunk supply, buffered/loaded edit application, remote player table, automatic remote-player observers, own authoritative state (`local_player_state_updated` / `get_local_player_state`), events/messages, save requests. |

Example session-layer helpers (`examples/mini_minecraft/`, not in the addon):
`MiniServerLauncher` (hidden server subprocess + CLI/ready-file helpers),
`MiniRemotePlayerProxy` (optional capsule/head/visor/label avatar driven by replicated player
state), and `main.gd` (menu, solo/host/join/dedicated boot).

### Wire messages

Reliable (default channel) except where noted:

| Direction | Kind | Payload |
| --- | --- | --- |
| C→S | `hello` | `{protocol, pack_hash, name, position, ...join_data}` |
| S→C | `welcome` | `{protocol, peer_id, server_name, pack_hash, world: {seed, chunk_size, voxel_size, view_distance, vertical_radius, spawn}, players: [...], revision, game_ready, game_ready_meta}` |
| S→C | `reject` | `{reason, ...details}`; `pack_hash_mismatch` includes `server_hash` and `client_hash`; connection is closed after a short delay. |
| C→S | `player_state` (unreliable-ordered; reliable when requested) | `{position, yaw, pitch, third_person, ...extras}` — legacy/client-authoritative transport (`server_authoritative_players = false`): server updates observer + broadcasts to other peers; ignored by default (`server_authoritative_players = true`). |
| S→C | `player_joined` / `player_left` / `player_state` | peer info / `{id}` / authoritative state (server simulation pushes `player_state` to every client including the owner for reconciliation). |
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

### Multi-world hosting

One server can host several `VoxelWorld`s **in parallel**, each with its own seed/size/view,
observers, chunk streaming, edit journal/revision and game-ready state:

```gdscript
server.world = overworld                  # default world, registered as default_world_id ("default")
server.register_world("dungeon", dungeon_world)
server.set_world_spawn("dungeon", Vector3(8.5, 12.5, 8.5))
server.start(port)                        # registers the primary world under default_world_id
server.mark_game_ready({"room": true})    # default world
server.mark_game_ready({"mode": "dungeon"}, "dungeon")
```

- `register_world(world_id, world)`, `unregister_world(id)`, `get_world(id)`,
  `get_world_ids()`, `has_world(id)`, `set_world_spawn(id, spawn)`; `default_world_id` names
  the primary world (assigning `world` and calling `start()` auto-registers it).
- Each world state stores its own `journal`, `revision`, `replaying`, `game_ready` and
  `game_ready_meta`; all helpers accept an optional trailing `world_id`:
  `get_revision(id)`, `reset_journal(id)`, `export_journal_edits(id)`,
  `import_journal_edits(edits, revision, id)`, `get_journal_edit_count(id)`,
  `get_chunk_journal(coord, id)`, `mark_game_ready(meta, id)`, `is_game_ready(id)`,
  `get_game_ready_meta(id)`, `apply_edits(edits, id)`.
- A player is attached to one **active world** (`join_data.world_id`, absent = default world;
  the server rejects unknown ids with `unknown_world`). `get_peer_world_id(peer)`,
  `get_players(world_id)`, per-world observers/chunks and world-scoped `chunk`, `chunk_edits`,
  `game_ready` payloads keep worlds isolated while players in different worlds share the same
  server/peer table and global events/messages.
- **Switching**: client `request_world_switch(world_id, position = null)` sends `world_switch`
  `{world_id, position?}`; server validates the target, optional
  `world_switch_validator(peer, from_world_id, to_world_id, payload) -> bool`, removes the old
  observer, clears pending chunk requests and adds the observer on the target world. The client
  receives `world_changed` `{world_id, world, worlds, position, revision, game_ready,
  game_ready_meta, players, edits}`: it reconfigures its `VoxelWorld` (seed/size/radii),
  reloads content/chunks, imports the target journal into its edit buffer, updates players and
  starts requesting target-world chunks. Client API: `world_changed(info)` signal,
  `world_switch_rejected(reason, data)`, `get_active_world_id()`, `get_known_worlds()`. Server
  helpers: `switch_peer_world(peer, world_id, position = null)`,
  `peer_world_changed(peer, from, to)`, `get_local_player_world_id()` (an optional co-located
  local player defaults to the primary world; `switch_peer_world(LOCAL_PLAYER_ID, ...)` updates
  its table entry — the game manages its own local `VoxelWorld` node when switching it).
- `welcome` carries `world_id`, `worlds`, the active world's `world` config, `revision`,
  `game_ready` and `game_ready_meta`; `player_joined`/`player_state` entries include
  `world_id`; clients keep remote observers only for players in their active world.
- **World catalogue & selection**: server `get_world_info(id)` / `get_world_infos()` (id,
  seed, chunk_size, voxel_size, view/vertical radius, spawn); `welcome` and `world_changed`
  carry `worlds` + `world_infos`, client `get_world_infos()` / `get_world_info(id)` for
  selection UIs; `join_data.world_id` selects the initial world and `world_switch` changes it.
- **Multi-world saves**: `VoxelSaveStore.capture()` stores every registered world under
  `worlds: {world_id: {config, spawn, edits, revision, game_ready, game_ready_meta, meta}}`
  plus `default_world_id`/`active_world_id`; `get_world_summaries()`/`select_world()` drive
  world selection, `get_world_config()` builds worlds, `restore_world_into_server()` /
  `restore_all_worlds_into_server()` import journals/revisions/spawns/ready state per world.
  Legacy single-world saves normalize as one `default` world.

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
   `set_player_state` in authoritative mode, or by client `player_state` in the legacy mode).
   When the server process is embedded in a game with a local player it can
   also keep local observer `0`; a headless server usually keeps a low-priority persistent
   anchor observer (demo id `1000000` at spawn/lobby).
2. The server world streams the **union** of all observers (own priority, hysteresis,
   worker meshing, cross-chunk occlusion).
3. Chunk requests from each peer are queued per peer (deduped, max 512 pending). Every server
   tick drains up to `chunks_per_tick` (default 4) per peer as chunks become loaded. By
   default (`allow_remote_interest = true`) a request is valid if the chunk is in the world's
   current wanted union (so a client may also stream around remote players it renders); set
   `allow_remote_interest = false` to restrict each peer strictly to its own observer set.
   Requests wait up to 600 ticks for chunk supply/streaming and are dropped when unloaded.
4. `export_chunk_volume(coord)` sends ids/orientations/hash/revision in a reliable `chunk`
   payload; `chunk_sent(peer, coord)` fires for stats/hooks.

**Client side**:

1. `VoxelClient` binds to a `VoxelWorld` and connects `chunk_requested` to a pending queue
   (`request_chunk` after join; wanted chunks already pending at attach time are queued) and
   sends `chunk_request`s. The world itself only streams/meshes; it never generates chunks
   locally.
2. `welcome` applies authoritative world config (seed, chunk size, voxel size, radii), spawn
   and existing players; the server sends chunks on request: client calls
   `world.supply_chunk_volume(coord, ids, orientations)` (meshed locally with the shared
   occlusion cache, neighbour remeshes included).
3. `VoxelClient.auto_remote_observers` (default true) registers every remote player from
   `welcome`/`player_joined`/`player_state` as an extra observer with id = peer id, and removes
   it on `player_left`. This streams chunks around **each player** on the client too (own
   local observer 0 + remote players), keeping remote areas loaded even when the server's
   interest differs.
4. Client `send_message(kind, data, reliable=false)` sends unreliable input commands to the
   server's `message_received` signal; `send_player_state(state)` remains for
   client-authoritative games. Save requests carry no trusted player snapshot: the server uses
   its own player table.

### Server-authoritative player movement

The framework provides the transport hooks, not the physics (player rules stay in the game
layer):

- `VoxelServer.server_authoritative_players` (default `true`; set `false` only for legacy
  client-authoritative transport) ignores client `hello.position` hints and client
  `player_state` packets. The game owns each player's state and pushes it with
  `set_player_state(peer_id, state, broadcast_state = true, reliable = false)`: it merges the
  fields into the player table, moves the peer's stream observer (a co-located local player's
  streaming stays game-managed), broadcasts `player_state` to all authenticated clients
  including the owner and emits `player_state_updated`.
- `VoxelClient` routes its own `player_state` to `local_player_state_updated` /
  `get_local_player_state()` (never to the remote-player table or remote observers). Remote
  players still arrive through `player_joined` / `player_updated`.
- Input commands can use custom messages (`client.send_message("player_input", input, false)` →
  `server.message_received`) or any game-specific channel; `set_player_state` remains the only
  way to move an authoritative player.

The example game implements the full loop:

- `examples/mini_minecraft/mini_player_motion.gd`: shared sanitized input → `CharacterBody3D`
  step (movement axes clamped to the unit disc, finite yaw, bounded pitch, jump/sprint/walk,
  step-up, slopes, gravity). Local prediction and server bodies run the exact same step.
- `mini_server_player.gd` / `mini_server_players.gd`: one server-side body per player (collision
  layer 2, world mask 1) simulated in `_physics_process` on the authoritative `VoxelWorld`
  collisions; inputs come from `player_input` messages (or direct calls for a host's local
  player), are sanitized, and are ignored while the chunk under the body is not loaded.
  Authoritative states (`position`, `velocity`, `on_floor`, `yaw`, `pitch`, `third_person`)
  are pushed at 20 Hz through `set_player_state`. Server-side spawn/teleport/respawn uses
  `MiniServerPlayers.teleport_player` or the player state API — never a client position.
- `player.gd`: keeps responsive local prediction; `apply_server_state(state)` snaps on large
  divergence (> 2.5 m) and smoothly corrects small prediction errors (12/s) while continuing
  local simulation. The host process predicts the local player too and reconciles against the
  authoritative body's snapshots. Save requests and host saves read the authoritative player
  record, so client-side teleports/edits to the local player never reach a save.

### Server-side scripts (`VoxelScriptRunner`)

Scripted sequences run on the authoritative server and are replicated to every player via
`VoxelScriptRunner` (`runtime/scripting/voxel_script_runner.gd`): data-only timelines with
timed steps, game-registered actions, `started`/`step`/`finished` signals and reliable
`voxel_script` custom messages (`server.broadcast_message`) handled by clients through
`message_received("voxel_script", payload)`. In a host process, the local player receives the
same payloads through `runner.script_message`. Framework provides no concrete action; the
example registers `force_move` (server-side forced player paths moved by `MiniServerPlayers`
and visible everywhere through `player_state` broadcasts) and `camera` (client/host camera
shots + local control lock via `MiniCutsceneDirector`). See [SCRIPTS.md](SCRIPTS.md). Scripts
are server-only data in `mods/<game>/scripts/`.

### Events, players and game-ready

- Generator data (prefabs, generation profiles) lives in server-only `mods/`; clients only
  receive chunk volumes/edits and never need those server resources. Negative-Y chunks are
  streamed like any other vertical chunk.
- `VoxelServer.broadcast_event(name, data, sender=0)` emits `event_received` locally and sends
  `event` to authenticated clients; `VoxelClient.send_event(name, data)` is validated by the
  optional `event_policy(peer_id, name, data) -> bool` and relayed to all clients + the server
  signal. Clients emit `event_received(name, data, sender)`.
- Optional local player state (e.g. a listen-host game): `register_local_player(state)` +
  `set_local_player_state(state)` register/update table id `1` and broadcast only when fields
  change; late joiners receive it in `welcome.players`. A server without a local player simply
  has no entry for it.
- `mark_game_ready(meta)` stores readiness and broadcasts `game_ready`; late joiners get
  `game_ready` + `game_ready_meta` in `welcome`. In the demo, dedicated/host servers mark
  ready once the spawn prefab chunks (spawn room, physics course, trees/rocks generated by
  `MiniVoxelWorldGenerator`) are resident on the authoritative world.

### Save/load over multiplayer

- `VoxelSaveStore` (see [PROJECT_SKELETON.md](PROJECT_SKELETON.md)) captures the server's
  world config, primary player, journal edits and game metadata into JSON slots. Saves are
  written on the **authoritative server's** filesystem.
- Host: pause menu *Sauvegarder* writes locally from the server player record. Remote client:
  sends `save_game` `{slot}`; the server uses its own authoritative player state, writes the
  slot and broadcasts `save_result` `{ok, slot, edits, error}`. Dedicated servers handle the
  same `save_game` message.
- Loading always launches a fresh hidden local server with `--load-save <slot>` (or a
  dedicated program can be started with `--load-save`). The server loads the slot before
  world creation: world seed/sizes from the save, journal imported silently,
  saved player position used as default spawn + anchor; chunks loaded later replay player
  edits. Spawn room/course/trees/rocks are generated deterministically by the pass pipeline,
  so the journal only stores actual player edits; `structure_built` meta remains as a
  session/game-ready flag.

## Remaining work (not yet built)

- **Pack distribution**: HTTP requirement/download/update after `pack_hash_mismatch` with
  capability manifests, `client_hash`, zip transfer, atomic extraction, multi-pack layering.
- **Prediction/reconciliation**: server-authoritative movement with local prediction +
  reconciliation is implemented in the example game; client-side edit prediction/rejection
  messages and periodic chunk hash checks for divergence resync remain to do.
- **Server-side mods**: loading game GDScript outside data-only packs on dedicated servers
  with a capability/trust model. Current dedicated servers run the project's own main scene.
- **Delta compression/chunk batching** (varint/zstd, interest-based push subscriptions instead
  of request polling) and bandwidth accounting beyond `chunks_per_tick`.
- **Gameplay replication layer**: generic data-driven entities/interactions/UI/effects are
  still planned; current entity replication is the player table + custom messages/events.

## Tests

- `tests/multiplayer_test.gd` (61 checks): real ENet dedicated subprocess launched with
  `MiniServerLauncher` + two real client subprocesses at different positions (chunk streaming
  union + per-peer sets + remote-player auto observers, cross-player edit replication, events,
  player table, pack hash mismatch rejection, launcher cleanup); in-process server + local
  player (local observer 0 + peer observer, local direct edits, client edit intent, local
  player state, events, stats); world journal checks; multi-world dedicated server with default +
  dungeon worlds in parallel, per-world journal/cell isolation, and a client switching from
  dungeon to default (config, chunks, target journal transfer, post-switch edit) and the
  client world catalogue (`world_infos`); server-authoritative player-state transport
  (`server_authoritative_players` ignores hello position + client `player_state`,
  `set_player_state` updates table/observer, owner receives its state via
  `local_player_state_updated`, not duplicated as a remote player).
- `tests/save_load_test.gd` (60 checks): addon save store/journal replay, multi-world
  capture/selection/restore helpers, full demo solo flow (input-driven server-simulated
  movement, client teleport corrected by the server, authoritative save/load) with hidden
  `--load-save` server, and player-hosted main + real client subprocess (edit/geometry
  replication, remote proxies, server-side teleport + prediction convergence, host save from
  the authoritative player state).
- `tests/studio_test.gd` (59 checks): default main menu, Solo hidden multiplayer startup and
  pack-save restart of the local server.
