# Extending content & the Voxel Creator

The framework is meant to be the shared base for several voxel games. Everything that is
generic lives in the addon; each game adds its own **content types** and **creator pages**
without touching the addon code. Packs remain **data-only** (JSON + PNG): game scripts hold
the schemas/pages, while the pack holds the content data.

The framework visual entity catalogue (`VoxelVisualKit`: `entity` content type + Studio page)
is built on this same API; see [VISUAL_CONTENT.md](VISUAL_CONTENT.md).

There are two extension levels:

1. **Custom content types** in `VoxelContentPack` — definitions stored as JSON files under a
   pack folder, with validation, optional runtime builder, snapshot output, hash/zip support
   and generic CRUD helpers (works from code and from the creator).
2. **Custom creator pages** in `VoxelCreator` / `VoxelStudio` — either a declarative
   `VoxelCreatorSchemaPage` (document-bar « Ouvrir … » menu + form generated from a field schema) or a full custom
   `VoxelCreatorPage` subclass with its own UI/preview.

A complete working example ships in the demo game:
[`examples/mini_minecraft/mini_game_content.gd`](../examples/mini_minecraft/mini_game_content.gd) registers a data-only
**Biome** content type and its **Biomes** page (`VoxelCreatorSchemaPage`) in the studio.

![Custom Biomes page in Voxel Studio](screenshots/studio-biomes.png)

---

## 1. Custom content types (`VoxelContentPack`)

Built-in types (`shape`, `voxel`, `part`, `model`, `animation`) and game-defined types share
the same generic API.

```gdscript
var pack := VoxelContentPack.load_or_create()
pack.register_content_type({
    "id": "biome",                 # unique type id (not a built-in id)
    "folder": "biomes",            # subfolder in the pack (default: "<id>s")
    "label": "Biome",              # singular display label (validation prefixes)
    "plural": "Biomes",
    "description": "Optional text",
    "validate": func(data: Dictionary, pack: VoxelContentPack, id: String) -> Array:
        var errors: Array = []
        if str(data.get("name", "")).strip_edges() == "":
            errors.append("Le nom est obligatoire.")
        return errors,
    "build": func(pack: VoxelContentPack, id: String, data: Dictionary):
        return {"id": id, "temperature": float(data.get("temperature", 0.0))},
})
```

| Schema key | Role |
| --- | --- |
| `id` | Required, unique, no spaces/slashes, cannot override a built-in type id. |
| `folder` | Pack subfolder (relative path, no `..`, cannot collide with built-in folders). Default `<id>s`. |
| `label` / `plural` | Display names used in validation messages and schema pages. |
| `validate` | `Callable(data, pack, id) -> String \| Array[String]`. Called by `pack.validate()`, `validate_content_type()`, `validate_content_entry()` and the creator status. |
| `build` | `Callable(pack, id, data) -> Variant`. Called by `build_content()` and `pack.build_snapshot(true)["custom"][type][id]`. If omitted, definitions are deep-copied. |

### Generic API

```gdscript
# Registration / metadata
pack.register_content_type(schema)        # bool
pack.unregister_content_type("biome")     # bool
pack.has_content_type("biome")            # bool (built-ins included)
pack.get_content_type_ids()               # Array (built-ins first, then custom)
pack.get_content_type_schema(type_id)     # Dictionary

# Definitions (live dictionary, one JSON file per id)
var defs := pack.get_content_defs("biome")
var def := pack.get_content_def("biome", "meadow")
pack.has_content("biome", "meadow")

var id := pack.create_content("biome", "biome", {"name": "Prairie", "temperature": 0.4})
pack.set_content_def("biome", "meadow", {...})
var copy_id := pack.duplicate_content("biome", "meadow", "copie")
pack.delete_content("biome", "meadow")
pack.next_content_id("biome", "biome")

# Validation / runtime values
pack.validate()                            # includes custom types with "Biome id : ..." prefixes
pack.validate_content_type("biome")
pack.validate_content_entry("biome", "meadow")
pack.build_content("biome", "meadow")      # custom builder result (or deep copy)
pack.build_snapshot(true)["custom"]["biome"]["meadow"]

# Generic files in the pack (included in content_hash() and export_zip())
pack.write_json_file("extra/config.json", {"hello": "world"})
pack.read_json_file("extra/config.json")
pack.write_png_file("textures/custom_icon.png", image)
```

- `save()` writes `<pack>/<folder>/<id>.json` for every registered type and removes JSON files
  of deleted entries. Folders are created automatically.
- `load_dir()` reads folders of types registered before the call; `register_content_type()`
  reads the folder immediately if the pack is already loaded (registration after
  `load_or_create()` works).
- `content_hash()` and `export_zip()` include every file in the pack folder, so custom
  folders/assets automatically participate in hashing, zip export and future network pack
  distribution.
- `validate_content_entry()` returns unprefixed messages for the selected entry; schema pages
  display them live.
- `build_content()` returns C++ resources for built-in types (`shape` → `VoxelShape`,
  `part` → `VoxelModelPart`, `model` → `VoxelModel`, `animation` → `VoxelAnimation`) and the
  custom `build` callable result (or a deep copy) for custom types.
- Built-in dictionary fields (`shape_defs`, `voxel_defs`, `part_defs`, `model_defs`,
  `anim_defs`) remain available and unchanged; `get_content_defs("voxel")` returns the same
  live `voxel_defs` dictionary.

---

## 2. Custom creator pages (`VoxelCreator` / `VoxelStudio`)

Pages are registered with a descriptor. Built-in pages use the same registry (orders `0..4`),
custom pages sort after them by `order` then registration order.

```gdscript
creator.register_page({
    "id": "biomes",              # unique page id, cannot be a built-in id
    "title": "Biomes",           # tab label
    "script": VoxelCreatorSchemaPage,   # Script/class OR path string
    # or "factory": func(spec): return my_page_control
    "config": {...},             # optional, passed to configure(config)
    "order": 20,                 # optional, default 100+
    "tooltip": "Optional tab tooltip",
    "group": "world",            # optional nav group id (default "game")
    "group_title": "Monde",      # optional group label (first non-empty wins)
    "group_order": 30,           # optional group order (lower comes first)
})
creator.unregister_page("biomes")  # built-ins are protected
creator.get_page_ids()             # sorted Array[String]
creator.get_page_specs()           # public descriptor metadata (id, title, order, builtin, group…)
creator.get_page_groups()          # ordered groups: [{id, title, order, pages: [{id, title, tooltip}]}]
```

- Creator pages are displayed in a **grouped navigation bar** in the creator header: each
  group renders as a direct button when it contains a single page, or as a compact menu
  (radio-checked list of its pages + active page title next to it) when it contains several.
  This avoids truncated horizontal tab strips when a game registers many pages. Built-in
  pages (and the visual entity catalogue page) live in the `assets` / **Visuels** group
  (order 40); custom pages without `group` join the `game` / **Jeu** group (order 100).
  Pick `group_order` values that leave room for built-ins (e.g. 0/10/20/30 before 40).

- `VoxelCreator.register_page(spec)` works before or after `setup(pack)`, and before or after
  `_ready()`. Invalid/duplicate descriptors return `false`; `pages_changed` is emitted.
- The default creator remains the seven built-in pages (Matériaux, Forme, Collision, Voxel, Partie, Modèle, Animation), grouped under **Visuels**. Custom pages
  appear as grouped entries in the creator header (`Visuels ▾ | Monde ▾ | …`), with the
  active page title displayed next to the groups. Single-page groups are direct buttons;
  multi-page groups open a menu. The header never overflows: no horizontal tab strip is
  needed, so the inspector and action buttons stay inside the viewport.
- In a studio-enabled game, register pages once at startup on the studio instead:

```gdscript
studio.register_content_page(spec)    # bool — stored and applied to the content document
studio.unregister_content_page("biomes")
studio.get_custom_content_page_ids()
```

  `register_content_page` can be called before `setup()`/`open_studio()` (applied when the pack
  document is created) or after (applied to the live embedded creator immediately). A custom
  page lives inside the content document tab; saving it uses the normal pack save flow
  (`pack_saved` → host reloads world/snapshot, open prefab documents update).
- `VoxelCreator.save_pack()` persists all pack data including custom folders; the creator
  validation badge includes custom validators because it calls `pack.validate()`.

### `VoxelCreatorPage` base class

```gdscript
class_name MyGamePage
extends VoxelCreatorPage

var _list: VBoxContainer
var _entries: Dictionary = {}

func prepare_pack(p_pack: VoxelContentPack) -> void:
    # Called whenever a pack is bound, before validation/page open.
    if not p_pack.has_content_type("item"):
        p_pack.register_content_type({...})

func _build_page() -> void:
    var layout := make_standard_layout(360)
    var bar := preload("res://addons/voxel_framework/runtime/creator/document_bar.gd").new()
    layout["center_box"].add_child(bar)
    bar.setup("Ouvrir un item", Callable(self, "_open_items"), Callable(self, "_current_id"), [
        {"id": "new", "icon": "new", "tooltip": "Nouvel item", "callback": Callable(self, "_on_new")},
    ])
    layout["center_box"].add_child(preview_host)   # your preview or placeholder
    layout["right"].add_child(VoxelCreatorUi.muted("Sélectionnez un item."))

func refresh() -> void:
    pass   # the document bar reads entries from _open_items() when opened

func on_shown() -> void:
    pass
```

Lifecycle:

- `configure(config)` — receives descriptor `config` (base stores it in `page_config`).
- `prepare_pack(pack)` — called for every page on `setup(pack)` / registration with a pack;
  register custom content types here so they are validated before the page is opened.
- `setup(pack, creator)` — called on `open_page()`; calls `_build_page()` once then `refresh()`.
- `refresh()` — sync UI with pack; called on every open (and `prepare_pack`/`refresh` on pack
  reload).
- `on_shown()` / `on_hidden()` — tab activation hooks.
- `page_id`, `pack`, `creator`, `page_config`, `is_built` — context properties.
- `notify_changed(message, mark_dirty = true)` — forwards to `VoxelCreator.notify_changed()`
  (updates top-bar message, validation badge, dirty marker and `dirty_changed`). Remember to
  call `pack.invalidate()` after changing its data.
- `open_page(id)` — jump to another creator page.
- `make_standard_layout(right_width = 340)` — standard viewport-first 2-column layout (no left
  list panel): `{root, center_panel, center_box, right, right_panel}` using the Slate & Cyan
  theme. Put a `VoxelDocumentBar` at the top of `center_box` for the **« Ouvrir … »** menu
  and icon-only document actions; `right` is the scrollable inspector.
- Shared widgets: `VoxelCreatorUi` (`panel`, `button`, `line_edit`, `spin`, `option`, `scroll`,
  `list_button`, `section`, `muted`, `vec3_row`, `color_row`, `clear`, …) and
  `VoxelPreviewStage` for 3D previews.

Duck-typed pages (a plain `Control` script with `setup(pack, creator)` and optional
`on_shown()` / `on_hidden()` / `prepare_pack()` / `configure()`) are also accepted through
`"script"` or `"factory"`; extending `VoxelCreatorPage` is recommended.

---

## 3. Declarative schema page (`VoxelCreatorSchemaPage`)

For ordinary CRUD content (items, recipes, biomes, entities, dialogue entries, loot tables…)
you write **no UI code**: describe fields and the page generates the document-bar **« Ouvrir … »**
menu, CRUD icon buttons, inspector form, validation badge, preview host and JSON persistence.
Field types include `string`, `text`, `int`, `float`, `bool`, `color`, `vec3`, `option`,
`content_ref` and `map` (free string key → value dictionary rows, e.g. entity animations).

```gdscript
studio.register_content_page({
    "id": "biomes",
    "title": "Biomes",
    "script": VoxelCreatorSchemaPage,
    "config": {
        "content": {                       # auto-registered on the pack by the page
            "id": "biome",
            "folder": "biomes",
            "label": "Biome",
            "plural": "Biomes",
            "validate": func(data, pack, id): return validate_biome(data, pack),
            "build": func(pack, id, data): return {...},
        },
        # ... or "content_type": "biome" to bind to an already registered type
        "fields": [
            {"key": "temperature", "label": "Température", "type": "float",
             "min": -1.0, "max": 1.0, "step": 0.05, "default": 0.4},
            {"key": "weather", "label": "Météo", "type": "option",
             "choices": [{"id": "clear", "label": "Dégagé"}, {"id": "rain", "label": "Pluie"}],
             "default": "clear"},
            {"key": "surface_voxel", "label": "Voxel de surface", "type": "content_ref",
             "content": "voxel", "default": "grass"},
            {"key": "grass_tint", "label": "Teinte", "type": "color", "default": [0.42, 0.72, 0.35, 1.0]},
            {"key": "tree_density", "label": "Arbres", "type": "int", "min": 0, "max": 64, "default": 12},
            {"key": "hostile", "label": "Hostile", "type": "bool", "default": false},
            {"key": "description", "label": "Description", "type": "text", "default": ""},
        ],
        "hint": "Texte d'aide dans le panneau de gauche.",
        "default_name": "Nouveau biome",
        "id_prefix": "biome",
        "preview": func(page, id, data) -> Control:
            return build_my_preview_control(page, id, data),
    },
})
```

An automatic **name** field is prepended unless `fields` already declares `key: "name"` or
`hide_name: true` is set. Use `section` on a field to insert a section header before it,
`hint` for help text, and `new_defaults` to merge extra defaults when creating an entry.

| Field `type` | Control | Stored JSON value |
| --- | --- | --- |
| `string` (default) | `LineEdit` | string |
| `text` | multiline `TextEdit` | string |
| `int` | `SpinBox` (`min`, `max`, `step`) | int (JSON number) |
| `float` | `SpinBox` (`min`, `max`, `step`, `decimals`, `prefix`, `suffix`) | float |
| `bool` | `CheckBox` | bool |
| `color` | `ColorPickerButton` (`alpha`) | RGBA array `[r,g,b,a]` |
| `vec3` | 3 `SpinBox` (`min`, `max`, `step`) | XYZ array `[x,y,z]` |
| `option` | `OptionButton` (`choices`) | string id |
| `content_ref` | `OptionButton` listing another type (`content`, default `"voxel"`; built-in or custom) | string id (or `""`), stale ids stay visible and can be flagged by the validator |

Page API for games/tests: `get_selected_id()`, `select_entry(id)`, `set_field_value(key, value)`,
`refresh()`, `refresh_preview()`, `_on_new()`, `_on_duplicate()`, `_on_delete()`; signals
`selection_changed(id)` and `data_changed(id, data)`. `preview` is rebuilt on selection and
field edits; return any `Control` (for example a panel of labels or a custom preview widget).
The page disables the form when the type is empty and shows live per-entry validation errors.

---

## 4. Consuming custom content at runtime

Custom content stays data-only in the pack; games decide how to turn it into gameplay data:

```gdscript
# At startup (in the game script, after loading the pack):
pack.register_content_type(biome_schema)
var biomes_defs := pack.get_content_defs("biome")

# Per definition / whole snapshot (built callable or deep copy):
var biome := pack.build_content("biome", "meadow")
var snapshot := pack.build_snapshot(true)
var all_biomes: Dictionary = snapshot.get("custom", {}).get("biome", {})
```

When the player saves the pack from the creator/studio, `VoxelStudio` emits `pack_saved`; the
host game reloads its world/registry and calls `studio.on_pack_reloaded(pack, snapshot)` as
usual. Custom pages stay registered and receive the new pack on their next setup/refresh;
custom folders are saved and hashed with the rest of the pack.

> Note: `VoxelContentPack.load_or_create()` replaces the working copy when the bundled starter
> pack version is newer than the working copy (existing framework behaviour). A game that
> wants durable custom content across starter-pack upgrades should either ship it through its
> own `seed_dir`/pack version or re-seed defaults from code, as the demo does for biomes.

---

## Translations (key mode)

The framework ships a generic, data-only translation catalog: `VoxelTranslations`, available
as `pack.translations`. Locale files live in `<pack>/locales/<locale>.json` (for example
`locales/fr.json` and `locales/en.json`) and map a translation key to a formatted string:

```json
{
  "content.ability.ember_spit.name": "Crachat de braise",
  "ability.ember_spit.description": "À l'impact : inflige {0} dégâts magiques, puis applique {1} pendant {2} tours."
}
```

- Templates use std::format-style positional placeholders `{0}`, `{1}`, ... (`{{`/`}}` escape
  literal braces). `VoxelTranslations.format_template(template, args)` renders them;
  `format_key(key, locale, args)` resolves a key and formats it; `resolve(key, locale)`
  returns the key itself when the translation is empty.
- `ensure_key(key)` / `ensure_keys(keys)` add missing keys with an empty value to every
  locale catalog and write the files. `set_translation(key, locale, text)` edits a value
  programmatically (`seed_from_dir("res://game/locales")` merges seed translations).
- When `VoxelTranslations.key_mode = true` (set by the game layer), `pack.save()` scans the
  pack for referenced display keys (built-in top-level `name`, custom top-level
  `name`/`description`, recursive `*_key` strings) and auto-adds any missing key to all
  locale files. With key mode off (default), content names stay raw display strings and no
  locale files are created.
- `pack.content_display_name(def, fallback_id, locale)` resolves custom `name_key` entries
  and built-in/schema `name` translation keys for creator labels, menus, references and
  previews. `pack.make_content_display_key(type, id, field, fallback, copy_from_key)` /
  `make_content_display_name(type, id, fallback, copy_from_key)` generate
  `content.<type>.<id>.<field>` keys for new or duplicated built-in/schema entries in key
  mode (copying translations from an existing key on duplicate) and ensure them in every
  locale file; `ensure_display_name_key(value)` does the same for an edited key.

---

## 5. Demo example

`examples/mini_minecraft/main.gd` calls:

```gdscript
MiniVoxelContent.install(pack, studio)
```

`examples/mini_minecraft/mini_game_content.gd` then:

- registers the data-only `biome` content type (`folder: "biomes"`, validator checking name,
  temperature/humidity ranges, tree density, surface voxel existence and weather),
- seeds three example biomes (`meadow`, `forest`, `desert`) when the type is empty,
- registers a custom `Biomes` page using `VoxelCreatorSchemaPage` with fields for temperature,
  humidity, weather, surface voxel reference, grass tint, tree density, hostility and
  description, plus a custom preview panel.

These biomes are consumed by the example generator's `MiniBiomePass`: climate noise fields
(`temperature`/`humidity` from `mods/mini_minecraft/generation/mini_meadow.json`) select the
closest biome per column, the biome's `surface_voxel` replaces the generated surface, and its
`tree_density` scales tree scatter probability (`chance_column_key = "biome_tree_density"`).
Editing a biome and saving the pack changes the generated world (solo restarts the hidden
server; host clears the generator column cache and reloads its chunks).

Add your own game content the same way: one schema + one page registration, no addon changes.
