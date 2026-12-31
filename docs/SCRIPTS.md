# Server-side scripts (timelines, cutscenes, forced movement)

Games need scripted sequences that run on the **authoritative server** and are visible to
**every player**: cinematics, forced player movement, scripted spawns, doors, boss intros...
The framework provides the generic data-only script/timeline runner and its replication
bridge; concrete actions and gameplay meaning stay in the game layer.

## Framework: `VoxelScriptRunner` (`runtime/scripting/voxel_script_runner.gd`)

A small server-side timeline executor:

- **Data-only scripts** (`format: 1`): ordered timed steps with an arbitrary action name and
  parameter dictionary. `VoxelScriptRunner.normalize_script()` validates/normalizes;
  `register_script`, `load_script_file`, `load_script_dir` load definitions (typically
  server-only JSON in `mods/<game>/scripts/`).
- **Game-registered actions**: `register_action("force_move", callable)` etc. The addon ships
  **no concrete action**. Handler signature: `func(step: Dictionary, context: Dictionary)`.
- **Timeline execution**: `run_script(script_id, context = {}) -> int` returns a run id;
  steps fire when run time reaches `at` (sorted by `at`, ties keep list order); steps at
  `at = 0` fire synchronously inside `run_script`. Script `duration` defaults to the last
  `at` (must be `>=` last `at`). `stop_script(run_id)` / `stop_all()` stop cleanly.
- **Context**: script-level `"context"` defaults are merged with the invocation context
  (invocation wins), then enriched for handlers with `runner`, `run_id`, `script_id`,
  `elapsed`, `script`.
- **Signals**: `script_started`, `script_step`, `script_finished`, `script_error`
  (`unknown_action:<name>`, `unknown_script`...), and `script_message(payload)` carrying the
  exact payload emitted for replication.
- **Replication bridge**: assign `runner.server = voxel_server` (`auto_replicate = true` by
  default). Every lifecycle/step payload is broadcast as a reliable custom `voxel_script`
  message to all authenticated clients; clients receive it via
  `VoxelClient.message_received("voxel_script", payload)`. In a host process the local
  client/player gets the same payload through `runner.script_message`.
- `MESSAGE_KIND = "voxel_script"`; payload phases:
  - `started`: `{run_id, script_id, duration, context}`
  - `step`: `{run_id, script_id, step_index, at, action, params, duration?, context}`
  - `finished`: `{run_id, script_id, stopped?}`

```json
{
  "format": 1,
  "id": "spawn_cutscene",
  "name": "Spawn room tour",
  "context": {"lock_controls": true},
  "duration": 3.0,
  "steps": [
    {"at": 0.0, "action": "camera", "params": {"target": "all", "shots": [ ... ]}}
  ]
}
```

```gdscript
var runner := VoxelScriptRunner.new()
add_child(runner)
runner.server = voxel_server
runner.register_action("force_move", my_game_handler)
runner.load_script_dir("res://mods/my_game/scripts")
runner.run_script("spawn_cutscene", {"invoker": peer_id})
```

The framework never decides **what** an action does and never simulates physics: actions call
back into game code (server player simulation, world edits, game state, etc.). A script that
should be visible to everyone either:
- changes **authoritative replicated state** (e.g. player positions via
  `VoxelServer.set_player_state`, edits via the world/server journal), and/or
- triggers client-side presentation through the replicated `voxel_script` step payloads
  (camera paths, UI, sounds, animation triggers...).

## Example game implementation (`examples/mini_minecraft/`)

- `mini_server_scripts.gd` (`MiniServerScripts`): wraps `VoxelScriptRunner` on the host /
  dedicated server, loads `mods/mini_minecraft/scripts/*.json`, registers `force_move` and
  `camera`, resolves targets (`"all"`, `"invoker"`, peer id, array of ids) and is exposed by
  `main.run_server_script(script_id, context)` for game/server triggers.
- `mini_server_players.gd`: `force_move(peer_id, path, duration, yaw = null)` drives an
  authoritative `CharacterBody3D` along a polyline over `duration` (constant speed,
  server-side, ignoring client input/collisions); every step is published through the normal
  20 Hz `set_player_state` broadcast, so **all clients see the movement** (owner included,
  through prediction reconciliation; remote clients through proxies). `teleport_player`
  cancels an active forced path.
- `mini_cutscene_director.gd` (`MiniCutsceneDirector`): client-side visual handler (also used
  by the host for its local player) for `voxel_script` payloads:
  - `context.lock_controls = true` locks local player movement inputs from `started` to
    `finished` (`player.input_locked`, zero movement/jump/sprint in `get_input_state`);
  - `camera` steps with `shots: [{duration, from, to, look_from, look_to}]` override the
    player camera with a `CutsceneCamera` interpolating along each shot, then restore the
    player camera at `finished`.
- Demo scripts (server-only data):
  - `mods/mini_minecraft/scripts/spawn_cutscene.json` — 3 s camera fly-through of the spawn
    room, controls locked for all players.
  - `mods/mini_minecraft/scripts/forced_walk.json` — server-side forced walk of all players
    to `(2.5, 27.0)` with a tracking camera, controls locked.

Trigger from server/game logic (events, prefab markers, admin actions, tests):

```gdscript
main.run_server_script("spawn_cutscene", {"invoker": peer_id})
```

Only the authoritative server process calls it: in solo, that is the hidden server process;
in host mode, the host; on a dedicated server, the dedicated main loop. Clients must not run
scripts locally — they only receive the replicated payloads and authoritative state.

## Adding your own script actions

1. Write data-only JSON scripts (usually in `mods/<game>/scripts/`).
2. In your game layer, create a `VoxelScriptRunner` (or reuse the example wrapper), set
   `server`, load your scripts and call `register_action("my_action", handler)`.
3. In the handler, update authoritative game state (server simulation, `set_player_state`,
   `apply_edits`, game tables...) and/or rely on the replicated step payload for client
   presentation.
4. Clients handle `message_received("voxel_script", payload)` (camera/UI/audio/animation) and
   reconcile any authoritative state through the normal streams.

## Limits

- Timelines are server-clock time based (`at`/`duration`), no branching/loops/conditions in
  format 1; game handlers can trigger further scripts from callbacks if needed.
- The runner does not snapshot/cancel side effects from handlers; `stop_script` stops future
  steps and broadcasts `finished` (`stopped = true`) so clients can restore camera/controls.
- Late joiners do not receive already-running scripts; trigger scripts after players are
  ready or replay them explicitly.
- Script definitions live server-side (`mods/`); clients only need the replicated payload.
  Script authoring UI/editor is not implemented yet.
