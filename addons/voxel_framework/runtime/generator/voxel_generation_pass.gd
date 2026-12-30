class_name VoxelGenerationPass
extends RefCounted
## Base class for a world-generation pass. Add passes to a `VoxelGenerator`; they run in
## order on a shared `VoxelGenerationContext` (one per requested chunk). A pass can read the
## output of previous passes and write ids/orientations. Override `apply(context)` (or
## `generate(context)`, kept as an alias for convenience). Passes must be deterministic for
## a given world seed so structures that cross chunk borders match on every chunk.

var pass_name: String = "pass"
var enabled: bool = true


func apply(_context: VoxelGenerationContext) -> void:
	pass


## Optional alias so passes can implement either `apply` or `generate`.
func generate(context: VoxelGenerationContext) -> void:
	apply(context)


## Describes the pass for debugging / tooling.
func describe() -> Dictionary:
	return {"name": pass_name, "enabled": enabled, "class": get_script().resource_path.get_file() if get_script() != null else ""}
