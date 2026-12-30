#include "voxel_world.hpp"

#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <limits>
#include <utility>

#include <godot_cpp/core/class_db.hpp>

namespace vx
{
	namespace
	{
		[[nodiscard]] double now_ms() noexcept
		{
			return std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now().time_since_epoch()).count();
		}

		[[nodiscard]] int floor_div(int value, int divisor) noexcept
		{
			int quotient = value / divisor;
			const int remainder = value % divisor;
			if (remainder != 0 && ((remainder < 0) != (divisor < 0)))
			{
				--quotient;
			}
			return quotient;
		}

		[[nodiscard]] std::uint64_t mix64(std::uint64_t value) noexcept
		{
			value += 0x9e3779b97f4a7c15ull;
			value = (value ^ (value >> 30)) * 0xbf58476d1ce4e5b9ull;
			value = (value ^ (value >> 27)) * 0x94d049bb133111ebull;
			return value ^ (value >> 31);
		}

		[[nodiscard]] float hash_unit(int x, int z, int seed) noexcept
		{
			const std::uint64_t h = mix64(
				static_cast<std::uint64_t>(static_cast<std::uint32_t>(seed)) * 0x9e3779b97f4a7c15ull ^
				static_cast<std::uint64_t>(static_cast<std::uint32_t>(x)) * 0xbf58476d1ce4e5b9ull ^
				static_cast<std::uint64_t>(static_cast<std::uint32_t>(z)) * 0x94d049bb133111ebull);
			return static_cast<float>((h >> 40) & 0xffffff) / 16777216.0f;
		}

		[[nodiscard]] float value_noise(float x, float z, int seed) noexcept
		{
			const int ix = static_cast<int>(std::floor(x));
			const int iz = static_cast<int>(std::floor(z));
			const float fx = x - static_cast<float>(ix);
			const float fz = z - static_cast<float>(iz);
			const float ux = fx * fx * (3.0f - 2.0f * fx);
			const float uz = fz * fz * (3.0f - 2.0f * fz);
			const float a = hash_unit(ix, iz, seed);
			const float b = hash_unit(ix + 1, iz, seed);
			const float c = hash_unit(ix, iz + 1, seed);
			const float d = hash_unit(ix + 1, iz + 1, seed);
			return (a + (b - a) * ux) + ((c + (d - c) * ux) - (a + (b - a) * ux)) * uz;
		}

		[[nodiscard]] TerrainProfile default_terrain_profile()
		{
			TerrainProfile profile;
			profile.octaves = {
				{0.035f, 0.65f, 0.0f, 0.0f, 0},
				{0.085f, 0.25f, 13.7f, -4.1f, 17},
				{0.19f, 0.10f, -3.3f, 9.2f, 41},
			};
			return profile;
		}

		[[nodiscard]] bool in_plateau(const TerrainProfile &profile, int x, int z) noexcept
		{
			return profile.plateau_enabled &&
				   x >= profile.plateau_min_x && x <= profile.plateau_max_x &&
				   z >= profile.plateau_min_z && z <= profile.plateau_max_z;
		}

		[[nodiscard]] bool in_plateau_tree_margin(const TerrainProfile &profile, int x, int z) noexcept
		{
			if (!profile.plateau_enabled)
			{
				return false;
			}
			return x >= profile.plateau_min_x - profile.plateau_tree_margin && x <= profile.plateau_max_x + profile.plateau_tree_margin &&
				   z >= profile.plateau_min_z - profile.plateau_tree_margin && z <= profile.plateau_max_z + profile.plateau_tree_margin;
		}

		[[nodiscard]] int terrain_height(const TerrainProfile &profile, int world_x, int world_z, int seed) noexcept
		{
			if (in_plateau(profile, world_x, world_z))
			{
				return profile.plateau_top;
			}
			float noise = 0.0f;
			for (const NoiseOctave &octave : profile.octaves)
			{
				noise += value_noise(
						static_cast<float>(world_x) * octave.frequency + octave.offset_x,
						static_cast<float>(world_z) * octave.frequency + octave.offset_y,
						seed + octave.seed_offset) *
						 octave.weight;
			}
			const int height = static_cast<int>(std::round(profile.base_height + noise * profile.amplitude));
			return std::clamp(height, profile.min_height, profile.max_height);
		}

		[[nodiscard]] godot::Dictionary sub_dict(const godot::Dictionary &parent, const char *key)
		{
			if (!parent.has(key))
			{
				return {};
			}
			const godot::Variant value = parent[key];
			return value.get_type() == godot::Variant::DICTIONARY ? godot::Dictionary(value) : godot::Dictionary();
		}

		[[nodiscard]] bool read_array(const godot::Dictionary &parent, const char *key, godot::Array &out)
		{
			if (!parent.has(key))
			{
				return false;
			}
			const godot::Variant value = parent[key];
			if (value.get_type() != godot::Variant::ARRAY)
			{
				return false;
			}
			out = godot::Array(value);
			return true;
		}

		[[nodiscard]] float read_float(const godot::Dictionary &dict, const char *key, float fallback)
		{
			if (dict.has(key))
			{
				const godot::Variant value = dict[key];
				if (value.get_type() == godot::Variant::FLOAT || value.get_type() == godot::Variant::INT)
				{
					return static_cast<float>(value);
				}
			}
			return fallback;
		}

		[[nodiscard]] int read_int(const godot::Dictionary &dict, const char *key, int fallback)
		{
			if (dict.has(key))
			{
				const godot::Variant value = dict[key];
				if (value.get_type() == godot::Variant::FLOAT || value.get_type() == godot::Variant::INT)
				{
					return static_cast<int>(std::llround(static_cast<double>(value)));
				}
			}
			return fallback;
		}

		[[nodiscard]] bool read_bool(const godot::Dictionary &dict, const char *key, bool fallback)
		{
			if (dict.has(key))
			{
				const godot::Variant value = dict[key];
				if (value.get_type() == godot::Variant::BOOL)
				{
					return static_cast<bool>(value);
				}
			}
			return fallback;
		}

		[[nodiscard]] godot::Vector3 floor_vec(const godot::Vector3 &v) noexcept
		{
			return {std::floor(v.x), std::floor(v.y), std::floor(v.z)};
		}
	}

	TerrainProfile VoxelWorld::_parse_terrain_profile(const godot::Dictionary &config)
	{
		TerrainProfile profile = default_terrain_profile();
		const godot::Dictionary height = sub_dict(config, "height");
		profile.base_height = read_float(height, "base", profile.base_height);
		profile.amplitude = read_float(height, "amplitude", profile.amplitude);
		profile.min_height = read_int(height, "min", profile.min_height);
		profile.max_height = read_int(height, "max", profile.max_height);
		profile.cutoff_y = read_int(height, "cutoff_y", profile.cutoff_y);
		if (profile.max_height < profile.min_height)
		{
			profile.max_height = profile.min_height;
		}
		if (profile.amplitude < 0.0f)
		{
			profile.amplitude = 0.0f;
		}
		godot::Array octave_values;
		if (read_array(height, "octaves", octave_values))
		{
			profile.octaves.clear();
			for (int64_t i = 0; i < octave_values.size(); ++i)
			{
				if (octave_values[i].get_type() != godot::Variant::DICTIONARY)
				{
					continue;
				}
				const godot::Dictionary octave_dict = octave_values[i];
				NoiseOctave octave;
				octave.frequency = read_float(octave_dict, "frequency", 0.05f);
				octave.weight = read_float(octave_dict, "weight", 1.0f);
				octave.seed_offset = read_int(octave_dict, "seed_offset", 0);
				godot::Array offset_values;
				if (read_array(octave_dict, "offset", offset_values) && offset_values.size() >= 2)
				{
					const godot::Variant ox = offset_values[0];
					const godot::Variant oz = offset_values[1];
					if ((ox.get_type() == godot::Variant::FLOAT || ox.get_type() == godot::Variant::INT) &&
						(oz.get_type() == godot::Variant::FLOAT || oz.get_type() == godot::Variant::INT))
					{
						octave.offset_x = static_cast<float>(ox);
						octave.offset_y = static_cast<float>(oz);
					}
				}
				profile.octaves.push_back(octave);
			}
		}
		const godot::Dictionary layers = sub_dict(config, "layers");
		profile.layer_surface = read_int(layers, "surface", profile.layer_surface);
		profile.layer_subsurface = read_int(layers, "subsurface", profile.layer_subsurface);
		profile.layer_fill = read_int(layers, "fill", profile.layer_fill);
		profile.subsurface_depth = std::max(0, read_int(layers, "subsurface_depth", profile.subsurface_depth));
		const godot::Dictionary trees = sub_dict(config, "trees");
		profile.trees_enabled = read_bool(trees, "enabled", profile.trees_enabled);
		profile.tree_density = std::max(1, read_int(trees, "density", profile.tree_density));
		profile.tree_min_surface = read_int(trees, "min_surface_height", profile.tree_min_surface);
		profile.tree_trunk_min = std::max(1, read_int(trees, "trunk_min", profile.tree_trunk_min));
		profile.tree_trunk_max = std::max(profile.tree_trunk_min, read_int(trees, "trunk_max", profile.tree_trunk_max));
		profile.tree_trunk_id = read_int(trees, "trunk", profile.tree_trunk_id);
		profile.tree_leaf_id = read_int(trees, "leaves", profile.tree_leaf_id);
		const godot::Dictionary plateau = sub_dict(config, "plateau");
		profile.plateau_enabled = read_bool(plateau, "enabled", profile.plateau_enabled);
		profile.plateau_min_x = read_int(plateau, "min_x", profile.plateau_min_x);
		profile.plateau_max_x = read_int(plateau, "max_x", profile.plateau_max_x);
		profile.plateau_min_z = read_int(plateau, "min_z", profile.plateau_min_z);
		profile.plateau_max_z = read_int(plateau, "max_z", profile.plateau_max_z);
		profile.plateau_top = read_int(plateau, "top", profile.plateau_top);
		profile.plateau_tree_margin = std::max(0, read_int(plateau, "tree_margin", profile.plateau_tree_margin));
		return profile;
	}

	godot::Dictionary VoxelWorld::_terrain_profile_to_dict(const TerrainProfile &profile)
	{
		godot::Dictionary result;
		godot::Dictionary height;
		height["base"] = profile.base_height;
		height["amplitude"] = profile.amplitude;
		height["min"] = profile.min_height;
		height["max"] = profile.max_height;
		height["cutoff_y"] = profile.cutoff_y;
		godot::Array octaves;
		for (const NoiseOctave &octave : profile.octaves)
		{
			godot::Dictionary entry;
			entry["frequency"] = octave.frequency;
			entry["weight"] = octave.weight;
			entry["seed_offset"] = octave.seed_offset;
			godot::Array offset;
			offset.push_back(octave.offset_x);
			offset.push_back(octave.offset_y);
			entry["offset"] = offset;
			octaves.append(entry);
		}
		height["octaves"] = octaves;
		result["height"] = height;
		godot::Dictionary layers;
		layers["surface"] = profile.layer_surface;
		layers["subsurface"] = profile.layer_subsurface;
		layers["fill"] = profile.layer_fill;
		layers["subsurface_depth"] = profile.subsurface_depth;
		result["layers"] = layers;
		godot::Dictionary trees;
		trees["enabled"] = profile.trees_enabled;
		trees["density"] = profile.tree_density;
		trees["min_surface_height"] = profile.tree_min_surface;
		trees["trunk_min"] = profile.tree_trunk_min;
		trees["trunk_max"] = profile.tree_trunk_max;
		trees["trunk"] = profile.tree_trunk_id;
		trees["leaves"] = profile.tree_leaf_id;
		result["trees"] = trees;
		godot::Dictionary plateau;
		plateau["enabled"] = profile.plateau_enabled;
		plateau["min_x"] = profile.plateau_min_x;
		plateau["max_x"] = profile.plateau_max_x;
		plateau["min_z"] = profile.plateau_min_z;
		plateau["max_z"] = profile.plateau_max_z;
		plateau["top"] = profile.plateau_top;
		plateau["tree_margin"] = profile.plateau_tree_margin;
		result["plateau"] = plateau;
		return result;
	}

	VoxelWorld::VoxelWorld()
	{
		_terrain_profile = _parse_terrain_profile(godot::Dictionary());
		_worker_terrain_profile = _terrain_profile;
	}

	void VoxelWorld::_bind_methods()
	{
		godot::ClassDB::bind_method(godot::D_METHOD("set_registry", "registry"), &VoxelWorld::set_registry);
		godot::ClassDB::bind_method(godot::D_METHOD("get_registry"), &VoxelWorld::get_registry);
		ADD_PROPERTY(godot::PropertyInfo(godot::Variant::OBJECT, "registry", godot::PROPERTY_HINT_RESOURCE_TYPE, "VoxelRegistry"), "set_registry", "get_registry");

		godot::ClassDB::bind_method(godot::D_METHOD("set_seed", "seed"), &VoxelWorld::set_seed);
		godot::ClassDB::bind_method(godot::D_METHOD("get_seed"), &VoxelWorld::get_seed);
		ADD_PROPERTY(godot::PropertyInfo(godot::Variant::INT, "seed"), "set_seed", "get_seed");

		godot::ClassDB::bind_method(godot::D_METHOD("set_voxel_size", "size"), &VoxelWorld::set_voxel_size);
		godot::ClassDB::bind_method(godot::D_METHOD("get_voxel_size"), &VoxelWorld::get_voxel_size);
		ADD_PROPERTY(godot::PropertyInfo(godot::Variant::FLOAT, "voxel_size"), "set_voxel_size", "get_voxel_size");

		godot::ClassDB::bind_method(godot::D_METHOD("set_chunk_size", "size"), &VoxelWorld::set_chunk_size);
		godot::ClassDB::bind_method(godot::D_METHOD("get_chunk_size"), &VoxelWorld::get_chunk_size);
		ADD_PROPERTY(godot::PropertyInfo(godot::Variant::INT, "chunk_size"), "set_chunk_size", "get_chunk_size");

		godot::ClassDB::bind_method(godot::D_METHOD("set_view_distance", "distance"), &VoxelWorld::set_view_distance);
		godot::ClassDB::bind_method(godot::D_METHOD("get_view_distance"), &VoxelWorld::get_view_distance);
		ADD_PROPERTY(godot::PropertyInfo(godot::Variant::INT, "view_distance"), "set_view_distance", "get_view_distance");

		godot::ClassDB::bind_method(godot::D_METHOD("set_vertical_radius", "radius"), &VoxelWorld::set_vertical_radius);
		godot::ClassDB::bind_method(godot::D_METHOD("get_vertical_radius"), &VoxelWorld::get_vertical_radius);
		ADD_PROPERTY(godot::PropertyInfo(godot::Variant::INT, "vertical_radius"), "set_vertical_radius", "get_vertical_radius");

		godot::ClassDB::bind_method(godot::D_METHOD("set_stream_priority", "priority"), &VoxelWorld::set_stream_priority);
		godot::ClassDB::bind_method(godot::D_METHOD("get_stream_priority"), &VoxelWorld::get_stream_priority);
		ADD_PROPERTY(godot::PropertyInfo(godot::Variant::INT, "stream_priority"), "set_stream_priority", "get_stream_priority");

		godot::ClassDB::bind_method(godot::D_METHOD("set_worker_threads", "threads"), &VoxelWorld::set_worker_threads);
		godot::ClassDB::bind_method(godot::D_METHOD("get_worker_threads"), &VoxelWorld::get_worker_threads);
		ADD_PROPERTY(godot::PropertyInfo(godot::Variant::INT, "worker_threads"), "set_worker_threads", "get_worker_threads");

		godot::ClassDB::bind_method(godot::D_METHOD("set_stream_center", "center"), &VoxelWorld::set_stream_center);
		godot::ClassDB::bind_method(godot::D_METHOD("get_stream_center"), &VoxelWorld::get_stream_center);
		ADD_PROPERTY(godot::PropertyInfo(godot::Variant::VECTOR3, "stream_center"), "set_stream_center", "get_stream_center");

		godot::ClassDB::bind_method(godot::D_METHOD("set_stream_target", "path"), &VoxelWorld::set_stream_target);
		godot::ClassDB::bind_method(godot::D_METHOD("get_stream_target"), &VoxelWorld::get_stream_target);
		ADD_PROPERTY(godot::PropertyInfo(godot::Variant::NODE_PATH, "stream_target"), "set_stream_target", "get_stream_target");

		godot::ClassDB::bind_method(godot::D_METHOD("set_terrain_profile", "profile"), &VoxelWorld::set_terrain_profile);
		godot::ClassDB::bind_method(godot::D_METHOD("get_terrain_profile"), &VoxelWorld::get_terrain_profile);
		ADD_PROPERTY(godot::PropertyInfo(godot::Variant::DICTIONARY, "terrain_profile"), "set_terrain_profile", "get_terrain_profile");

		godot::ClassDB::bind_method(godot::D_METHOD("set_collision_enabled", "enabled"), &VoxelWorld::set_collision_enabled);
		godot::ClassDB::bind_method(godot::D_METHOD("get_collision_enabled"), &VoxelWorld::get_collision_enabled);
		ADD_PROPERTY(godot::PropertyInfo(godot::Variant::BOOL, "collision_enabled"), "set_collision_enabled", "get_collision_enabled");
		godot::ClassDB::bind_method(godot::D_METHOD("set_local_observer_enabled", "enabled"), &VoxelWorld::set_local_observer_enabled);
		godot::ClassDB::bind_method(godot::D_METHOD("get_local_observer_enabled"), &VoxelWorld::get_local_observer_enabled);
		ADD_PROPERTY(godot::PropertyInfo(godot::Variant::BOOL, "local_observer_enabled"), "set_local_observer_enabled", "get_local_observer_enabled");

		godot::ClassDB::bind_method(godot::D_METHOD("set_stream_observer", "id", "position", "view_distance", "vertical_radius", "priority"), &VoxelWorld::set_stream_observer, DEFVAL(-1), DEFVAL(-1), DEFVAL(0));
		godot::ClassDB::bind_method(godot::D_METHOD("set_stream_observer_target", "id", "target", "view_distance", "vertical_radius", "priority"), &VoxelWorld::set_stream_observer_target, DEFVAL(-1), DEFVAL(-1), DEFVAL(0));
		godot::ClassDB::bind_method(godot::D_METHOD("remove_stream_observer", "id"), &VoxelWorld::remove_stream_observer);
		godot::ClassDB::bind_method(godot::D_METHOD("clear_stream_observers"), &VoxelWorld::clear_stream_observers);
		godot::ClassDB::bind_method(godot::D_METHOD("get_stream_observers"), &VoxelWorld::get_stream_observers);
		godot::ClassDB::bind_method(godot::D_METHOD("get_observer_chunks", "id"), &VoxelWorld::get_observer_chunks);
		godot::ClassDB::bind_method(godot::D_METHOD("get_wanted_chunks"), &VoxelWorld::get_wanted_chunks);
		godot::ClassDB::bind_method(godot::D_METHOD("get_loaded_chunks"), &VoxelWorld::get_loaded_chunks);

		godot::ClassDB::bind_method(godot::D_METHOD("set_remote_source", "enabled"), &VoxelWorld::set_remote_source);
		godot::ClassDB::bind_method(godot::D_METHOD("get_remote_source"), &VoxelWorld::get_remote_source);
		ADD_PROPERTY(godot::PropertyInfo(godot::Variant::BOOL, "remote_source"), "set_remote_source", "get_remote_source");
		godot::ClassDB::bind_method(godot::D_METHOD("supply_chunk_volume", "chunk_coord", "ids", "orientations"), &VoxelWorld::supply_chunk_volume, DEFVAL(godot::PackedByteArray()));
		godot::ClassDB::bind_method(godot::D_METHOD("export_chunk_volume", "chunk_coord"), &VoxelWorld::export_chunk_volume);

		godot::ClassDB::bind_method(godot::D_METHOD("reload_content"), &VoxelWorld::reload_content);
		godot::ClassDB::bind_method(godot::D_METHOD("get_stats"), &VoxelWorld::get_stats);
		godot::ClassDB::bind_method(godot::D_METHOD("get_chunk_info", "chunk_coord"), &VoxelWorld::get_chunk_info);
		godot::ClassDB::bind_method(godot::D_METHOD("raycast_voxel", "from", "direction", "max_distance"), &VoxelWorld::raycast_voxel);
		godot::ClassDB::bind_method(godot::D_METHOD("set_voxel", "global_cell", "id"), &VoxelWorld::set_voxel);
		godot::ClassDB::bind_method(godot::D_METHOD("set_voxel_oriented", "global_cell", "id", "horizontal_turns", "vertical_flip"), &VoxelWorld::set_voxel_oriented, DEFVAL(0), DEFVAL(false));
		godot::ClassDB::bind_method(godot::D_METHOD("apply_voxel_edits", "edits"), &VoxelWorld::apply_voxel_edits);
		godot::ClassDB::bind_method(godot::D_METHOD("is_chunk_loaded", "chunk_coord"), &VoxelWorld::is_chunk_loaded);
		godot::ClassDB::bind_method(godot::D_METHOD("get_voxel", "global_cell"), &VoxelWorld::get_voxel);
		godot::ClassDB::bind_method(godot::D_METHOD("get_voxel_orientation", "global_cell"), &VoxelWorld::get_voxel_orientation);
		godot::ClassDB::bind_method(godot::D_METHOD("get_terrain_height_at", "world_x", "world_z"), &VoxelWorld::get_terrain_height_at);
		godot::ClassDB::bind_method(godot::D_METHOD("debug_generate_chunk", "chunk_coord"), &VoxelWorld::debug_generate_chunk);
		godot::ClassDB::bind_method(godot::D_METHOD("generate_chunk_volume", "chunk_coord"), &VoxelWorld::generate_chunk_volume);

		ADD_SIGNAL(godot::MethodInfo("chunk_loaded", godot::PropertyInfo(godot::Variant::VECTOR3I, "chunk_coord")));
		ADD_SIGNAL(godot::MethodInfo("chunk_unloaded", godot::PropertyInfo(godot::Variant::VECTOR3I, "chunk_coord")));
		ADD_SIGNAL(godot::MethodInfo("chunk_requested", godot::PropertyInfo(godot::Variant::VECTOR3I, "chunk_coord")));
		ADD_SIGNAL(godot::MethodInfo("chunk_remeshed", godot::PropertyInfo(godot::Variant::VECTOR3I, "chunk_coord")));
		ADD_SIGNAL(godot::MethodInfo("voxel_changed", godot::PropertyInfo(godot::Variant::VECTOR3I, "cell"), godot::PropertyInfo(godot::Variant::INT, "id")));
		ADD_SIGNAL(godot::MethodInfo("voxels_changed", godot::PropertyInfo(godot::Variant::INT, "count")));
		ADD_SIGNAL(godot::MethodInfo("edits_applied", godot::PropertyInfo(godot::Variant::ARRAY, "edits")));
	}

	VoxelWorld::~VoxelWorld()
	{
		_stop_workers();
	}

	void VoxelWorld::_ready()
	{
		_needs_restart = true;
	}

	void VoxelWorld::_exit_tree()
	{
		_stop_workers();
		for (auto &[coord, chunk] : _chunks)
		{
			(void)coord;
			_free_chunk_nodes(chunk);
		}
		_chunks.clear();
	}

	// ==================================================================
	// Configuration
	// ==================================================================

	void VoxelWorld::set_registry(const godot::Ref<VoxelRegistry> &registry)
	{
		_registry = registry;
		_needs_restart = true;
	}

	godot::Ref<VoxelRegistry> VoxelWorld::get_registry() const
	{
		return _registry;
	}

	void VoxelWorld::set_seed(int seed)
	{
		if (_seed != seed)
		{
			_seed = seed;
			_needs_restart = true;
		}
	}

	int VoxelWorld::get_seed() const
	{
		return _seed;
	}

	void VoxelWorld::set_voxel_size(float size)
	{
		_voxel_size = std::max(0.05f, size);
		_stream_dirty = true;
	}

	float VoxelWorld::get_voxel_size() const
	{
		return _voxel_size;
	}

	void VoxelWorld::set_chunk_size(int size)
	{
		const int clamped = std::clamp(size, 8, 32);
		if (_chunk_size != clamped)
		{
			_chunk_size = clamped;
			_needs_restart = true;
		}
	}

	int VoxelWorld::get_chunk_size() const
	{
		return _chunk_size;
	}

	void VoxelWorld::set_view_distance(int distance)
	{
		const int clamped = std::clamp(distance, 0, 8);
		if (_view_distance != clamped)
		{
			_view_distance = clamped;
			_stream_dirty = true;
		}
	}

	int VoxelWorld::get_view_distance() const
	{
		return _view_distance;
	}

	void VoxelWorld::set_vertical_radius(int radius)
	{
		const int clamped = std::clamp(radius, 0, 4);
		if (_vertical_radius != clamped)
		{
			_vertical_radius = clamped;
			_stream_dirty = true;
		}
	}

	int VoxelWorld::get_vertical_radius() const
	{
		return _vertical_radius;
	}

	void VoxelWorld::set_stream_priority(int priority)
	{
		const int clamped = std::clamp(priority, -1000, 1000);
		if (_stream_priority != clamped)
		{
			_stream_priority = clamped;
			_stream_dirty = true;
		}
	}

	int VoxelWorld::get_stream_priority() const
	{
		return _stream_priority;
	}

	void VoxelWorld::set_worker_threads(int threads)
	{
		const int clamped = std::clamp(threads, 1, 4);
		if (_worker_threads != clamped)
		{
			_worker_threads = clamped;
			_needs_restart = true;
		}
	}

	int VoxelWorld::get_worker_threads() const
	{
		return _worker_threads;
	}

	void VoxelWorld::set_stream_center(const godot::Vector3 &center)
	{
		_stream_center = center;
	}

	godot::Vector3 VoxelWorld::get_stream_center() const
	{
		return _stream_center;
	}

	void VoxelWorld::set_stream_target(const godot::NodePath &path)
	{
		_stream_target = path;
	}

	godot::NodePath VoxelWorld::get_stream_target() const
	{
		return _stream_target;
	}

	void VoxelWorld::set_terrain_profile(const godot::Dictionary &profile)
	{
		_terrain_profile = _parse_terrain_profile(profile);
		_needs_restart = true;
	}

	godot::Dictionary VoxelWorld::get_terrain_profile() const
	{
		return _terrain_profile_to_dict(_terrain_profile);
	}

	void VoxelWorld::set_collision_enabled(bool enabled)
	{
		if (_collision_enabled == enabled)
		{
			return;
		}
		_collision_enabled = enabled;
		for (auto &[coord, chunk] : _chunks)
		{
			if (!enabled)
			{
				if (chunk.body != nullptr)
				{
					chunk.body->queue_free();
					chunk.body = nullptr;
					chunk.collision = nullptr;
				}
				continue;
			}
			if (chunk.body != nullptr || !_main_mesher)
			{
				continue;
			}
			VolumePtr target;
			std::array<VolumePtr, kDirectionCount> neighbour_volumes;
			{
				const std::lock_guard<std::mutex> lock(_mutex);
				_capture_target_locked(coord, target, neighbour_volumes);
			}
			if (!target)
			{
				continue;
			}
			NeighbourVolumes neighbours;
			neighbours.volumes = neighbour_volumes;
			MeshStats stats;
			const MeshArrays arrays = _main_mesher->build(*target, neighbours, false, &stats);
			_apply_mesh(chunk, coord, arrays);
			_record_mesh_stats(stats, 0.0);
		}
	}

	bool VoxelWorld::get_collision_enabled() const
	{
		return _collision_enabled;
	}

	void VoxelWorld::set_local_observer_enabled(bool enabled)
	{
		if (_local_observer_enabled == enabled)
		{
			return;
		}
		_local_observer_enabled = enabled;
		_stream_dirty = true;
	}

	bool VoxelWorld::get_local_observer_enabled() const
	{
		return _local_observer_enabled;
	}

	void VoxelWorld::reload_content()
	{
		_needs_restart = true;
	}

	// ==================================================================
	// Multi-observer streaming API
	// ==================================================================

	bool VoxelWorld::set_stream_observer(std::int64_t id, const godot::Vector3 &position, int view_distance, int vertical_radius, int priority)
	{
		if (id <= 0)
		{
			return false;
		}
		const int resolved_view = view_distance < 0 ? -1 : std::clamp(view_distance, 0, 8);
		const int resolved_vertical = vertical_radius < 0 ? -1 : std::clamp(vertical_radius, 0, 4);
		const int resolved_priority = std::clamp(priority, -1000, 1000);
		auto it = _observers.find(id);
		if (it == _observers.end())
		{
			StreamObserver observer;
			observer.id = id;
			observer.position = position;
			observer.view_distance = resolved_view;
			observer.vertical_radius = resolved_vertical;
			observer.priority = resolved_priority;
			_observers.emplace(id, observer);
			_stream_dirty = true;
			return true;
		}
		StreamObserver &observer = it->second;
		// Position/target updates are picked up by the per-frame chunk-center comparison;
		// only structural changes force a full streaming recompute (cheap per-frame updates
		// for many networked players).
		const bool structural = observer.view_distance != resolved_view ||
								observer.vertical_radius != resolved_vertical ||
								observer.priority != resolved_priority ||
								!observer.target.is_empty();
		observer.position = position;
		observer.target = godot::NodePath();
		observer.view_distance = resolved_view;
		observer.vertical_radius = resolved_vertical;
		observer.priority = resolved_priority;
		if (structural)
		{
			_stream_dirty = true;
		}
		return true;
	}

	bool VoxelWorld::set_stream_observer_target(std::int64_t id, const godot::NodePath &target, int view_distance, int vertical_radius, int priority)
	{
		if (id <= 0)
		{
			return false;
		}
		const int resolved_view = view_distance < 0 ? -1 : std::clamp(view_distance, 0, 8);
		const int resolved_vertical = vertical_radius < 0 ? -1 : std::clamp(vertical_radius, 0, 4);
		const int resolved_priority = std::clamp(priority, -1000, 1000);
		auto it = _observers.find(id);
		if (it == _observers.end())
		{
			StreamObserver observer;
			observer.id = id;
			observer.target = target;
			observer.view_distance = resolved_view;
			observer.vertical_radius = resolved_vertical;
			observer.priority = resolved_priority;
			_observers.emplace(id, observer);
			_stream_dirty = true;
			return true;
		}
		StreamObserver &observer = it->second;
		const bool structural = observer.view_distance != resolved_view ||
								observer.vertical_radius != resolved_vertical ||
								observer.priority != resolved_priority;
		observer.target = target;
		observer.view_distance = resolved_view;
		observer.vertical_radius = resolved_vertical;
		observer.priority = resolved_priority;
		if (structural)
		{
			_stream_dirty = true;
		}
		return true;
	}

	bool VoxelWorld::remove_stream_observer(std::int64_t id)
	{
		const bool removed = _observers.erase(id) > 0;
		if (removed)
		{
			_stream_dirty = true;
		}
		return removed;
	}

	void VoxelWorld::clear_stream_observers()
	{
		if (!_observers.empty())
		{
			_observers.clear();
			_stream_dirty = true;
		}
	}

	godot::Array VoxelWorld::get_stream_observers() const
	{
		godot::Array result;
		const auto append_observer = [&](std::int64_t id, const godot::Vector3 &position, const godot::NodePath &target, int view_distance, int vertical_radius, int priority) {
			const ChunkCoord center = _chunk_coord_at(position);
			godot::Dictionary entry;
			entry["id"] = id;
			entry["position"] = position;
			entry["target"] = target;
			entry["center"] = godot::Vector3i(center.x, center.y, center.z);
			entry["view_distance"] = view_distance;
			entry["vertical_radius"] = vertical_radius;
			entry["priority"] = priority;
			const auto chunks = _observer_chunks.find(id);
			entry["wanted_chunks"] = chunks == _observer_chunks.end() ? 0 : static_cast<int>(chunks->second.size());
			result.push_back(entry);
		};
		if (_local_observer_enabled)
		{
			append_observer(0, _target_position(), _stream_target, _view_distance, _vertical_radius, _stream_priority);
		}
		for (const auto &[id, observer] : _observers)
		{
			const int view_distance = observer.view_distance < 0 ? _view_distance : observer.view_distance;
			const int vertical_radius = observer.vertical_radius < 0 ? _vertical_radius : observer.vertical_radius;
			append_observer(id, _observer_position(observer), observer.target, view_distance, vertical_radius, observer.priority);
		}
		return result;
	}

	godot::Array VoxelWorld::get_observer_chunks(std::int64_t id) const
	{
		godot::Array result;
		const auto it = _observer_chunks.find(id);
		if (it == _observer_chunks.end())
		{
			return result;
		}
		for (const ChunkCoord &coord : it->second)
		{
			result.push_back(godot::Vector3i(coord.x, coord.y, coord.z));
		}
		return result;
	}

	godot::Array VoxelWorld::get_wanted_chunks() const
	{
		godot::Array result;
		for (const auto &[coord, cost] : _wanted_costs)
		{
			(void)cost;
			result.push_back(godot::Vector3i(coord.x, coord.y, coord.z));
		}
		return result;
	}

	godot::Array VoxelWorld::get_loaded_chunks() const
	{
		godot::Array result;
		for (const auto &[coord, chunk] : _chunks)
		{
			(void)chunk;
			result.push_back(godot::Vector3i(coord.x, coord.y, coord.z));
		}
		return result;
	}

	// ==================================================================
	// Remote chunk source (network clients)
	// ==================================================================

	void VoxelWorld::set_remote_source(bool enabled)
	{
		if (_remote_source == enabled)
		{
			return;
		}
		_remote_source = enabled;
		_needs_restart = true;
	}

	bool VoxelWorld::get_remote_source() const
	{
		return _remote_source;
	}

	godot::Dictionary VoxelWorld::export_chunk_volume(const godot::Vector3i &coord) const
	{
		godot::Dictionary result;
		result["loaded"] = false;
		const auto it = _chunks.find({coord.x, coord.y, coord.z});
		if (it == _chunks.end())
		{
			return result;
		}
		const Volume &volume = *it->second.volume;
		const int64_t count = static_cast<int64_t>(volume.ids.size());
		godot::PackedInt32Array ids;
		ids.resize(count);
		for (int64_t i = 0; i < count; ++i)
		{
			ids[i] = volume.ids[static_cast<std::size_t>(i)];
		}
		godot::PackedByteArray orientations;
		orientations.resize(count);
		for (int64_t i = 0; i < count; ++i)
		{
			orientations[i] = static_cast<std::uint8_t>(
				static_cast<std::size_t>(i) < volume.orientations.size() ? (volume.orientations[static_cast<std::size_t>(i)] & 7u) : 0u);
		}
		result["loaded"] = true;
		result["size"] = volume.size;
		result["ids"] = ids;
		result["orientations"] = orientations;
		result["hash"] = godot::String(hex_hash(volume_hash(volume)).c_str());
		return result;
	}

	bool VoxelWorld::supply_chunk_volume(const godot::Vector3i &chunk_coord, const godot::PackedInt32Array &ids, const godot::PackedByteArray &orientations)
	{
		const ChunkCoord coord{chunk_coord.x, chunk_coord.y, chunk_coord.z};
		if (_chunks.find(coord) != _chunks.end())
		{
			return false;
		}
		if (_wanted_costs.find(coord) == _wanted_costs.end() || !_main_mesher || !_worker_spec)
		{
			return false;
		}
		const int64_t count = static_cast<int64_t>(_chunk_size) * _chunk_size * _chunk_size;
		if (ids.size() != count)
		{
			return false;
		}
		if (!orientations.is_empty() && orientations.size() != count)
		{
			return false;
		}
		auto volume = std::make_shared<Volume>();
		volume->allocate(godot::Vector3i(_chunk_size, _chunk_size, _chunk_size));
		for (int64_t i = 0; i < count; ++i)
		{
			volume->ids[static_cast<std::size_t>(i)] = ids[i];
			if (!orientations.is_empty())
			{
				volume->orientations[static_cast<std::size_t>(i)] = static_cast<std::uint8_t>(orientations[i] & 7u);
			}
		}
		std::array<VolumePtr, kDirectionCount> neighbour_volumes;
		std::array<std::uint64_t, kDirectionCount> seen_versions{};
		{
			const std::lock_guard<std::mutex> lock(_mutex);
			_capture_neighbours_locked(coord, neighbour_volumes, seen_versions);
		}
		NeighbourVolumes neighbours;
		neighbours.volumes = neighbour_volumes;
		MeshStats stats;
		const double start = now_ms();
		const MeshArrays arrays = _main_mesher->build(*volume, neighbours, false, &stats);
		const double mesh_ms = now_ms() - start;
		_requested.erase(coord);
		_record_mesh_stats(stats, mesh_ms);
		_install_chunk(coord, std::move(volume), arrays, stats, seen_versions);
		return true;
	}

	// ==================================================================
	// Workers
	// ==================================================================

	void VoxelWorld::_stop_workers()
	{
		{
			const std::lock_guard<std::mutex> lock(_mutex);
			_stop = true;
			_jobs.clear();
			_completed.clear();
			_queued_generate.clear();
			_pending_remesh = 0;
			_snapshots.clear();
		}
		_cv.notify_all();
		for (std::thread &worker : _workers)
		{
			if (worker.joinable())
			{
				worker.join();
			}
		}
		_workers.clear();
	}

	void VoxelWorld::_start_workers()
	{
		_refresh_configuration();
	}

	void VoxelWorld::_refresh_configuration()
	{
		_stop_workers();
		for (auto &[coord, chunk] : _chunks)
		{
			(void)coord;
			_free_chunk_nodes(chunk);
		}
		_chunks.clear();
		_loaded_triangles = 0;
		_next_version = 0;
		_wanted_costs.clear();
		_requested.clear();
		_observer_state.clear();
		_observer_chunks.clear();
		_stream_dirty = true;
		_last_mesh_stats = MeshStats{};
		_total_mesh_stats = MeshStats{};
		_material = default_shape_material();
		_translucent_material = default_shape_material();
		if (_registry.is_valid())
		{
			MeshSpec spec = _registry->make_mesh_spec();
			_worker_spec = std::make_shared<MeshSpec>(std::move(spec));
			_material = _registry->make_material();
			_translucent_material = _registry->make_material(true);
		}
		else
		{
			_worker_spec = std::make_shared<MeshSpec>(make_default_mesh_spec());
		}
		_worker_cache = std::make_shared<OcclusionCache>();
		_main_mesher = std::make_unique<Mesher>(_worker_spec, _worker_cache);
		_worker_seed = _seed;
		_worker_chunk_size = _chunk_size;
		_worker_terrain_profile = _terrain_profile;
		{
			const std::lock_guard<std::mutex> lock(_mutex);
			_stop = false;
			_jobs.clear();
			_completed.clear();
			_snapshots.clear();
			_queued_generate.clear();
			_pending_remesh = 0;
		}
		const int count = std::clamp(_worker_threads, 1, 4);
		_workers.reserve(static_cast<std::size_t>(count));
		for (int i = 0; i < count; ++i)
		{
			_workers.emplace_back(&VoxelWorld::_worker_loop, this);
		}
		_needs_restart = false;
	}

	void VoxelWorld::_worker_loop()
	{
		const MeshSpecPtr spec = _worker_spec;
		const std::shared_ptr<OcclusionCache> cache = _worker_cache;
		const int seed = _worker_seed;
		const int chunk_size = _worker_chunk_size;
		const TerrainProfile terrain_profile = _worker_terrain_profile;
		Mesher mesher(spec, cache);
		for (;;)
		{
			MeshJob job;
			{
				std::unique_lock<std::mutex> lock(_mutex);
				_cv.wait(lock, [this]() { return _stop || !_jobs.empty(); });
				if (_stop)
				{
					return;
				}
				std::pop_heap(_jobs.begin(), _jobs.end(), &VoxelWorld::_job_lower_priority);
				job = std::move(_jobs.back());
				_jobs.pop_back();
			}
			const double start = now_ms();
			ChunkResult result;
			result.coord = job.coord;
			result.remesh = !job.generate;
			if (job.generate)
			{
				auto volume = std::make_shared<Volume>(_generate_volume(job.coord, seed, chunk_size, terrain_profile));
				const double generated = now_ms();
				NeighbourVolumes neighbours;
				{
					const std::lock_guard<std::mutex> lock(_mutex);
					for (int direction = 0; direction < kDirectionCount; ++direction)
					{
						const auto it = _snapshots.find(_offset_coord(job.coord, direction));
						if (it != _snapshots.end())
						{
							neighbours.volumes[static_cast<std::size_t>(direction)] = it->second.volume;
							result.seen_neighbour_versions[static_cast<std::size_t>(direction)] = it->second.version;
						}
					}
				}
				MeshStats stats;
				result.arrays = mesher.build(*volume, neighbours, false, &stats);
				result.stats = stats;
				result.volume = std::move(volume);
				result.generation_ms = generated - start;
				result.mesh_ms = now_ms() - generated;
			}
			else
			{
				NeighbourVolumes neighbours;
				neighbours.volumes = job.neighbours;
				MeshStats stats;
				result.arrays = mesher.build(*job.target, neighbours, false, &stats);
				result.stats = stats;
				result.version = job.version;
				result.mesh_ms = now_ms() - start;
			}
			{
				const std::lock_guard<std::mutex> lock(_mutex);
				if (_stop)
				{
					return;
				}
				_completed.push_back(std::move(result));
			}
		}
	}

	// ==================================================================
	// Streaming (multi-observer)
	// ==================================================================

	godot::Vector3 VoxelWorld::_target_position() const
	{
		if (!_stream_target.is_empty())
		{
			const godot::Node *node = get_node_or_null(_stream_target);
			if (node != nullptr)
			{
				const auto *node3d = godot::Object::cast_to<godot::Node3D>(node);
				if (node3d != nullptr)
				{
					return node3d->get_global_position();
				}
			}
		}
		return _stream_center;
	}

	godot::Vector3 VoxelWorld::_observer_position(const StreamObserver &observer) const
	{
		if (!observer.target.is_empty())
		{
			const godot::Node *node = get_node_or_null(observer.target);
			if (node != nullptr)
			{
				const auto *node3d = godot::Object::cast_to<godot::Node3D>(node);
				if (node3d != nullptr)
				{
					return node3d->get_global_position();
				}
			}
		}
		return observer.position;
	}

	std::vector<VoxelWorld::ObserverRuntime> VoxelWorld::_collect_observers() const
	{
		std::vector<ObserverRuntime> observers;
		observers.reserve(_observers.size() + 1);
		if (_local_observer_enabled)
		{
			ObserverRuntime local;
			local.id = 0;
			local.position = _target_position();
			local.center = _chunk_coord_at(local.position);
			local.view_distance = _view_distance;
			local.vertical_radius = _vertical_radius;
			local.priority = std::clamp(_stream_priority, -1000, 1000);
			observers.push_back(local);
		}
		for (const auto &[id, observer] : _observers)
		{
			ObserverRuntime runtime;
			runtime.id = id;
			runtime.position = _observer_position(observer);
			runtime.center = _chunk_coord_at(runtime.position);
			runtime.view_distance = std::clamp(observer.view_distance < 0 ? _view_distance : observer.view_distance, 0, 8);
			runtime.vertical_radius = std::clamp(observer.vertical_radius < 0 ? _vertical_radius : observer.vertical_radius, 0, 4);
			runtime.priority = std::clamp(observer.priority, -1000, 1000);
			observers.push_back(runtime);
		}
		return observers;
	}

	ChunkCoord VoxelWorld::_chunk_coord_at(const godot::Vector3 &position) const
	{
		const godot::Vector3 cell_f = floor_vec(position / _voxel_size);
		return {
			floor_div(static_cast<int>(cell_f.x), _chunk_size),
			floor_div(static_cast<int>(cell_f.y), _chunk_size),
			floor_div(static_cast<int>(cell_f.z), _chunk_size)};
	}

	ChunkCoord VoxelWorld::_chunk_coord_for_cell(const godot::Vector3i &cell) const
	{
		return {
			floor_div(cell.x, _chunk_size),
			floor_div(cell.y, _chunk_size),
			floor_div(cell.z, _chunk_size)};
	}

	ChunkCoord VoxelWorld::_key_for(int x, int y, int z) const
	{
		return {x, y, z};
	}

	ChunkCoord VoxelWorld::_offset_coord(const ChunkCoord &coord, int direction) noexcept
	{
		const DirectionInfo &info = direction_info(direction);
		return {coord.x + info.dx, coord.y + info.dy, coord.z + info.dz};
	}

	bool VoxelWorld::_job_lower_priority(const MeshJob &a, const MeshJob &b) noexcept
	{
		if (a.cost != b.cost)
		{
			return a.cost > b.cost;
		}
		return b.coord < a.coord;
	}

	void VoxelWorld::_recompute_streaming(const std::vector<ObserverRuntime> &observers)
	{
		_wanted_costs.clear();
		_observer_chunks.clear();
		for (const ObserverRuntime &observer : observers)
		{
			std::vector<ChunkCoord> &chunks = _observer_chunks[observer.id];
			const int horizontal = observer.view_distance;
			const int vertical = observer.vertical_radius;
			const std::int64_t factor = std::clamp<std::int64_t>(1000 - static_cast<std::int64_t>(observer.priority), 1, 2000);
			for (int dy = -vertical; dy <= vertical; ++dy)
			{
				const int world_y = observer.center.y + dy;
				for (int dz = -horizontal; dz <= horizontal; ++dz)
				{
					for (int dx = -horizontal; dx <= horizontal; ++dx)
					{
						if (dx * dx + dz * dz > horizontal * horizontal + horizontal)
						{
							continue;
						}
						const ChunkCoord coord{observer.center.x + dx, world_y, observer.center.z + dz};
						chunks.push_back(coord);
						const std::int64_t raw = static_cast<std::int64_t>(dx) * dx +
												 static_cast<std::int64_t>(dz) * dz +
												 2 * static_cast<std::int64_t>(dy) * dy;
						const std::int64_t cost = raw * factor;
						const auto existing = _wanted_costs.find(coord);
						if (existing == _wanted_costs.end())
						{
							_wanted_costs.emplace(coord, cost);
						}
						else if (cost < existing->second)
						{
							existing->second = cost;
						}
					}
				}
			}
		}

		const auto is_kept = [&observers](const ChunkCoord &coord) {
			for (const ObserverRuntime &observer : observers)
			{
				const int dx = coord.x - observer.center.x;
				const int dy = coord.y - observer.center.y;
				const int dz = coord.z - observer.center.z;
				const int keep_radius = observer.view_distance + 1;
				if (std::abs(dy) <= observer.vertical_radius + 1 && dx * dx + dz * dz <= keep_radius * (keep_radius + 1))
				{
					return true;
				}
			}
			return false;
		};

		// Determine chunks to unload and which kept neighbours lose an occluding border.
		std::vector<ChunkCoord> unloaded;
		std::set<ChunkCoord> remesh_after_unload;
		for (const auto &[coord, chunk] : _chunks)
		{
			if (is_kept(coord))
			{
				continue;
			}
			unloaded.push_back(coord);
			for (int direction = 0; direction < kDirectionCount; ++direction)
			{
				const ChunkCoord neighbour = _offset_coord(coord, direction);
				if (!is_kept(neighbour))
				{
					continue;
				}
				const auto it = _chunks.find(neighbour);
				if (it == _chunks.end())
				{
					continue;
				}
				if (_boundary_planes_interact(*chunk.volume, direction, *it->second.volume))
				{
					remesh_after_unload.insert(neighbour);
				}
			}
		}
		for (const ChunkCoord &coord : unloaded)
		{
			const auto it = _chunks.find(coord);
			if (it == _chunks.end())
			{
				continue;
			}
			emit_signal("chunk_unloaded", godot::Vector3i(coord.x, coord.y, coord.z));
			_free_chunk_nodes(it->second);
			_remove_snapshot(coord);
			_chunks.erase(it);
		}
		for (const ChunkCoord &coord : remesh_after_unload)
		{
			if (_chunks.find(coord) != _chunks.end())
			{
				_queue_remesh(coord);
			}
		}

		for (auto it = _requested.begin(); it != _requested.end();)
		{
			if (_wanted_costs.find(*it) == _wanted_costs.end() || _chunks.find(*it) != _chunks.end())
			{
				it = _requested.erase(it);
			}
			else
			{
				++it;
			}
		}

		std::vector<ChunkCoord> new_requests;
		{
			const std::lock_guard<std::mutex> lock(_mutex);
			std::vector<MeshJob> kept;
			kept.reserve(_jobs.size() + _wanted_costs.size());
			int dropped_remesh = 0;
			for (MeshJob &job : _jobs)
			{
				if (job.generate)
				{
					const auto wanted = _wanted_costs.find(job.coord);
					if (wanted == _wanted_costs.end() || _chunks.find(job.coord) != _chunks.end())
					{
						_queued_generate.erase(job.coord);
						continue;
					}
					job.cost = wanted->second;
					kept.push_back(std::move(job));
				}
				else if (_chunks.find(job.coord) != _chunks.end())
				{
					kept.push_back(std::move(job));
				}
				else
				{
					dropped_remesh += 1;
				}
			}
			_pending_remesh = std::max(0, _pending_remesh - dropped_remesh);
			_jobs = std::move(kept);
			if (!_remote_source)
			{
				for (const auto &[coord, cost] : _wanted_costs)
				{
					if (_chunks.find(coord) != _chunks.end() || _queued_generate.find(coord) != _queued_generate.end())
					{
						continue;
					}
					MeshJob job;
					job.coord = coord;
					job.generate = true;
					job.cost = cost;
					_queued_generate.insert(coord);
					_jobs.push_back(std::move(job));
				}
			}
			else
			{
				for (const auto &[coord, cost] : _wanted_costs)
				{
					(void)cost;
					if (_chunks.find(coord) != _chunks.end())
					{
						continue;
					}
					if (_requested.find(coord) == _requested.end())
					{
						_requested.insert(coord);
						new_requests.push_back(coord);
					}
				}
			}
			if (!_jobs.empty())
			{
				std::make_heap(_jobs.begin(), _jobs.end(), &VoxelWorld::_job_lower_priority);
			}
		}
		_cv.notify_all();
		for (const ChunkCoord &coord : new_requests)
		{
			if (_requested.find(coord) != _requested.end() && _chunks.find(coord) == _chunks.end())
			{
				emit_signal("chunk_requested", godot::Vector3i(coord.x, coord.y, coord.z));
			}
		}
	}

	void VoxelWorld::_update_streaming()
	{
		const std::vector<ObserverRuntime> observers = _collect_observers();
		bool changed = _stream_dirty || observers.size() != _observer_state.size();
		if (!changed)
		{
			for (const ObserverRuntime &runtime : observers)
			{
				const auto it = _observer_state.find(runtime.id);
				if (it == _observer_state.end())
				{
					changed = true;
					break;
				}
				const ObserverState state{runtime.center, runtime.view_distance, runtime.vertical_radius, runtime.priority};
				if (!(it->second == state))
				{
					changed = true;
					break;
				}
			}
		}
		if (!changed)
		{
			return;
		}
		_recompute_streaming(observers);
		_observer_state.clear();
		for (const ObserverRuntime &runtime : observers)
		{
			_observer_state[runtime.id] = {runtime.center, runtime.view_distance, runtime.vertical_radius, runtime.priority};
		}
		_stream_dirty = false;
	}

	// ==================================================================
	// Chunk lifecycle / meshing
	// ==================================================================

	void VoxelWorld::_publish_snapshot(const ChunkCoord &coord, const VolumePtr &volume, std::uint64_t volume_version)
	{
		const std::lock_guard<std::mutex> lock(_mutex);
		_snapshots[coord] = VolumeSnapshot{volume, volume_version};
	}

	void VoxelWorld::_remove_snapshot(const ChunkCoord &coord)
	{
		const std::lock_guard<std::mutex> lock(_mutex);
		_snapshots.erase(coord);
	}

	void VoxelWorld::_capture_neighbours_locked(
		const ChunkCoord &coord,
		std::array<VolumePtr, kDirectionCount> &out_volumes,
		std::array<std::uint64_t, kDirectionCount> &out_versions) const
	{
		for (int direction = 0; direction < kDirectionCount; ++direction)
		{
			const auto it = _snapshots.find(_offset_coord(coord, direction));
			if (it != _snapshots.end())
			{
				out_volumes[static_cast<std::size_t>(direction)] = it->second.volume;
				out_versions[static_cast<std::size_t>(direction)] = it->second.version;
			}
			else
			{
				out_volumes[static_cast<std::size_t>(direction)] = nullptr;
				out_versions[static_cast<std::size_t>(direction)] = 0;
			}
		}
	}

	void VoxelWorld::_capture_target_locked(
		const ChunkCoord &coord,
		VolumePtr &out_target,
		std::array<VolumePtr, kDirectionCount> &out_neighbours) const
	{
		const auto target = _snapshots.find(coord);
		out_target = target == _snapshots.end() ? nullptr : target->second.volume;
		for (int direction = 0; direction < kDirectionCount; ++direction)
		{
			const auto it = _snapshots.find(_offset_coord(coord, direction));
			out_neighbours[static_cast<std::size_t>(direction)] = it == _snapshots.end() ? nullptr : it->second.volume;
		}
	}

	void VoxelWorld::_record_mesh_stats(const MeshStats &stats, double mesh_ms)
	{
		_last_mesh_ms = mesh_ms;
		_last_mesh_stats = stats;
		_total_mesh_stats.cells += stats.cells;
		_total_mesh_stats.occupied_cells += stats.occupied_cells;
		_total_mesh_stats.outer_faces_emitted += stats.outer_faces_emitted;
		_total_mesh_stats.outer_faces_clipped += stats.outer_faces_clipped;
		_total_mesh_stats.outer_faces_fully_occluded += stats.outer_faces_fully_occluded;
		_total_mesh_stats.inner_emitted += stats.inner_emitted;
		_total_mesh_stats.inner_skipped_closed += stats.inner_skipped_closed;
		_total_mesh_stats.isolated_cells += stats.isolated_cells;
		_total_mesh_stats.occlusion_local_hits += stats.occlusion_local_hits;
		_total_mesh_stats.template_builds += stats.template_builds;
		_total_mesh_stats.triangles += stats.triangles;
	}

	void VoxelWorld::_free_chunk_nodes(LoadedChunk &chunk)
	{
		_loaded_triangles -= chunk.triangles;
		if (chunk.mesh != nullptr)
		{
			chunk.mesh->queue_free();
			chunk.mesh = nullptr;
		}
		if (chunk.mesh_translucent != nullptr)
		{
			chunk.mesh_translucent->queue_free();
			chunk.mesh_translucent = nullptr;
		}
		if (chunk.body != nullptr)
		{
			chunk.body->queue_free();
			chunk.body = nullptr;
			chunk.collision = nullptr;
		}
		chunk.triangles = 0;
		chunk.translucent_triangles = 0;
		chunk.vertices = 0;
	}

	void VoxelWorld::_apply_mesh(LoadedChunk &chunk, const ChunkCoord &coord, const MeshArrays &arrays)
	{
		_loaded_triangles -= chunk.triangles;
		if (chunk.mesh != nullptr)
		{
			chunk.mesh->queue_free();
			chunk.mesh = nullptr;
		}
		if (chunk.mesh_translucent != nullptr)
		{
			chunk.mesh_translucent->queue_free();
			chunk.mesh_translucent = nullptr;
		}
		if (chunk.body != nullptr)
		{
			chunk.body->queue_free();
			chunk.body = nullptr;
			chunk.collision = nullptr;
		}
		chunk.triangles = 0;
		chunk.translucent_triangles = 0;
		chunk.vertices = 0;
		if (arrays.empty())
		{
			return;
		}
		const godot::Vector3 origin(
			static_cast<float>(coord.x * _chunk_size) * _voxel_size,
			static_cast<float>(coord.y * _chunk_size) * _voxel_size,
			static_cast<float>(coord.z * _chunk_size) * _voxel_size);
		if (!arrays.vertices.empty())
		{
			godot::MeshInstance3D *mesh_instance = memnew(godot::MeshInstance3D);
			mesh_instance->set_name("Chunk");
			mesh_instance->set_mesh(mesh_from_arrays(arrays, _material, false));
			mesh_instance->set_position(origin);
			add_child(mesh_instance);
			chunk.mesh = mesh_instance;
		}
		if (!arrays.translucent_vertices.empty())
		{
			godot::MeshInstance3D *translucent_instance = memnew(godot::MeshInstance3D);
			translucent_instance->set_name("ChunkTranslucent");
			translucent_instance->set_mesh(mesh_from_arrays(arrays, _translucent_material, true));
			translucent_instance->set_position(origin);
			add_child(translucent_instance);
			chunk.mesh_translucent = translucent_instance;
		}
		chunk.triangles = arrays.total_triangle_count();
		chunk.translucent_triangles = arrays.translucent_triangle_count();
		chunk.vertices = static_cast<int>(arrays.vertices.size() + arrays.translucent_vertices.size());
		_loaded_triangles += chunk.triangles;
		if (_collision_enabled)
		{
			godot::StaticBody3D *body = memnew(godot::StaticBody3D);
			godot::CollisionShape3D *collision = memnew(godot::CollisionShape3D);
			collision->set_shape(collision_from_arrays(arrays));
			body->set_position(origin);
			body->add_child(collision);
			add_child(body);
			chunk.body = body;
			chunk.collision = collision;
		}
	}

	void VoxelWorld::_install_chunk(
		const ChunkCoord &coord,
		VolumePtr volume,
		const MeshArrays &arrays,
		const MeshStats &stats,
		const std::array<std::uint64_t, kDirectionCount> &seen_neighbour_versions)
	{
		(void)stats;
		if (_chunks.find(coord) != _chunks.end())
		{
			return;
		}
		LoadedChunk chunk;
		chunk.volume = volume;
		chunk.volume_version = ++_next_version;
		chunk.mesh_version = ++_next_version;
		_chunks.emplace(coord, std::move(chunk));
		LoadedChunk &stored = _chunks.find(coord)->second;
		_apply_mesh(stored, coord, arrays);
		_publish_snapshot(coord, stored.volume, stored.volume_version);
		emit_signal("chunk_loaded", godot::Vector3i(coord.x, coord.y, coord.z));
		_reconcile_loaded_chunk(coord, *stored.volume, seen_neighbour_versions);
	}

	void VoxelWorld::_reconcile_loaded_chunk(
		const ChunkCoord &coord,
		const Volume &volume,
		const std::array<std::uint64_t, kDirectionCount> &seen_neighbour_versions)
	{
		bool self_dirty = false;
		for (int direction = 0; direction < kDirectionCount; ++direction)
		{
			const ChunkCoord neighbour = _offset_coord(coord, direction);
			const auto it = _chunks.find(neighbour);
			if (it == _chunks.end())
			{
				continue;
			}
			if (!_boundary_planes_interact(volume, direction, *it->second.volume))
			{
				continue;
			}
			// The neighbour's mesh may have been produced before this chunk existed.
			_queue_remesh(neighbour);
			if (seen_neighbour_versions[static_cast<std::size_t>(direction)] != it->second.volume_version)
			{
				self_dirty = true;
			}
		}
		if (self_dirty)
		{
			_queue_remesh(coord);
		}
	}

	void VoxelWorld::_queue_remesh(const ChunkCoord &coord, std::int64_t cost)
	{
		const auto it = _chunks.find(coord);
		if (it == _chunks.end())
		{
			return;
		}
		it->second.mesh_version = ++_next_version;
		MeshJob job;
		job.coord = coord;
		job.generate = false;
		job.version = it->second.mesh_version;
		job.cost = cost;
		{
			const std::lock_guard<std::mutex> lock(_mutex);
			VolumePtr target;
			std::array<VolumePtr, kDirectionCount> neighbour_volumes;
			_capture_target_locked(coord, target, neighbour_volumes);
			if (!target)
			{
				return;
			}
			job.target = std::move(target);
			job.neighbours = std::move(neighbour_volumes);
			const std::size_t before_replace = _jobs.size();
			std::erase_if(_jobs, [&coord](const MeshJob &queued) {
				return !queued.generate && queued.coord == coord;
			});
			if (_jobs.size() == before_replace)
			{
				_pending_remesh += 1;
			}
			_jobs.push_back(std::move(job));
			std::make_heap(_jobs.begin(), _jobs.end(), &VoxelWorld::_job_lower_priority);
		}
		_cv.notify_all();
	}

	void VoxelWorld::_cancel_remesh_jobs(const std::set<ChunkCoord> &coords)
	{
		const std::lock_guard<std::mutex> lock(_mutex);
		const std::size_t before = _jobs.size();
		std::erase_if(_jobs, [&coords](const MeshJob &job) {
			return !job.generate && coords.find(job.coord) != coords.end();
		});
		const std::size_t removed = before - _jobs.size();
		if (removed > 0)
		{
			_pending_remesh = std::max(0, _pending_remesh - static_cast<int>(removed));
			if (!_jobs.empty())
			{
				std::make_heap(_jobs.begin(), _jobs.end(), &VoxelWorld::_job_lower_priority);
			}
		}
	}

	void VoxelWorld::_drain_completed()
	{
		std::vector<ChunkResult> results;
		{
			const std::lock_guard<std::mutex> lock(_mutex);
			results.swap(_completed);
			int drained_remesh = 0;
			for (const ChunkResult &result : results)
			{
				drained_remesh += result.remesh ? 1 : 0;
			}
			_pending_remesh = std::max(0, _pending_remesh - drained_remesh);
		}
		for (ChunkResult &result : results)
		{
			if (result.remesh)
			{
				_accept_remeshed(std::move(result));
				continue;
			}
			{
				const std::lock_guard<std::mutex> lock(_mutex);
				_queued_generate.erase(result.coord);
			}
			if (_chunks.find(result.coord) != _chunks.end())
			{
				continue;
			}
			if (_wanted_costs.find(result.coord) == _wanted_costs.end())
			{
				continue;
			}
			if (!result.volume)
			{
				continue;
			}
			++_generated_chunks;
			_last_generation_ms = result.generation_ms;
			_record_mesh_stats(result.stats, result.mesh_ms);
			_accept_generated(std::move(result));
		}
	}

	void VoxelWorld::_accept_generated(ChunkResult &&result)
	{
		_install_chunk(result.coord, std::move(result.volume), result.arrays, result.stats, result.seen_neighbour_versions);
	}

	void VoxelWorld::_accept_remeshed(ChunkResult &&result)
	{
		const auto it = _chunks.find(result.coord);
		if (it == _chunks.end())
		{
			return;
		}
		LoadedChunk &chunk = it->second;
		if (chunk.mesh_version != result.version)
		{
			return;
		}
		_apply_mesh(chunk, result.coord, result.arrays);
		_record_mesh_stats(result.stats, result.mesh_ms);
		_remeshed_chunks += 1;
		emit_signal("chunk_remeshed", godot::Vector3i(result.coord.x, result.coord.y, result.coord.z));
	}

	bool VoxelWorld::_boundary_layer_has_solid(const Volume &volume, int direction) const noexcept
	{
		const int dx = volume.size.x;
		const int dy = volume.size.y;
		const int dz = volume.size.z;
		if (dx <= 0 || dy <= 0 || dz <= 0 || volume.ids.empty())
		{
			return false;
		}
		const std::size_t stride_y = static_cast<std::size_t>(dx);
		const std::size_t stride_z = static_cast<std::size_t>(dx) * static_cast<std::size_t>(dy);
		switch (direction)
		{
		case DirPx:
		{
			const std::size_t x = static_cast<std::size_t>(dx - 1);
			for (int z = 0; z < dz; ++z)
			{
				for (int y = 0; y < dy; ++y)
				{
					if (volume.ids[x + static_cast<std::size_t>(y) * stride_y + static_cast<std::size_t>(z) * stride_z] != 0)
					{
						return true;
					}
				}
			}
			return false;
		}
		case DirNx:
		{
			for (int z = 0; z < dz; ++z)
			{
				for (int y = 0; y < dy; ++y)
				{
					if (volume.ids[static_cast<std::size_t>(y) * stride_y + static_cast<std::size_t>(z) * stride_z] != 0)
					{
						return true;
					}
				}
			}
			return false;
		}
		case DirPy:
		{
			const std::size_t y = static_cast<std::size_t>(dy - 1);
			for (int z = 0; z < dz; ++z)
			{
				const std::size_t base = y * stride_y + static_cast<std::size_t>(z) * stride_z;
				for (int x = 0; x < dx; ++x)
				{
					if (volume.ids[base + static_cast<std::size_t>(x)] != 0)
					{
						return true;
					}
				}
			}
			return false;
		}
		case DirNy:
		{
			for (int z = 0; z < dz; ++z)
			{
				const std::size_t base = static_cast<std::size_t>(z) * stride_z;
				for (int x = 0; x < dx; ++x)
				{
					if (volume.ids[base + static_cast<std::size_t>(x)] != 0)
					{
						return true;
					}
				}
			}
			return false;
		}
		case DirPz:
		{
			const std::size_t base = static_cast<std::size_t>(dz - 1) * stride_z;
			for (std::size_t i = 0; i < stride_z; ++i)
			{
				if (volume.ids[base + i] != 0)
				{
					return true;
				}
			}
			return false;
		}
		case DirNz:
		{
			for (std::size_t i = 0; i < stride_z; ++i)
			{
				if (volume.ids[i] != 0)
				{
					return true;
				}
			}
			return false;
		}
		default:
			return false;
		}
	}

	bool VoxelWorld::_boundary_planes_interact(const Volume &a, int direction, const Volume &b) const noexcept
	{
		return _boundary_layer_has_solid(a, direction) && _boundary_layer_has_solid(b, opposite_dir(direction));
	}

	void VoxelWorld::_process(double delta)
	{
		(void)delta;
		if (_needs_restart)
		{
			_start_workers();
		}
		_drain_completed();
		_update_streaming();
	}

	// ==================================================================
	// Voxel edits
	// ==================================================================

	int VoxelWorld::_apply_edits(std::map<ChunkCoord, std::vector<LocalEdit>> &edits, std::vector<godot::Dictionary> *applied_edits)
	{
		std::set<ChunkCoord> dirty;
		int applied = 0;
		for (auto &[key, list] : edits)
		{
			const auto it = _chunks.find(key);
			if (it == _chunks.end())
			{
				continue;
			}
			LoadedChunk &chunk = it->second;
			const Volume &old_volume = *chunk.volume;
			auto new_volume = std::make_shared<Volume>(old_volume);
			bool changed = false;
			for (const LocalEdit &edit : list)
			{
				if (!new_volume->in_bounds(edit.x, edit.y, edit.z))
				{
					continue;
				}
				++applied;
				const int index = new_volume->index(edit.x, edit.y, edit.z);
				const std::uint8_t new_orientation = edit.id == 0 ? 0 : static_cast<std::uint8_t>(edit.orientation & 7u);
				const std::uint8_t old_orientation = new_volume->orientations.empty()
														 ? 0
														 : static_cast<std::uint8_t>(new_volume->orientations[static_cast<std::size_t>(index)] & 7u);
				const std::int32_t old_id = new_volume->ids[static_cast<std::size_t>(index)];
				if (old_id != edit.id || old_orientation != new_orientation)
				{
					changed = true;
					if (applied_edits != nullptr)
					{
						godot::Dictionary entry;
						entry["cell"] = godot::Vector3i(key.x * _chunk_size + edit.x, key.y * _chunk_size + edit.y, key.z * _chunk_size + edit.z);
						entry["id"] = static_cast<int>(edit.id);
						entry["turns"] = edit.id == 0 ? 0 : static_cast<int>(new_orientation & 3u);
						entry["flip"] = edit.id != 0 && (new_orientation & 4u) != 0;
						applied_edits->push_back(entry);
					}
				}
				new_volume->set_oriented(edit.x, edit.y, edit.z, edit.id, new_orientation);
			}
			if (!changed)
			{
				continue;
			}
			std::array<bool, kDirectionCount> old_has{};
			std::array<bool, kDirectionCount> new_has{};
			for (int direction = 0; direction < kDirectionCount; ++direction)
			{
				old_has[static_cast<std::size_t>(direction)] = _boundary_layer_has_solid(old_volume, direction);
				new_has[static_cast<std::size_t>(direction)] = _boundary_layer_has_solid(*new_volume, direction);
			}
			chunk.volume = new_volume;
			chunk.volume_version = ++_next_version;
			_publish_snapshot(key, chunk.volume, chunk.volume_version);
			dirty.insert(key);
			for (int direction = 0; direction < kDirectionCount; ++direction)
			{
				const std::size_t d = static_cast<std::size_t>(direction);
				if (!old_has[d] && !new_has[d])
				{
					continue;
				}
				const ChunkCoord neighbour = _offset_coord(key, direction);
				const auto neighbour_it = _chunks.find(neighbour);
				if (neighbour_it == _chunks.end())
				{
					continue;
				}
				if (_boundary_layer_has_solid(*neighbour_it->second.volume, opposite_dir(direction)))
				{
					dirty.insert(neighbour);
				}
			}
		}
		if (dirty.empty())
		{
			return applied;
		}
		_cancel_remesh_jobs(dirty);
		for (const ChunkCoord &coord : dirty)
		{
			const auto it = _chunks.find(coord);
			if (it != _chunks.end())
			{
				it->second.mesh_version = ++_next_version;
			}
		}
		for (const ChunkCoord &coord : dirty)
		{
			const auto it = _chunks.find(coord);
			if (it == _chunks.end())
			{
				continue;
			}
			LoadedChunk &chunk = it->second;
			VolumePtr target;
			std::array<VolumePtr, kDirectionCount> neighbour_volumes;
			{
				const std::lock_guard<std::mutex> lock(_mutex);
				_capture_target_locked(coord, target, neighbour_volumes);
			}
			if (!target)
			{
				continue;
			}
			NeighbourVolumes neighbours;
			neighbours.volumes = neighbour_volumes;
			MeshStats stats;
			const double start = now_ms();
			const MeshArrays arrays = _main_mesher->build(*target, neighbours, false, &stats);
			const double mesh_ms = now_ms() - start;
			_apply_mesh(chunk, coord, arrays);
			_record_mesh_stats(stats, mesh_ms);
		}
		return applied;
	}

	bool VoxelWorld::set_voxel(const godot::Vector3i &global_cell, int id)
	{
		return set_voxel_oriented(global_cell, id, 0, false);
	}

	bool VoxelWorld::set_voxel_oriented(const godot::Vector3i &global_cell, int id, int horizontal_turns, bool vertical_flip)
	{
		const ChunkCoord key = _chunk_coord_for_cell(global_cell);
		const auto it = _chunks.find(key);
		if (it == _chunks.end())
		{
			return false;
		}
		const godot::Vector3i local(
			global_cell.x - key.x * _chunk_size,
			global_cell.y - key.y * _chunk_size,
			global_cell.z - key.z * _chunk_size);
		if (!it->second.volume->in_bounds(local.x, local.y, local.z))
		{
			return false;
		}
		const int turns = ((horizontal_turns % 4) + 4) % 4;
		LocalEdit edit;
		edit.x = local.x;
		edit.y = local.y;
		edit.z = local.z;
		edit.id = id;
		edit.orientation = static_cast<std::uint8_t>(turns | (vertical_flip ? 4 : 0));
		std::map<ChunkCoord, std::vector<LocalEdit>> edits;
		edits[key].push_back(edit);
		std::vector<godot::Dictionary> applied_edits;
		const int applied = _apply_edits(edits, &applied_edits);
		if (applied > 0)
		{
			emit_signal("voxel_changed", global_cell, id);
		}
		if (!applied_edits.empty())
		{
			godot::Array changes;
			for (const godot::Dictionary &entry : applied_edits)
			{
				changes.push_back(entry);
			}
			emit_signal("edits_applied", changes);
		}
		return applied > 0;
	}

	int VoxelWorld::apply_voxel_edits(const godot::Array &edits)
	{
		std::map<ChunkCoord, std::vector<LocalEdit>> grouped;
		for (int64_t i = 0; i < edits.size(); ++i)
		{
			if (edits[i].get_type() != godot::Variant::DICTIONARY)
			{
				continue;
			}
			const godot::Dictionary edit = edits[i];
			if (!edit.has("cell") || !edit.has("id"))
			{
				continue;
			}
			const godot::Vector3i cell = edit["cell"];
			const int id = static_cast<int>(edit["id"]);
			const int turns = edit.has("turns") ? static_cast<int>(edit["turns"]) : 0;
			const bool flip = edit.has("flip") ? static_cast<bool>(edit["flip"]) : false;
			const ChunkCoord key = _chunk_coord_for_cell(cell);
			const auto it = _chunks.find(key);
			if (it == _chunks.end())
			{
				continue;
			}
			const godot::Vector3i local(
				cell.x - key.x * _chunk_size,
				cell.y - key.y * _chunk_size,
				cell.z - key.z * _chunk_size);
			if (!it->second.volume->in_bounds(local.x, local.y, local.z))
			{
				continue;
			}
			const int clamped_turns = ((turns % 4) + 4) % 4;
			LocalEdit local_edit;
			local_edit.x = local.x;
			local_edit.y = local.y;
			local_edit.z = local.z;
			local_edit.id = id;
			local_edit.orientation = static_cast<std::uint8_t>(clamped_turns | (flip ? 4 : 0));
			grouped[key].push_back(local_edit);
		}
		std::vector<godot::Dictionary> applied_edits;
		const int applied = _apply_edits(grouped, &applied_edits);
		if (applied > 0)
		{
			emit_signal("voxels_changed", applied);
		}
		if (!applied_edits.empty())
		{
			godot::Array changes;
			for (const godot::Dictionary &entry : applied_edits)
			{
				changes.push_back(entry);
			}
			emit_signal("edits_applied", changes);
		}
		return applied;
	}

	// ==================================================================
	// Terrain generation
	// ==================================================================

	Volume VoxelWorld::_generate_volume(const ChunkCoord &coord, int seed, int chunk_size, const TerrainProfile &profile) const
	{
		Volume volume;
		volume.allocate(godot::Vector3i(chunk_size, chunk_size, chunk_size));
		const int origin_x = coord.x * chunk_size;
		const int origin_y = coord.y * chunk_size;
		const int origin_z = coord.z * chunk_size;
		if (origin_y >= profile.cutoff_y)
		{
			return volume;
		}
		// Terrain columns.
		for (int lz = 0; lz < chunk_size; ++lz)
		{
			for (int lx = 0; lx < chunk_size; ++lx)
			{
				const int wx = origin_x + lx;
				const int wz = origin_z + lz;
				const int height = terrain_height(profile, wx, wz, seed);
				for (int ly = 0; ly < chunk_size; ++ly)
				{
					const int wy = origin_y + ly;
					if (wy < 0 || wy > height)
					{
						continue;
					}
					int32_t id = profile.layer_fill;
					if (wy == height)
					{
						id = profile.layer_surface;
					}
					else if (profile.subsurface_depth > 0 && wy >= height - profile.subsurface_depth)
					{
						id = profile.layer_subsurface;
					}
					volume.set(lx, ly, lz, id);
				}
			}
		}
		if (!profile.trees_enabled)
		{
			return volume;
		}
		const std::uint64_t density = static_cast<std::uint64_t>(std::max(1, profile.tree_density));
		const int trunk_span = std::max(1, profile.tree_trunk_max - profile.tree_trunk_min + 1);
		// Deterministic trees (trunks + leaf blobs, may cross chunk borders).
		for (int tz = origin_z - 2; tz < origin_z + chunk_size + 2; ++tz)
		{
			for (int tx = origin_x - 2; tx < origin_x + chunk_size + 2; ++tx)
			{
				if (in_plateau_tree_margin(profile, tx, tz))
				{
					continue;
				}
				const std::uint64_t h = mix64(
					static_cast<std::uint64_t>(static_cast<std::uint32_t>(tx)) * 0x9e3779b185ebca87ull ^
					static_cast<std::uint64_t>(static_cast<std::uint32_t>(tz)) * 0xc2b2ae3d27d4eb4full ^
					static_cast<std::uint64_t>(static_cast<std::uint32_t>(seed)) * 0x165667b19e3779f9ull);
				if ((h % density) != 0)
				{
					continue;
				}
				const int height = terrain_height(profile, tx, tz, seed);
				if (height < profile.tree_min_surface)
				{
					continue;
				}
				const int trunk_height = profile.tree_trunk_min + static_cast<int>((h >> 8) % static_cast<std::uint64_t>(trunk_span));
				for (int y = height + 1; y <= height + trunk_height; ++y)
				{
					const int lx = tx - origin_x;
					const int ly = y - origin_y;
					const int lz = tz - origin_z;
					if (lx >= 0 && lx < chunk_size && ly >= 0 && ly < chunk_size && lz >= 0 && lz < chunk_size)
					{
						volume.set(lx, ly, lz, profile.tree_trunk_id);
					}
				}
				const int top = height + trunk_height;
				for (int dy = 0; dy <= 2; ++dy)
				{
					const int radius = dy == 0 ? 2 : (dy == 1 ? 2 : 1);
					for (int dz = -radius; dz <= radius; ++dz)
					{
						for (int dx = -radius; dx <= radius; ++dx)
						{
							if (std::abs(dx) + std::abs(dz) > radius + 1)
							{
								continue;
							}
							if (dy == 2 && (dx * dx + dz * dz) > 1)
							{
								continue;
							}
							const int lx = tx + dx - origin_x;
							const int ly = top + dy - origin_y;
							const int lz = tz + dz - origin_z;
							if (lx >= 0 && lx < chunk_size && ly >= 0 && ly < chunk_size && lz >= 0 && lz < chunk_size)
							{
								if (volume.at(lx, ly, lz) == 0)
								{
									volume.set(lx, ly, lz, profile.tree_leaf_id);
								}
							}
						}
					}
				}
			}
		}
		return volume;
	}

	int VoxelWorld::get_terrain_height_at(int world_x, int world_z) const
	{
		return terrain_height(_terrain_profile, world_x, world_z, _seed);
	}

	godot::Dictionary VoxelWorld::debug_generate_chunk(const godot::Vector3i &chunk_coord) const
	{
		const Volume volume = _generate_volume({chunk_coord.x, chunk_coord.y, chunk_coord.z}, _seed, _chunk_size, _terrain_profile);
		godot::Dictionary result;
		result["hash"] = godot::String(hex_hash(volume_hash(volume)).c_str());
		result["voxel_count"] = volume.voxel_count();
		result["size"] = volume.size;
		return result;
	}

	godot::Dictionary VoxelWorld::generate_chunk_volume(const godot::Vector3i &chunk_coord) const
	{
		const Volume volume = _generate_volume({chunk_coord.x, chunk_coord.y, chunk_coord.z}, _seed, _chunk_size, _terrain_profile);
		const int64_t count = static_cast<int64_t>(volume.ids.size());
		godot::PackedInt32Array ids;
		ids.resize(count);
		godot::PackedByteArray orientations;
		orientations.resize(count);
		for (int64_t i = 0; i < count; ++i)
		{
			ids[i] = volume.ids[static_cast<std::size_t>(i)];
			orientations[i] = static_cast<std::uint8_t>(
				static_cast<std::size_t>(i) < volume.orientations.size() ? (volume.orientations[static_cast<std::size_t>(i)] & 7u) : 0u);
		}
		godot::Dictionary result;
		result["size"] = volume.size;
		result["ids"] = ids;
		result["orientations"] = orientations;
		result["hash"] = godot::String(hex_hash(volume_hash(volume)).c_str());
		result["voxel_count"] = volume.voxel_count();
		return result;
	}

	// ==================================================================
	// Queries / stats
	// ==================================================================

	godot::Dictionary VoxelWorld::get_stats() const
	{
		int queued = 0;
		int pending_remesh = 0;
		{
			const std::lock_guard<std::mutex> lock(_mutex);
			queued = static_cast<int>(_queued_generate.size());
			pending_remesh = _pending_remesh;
		}
		godot::Dictionary stats;
		stats["loaded_chunks"] = static_cast<int>(_chunks.size());
		stats["generated_chunks"] = _generated_chunks;
		stats["remeshed_chunks"] = _remeshed_chunks;
		stats["loaded_triangles"] = _loaded_triangles;
		stats["view_distance"] = _view_distance;
		stats["vertical_radius"] = _vertical_radius;
		stats["chunk_size"] = _chunk_size;
		stats["last_generation_ms"] = _last_generation_ms;
		stats["last_mesh_ms"] = _last_mesh_ms;
		stats["worker_threads"] = static_cast<int>(_workers.size());
		stats["stream_observers"] = static_cast<int>(_observers.size() + (_local_observer_enabled ? 1 : 0));
		stats["local_observer_enabled"] = _local_observer_enabled;
		stats["wanted_chunks"] = static_cast<int>(_wanted_costs.size());
		stats["queued_chunks"] = queued;
		stats["pending_remesh"] = pending_remesh;
		stats["remote_source"] = _remote_source;
		stats["requested_chunks"] = static_cast<int>(_requested.size());
		if (_worker_cache)
		{
			stats["occlusion_cache_entries"] = static_cast<int64_t>(_worker_cache->entry_count());
			stats["occlusion_cache_hits"] = static_cast<int64_t>(_worker_cache->hits());
			stats["occlusion_cache_misses"] = static_cast<int64_t>(_worker_cache->misses());
		}
		else
		{
			stats["occlusion_cache_entries"] = 0;
			stats["occlusion_cache_hits"] = 0;
			stats["occlusion_cache_misses"] = 0;
		}
		stats["last_mesh_stats"] = mesh_stats_to_dict(_last_mesh_stats);
		stats["total_outer_faces_emitted"] = static_cast<int64_t>(_total_mesh_stats.outer_faces_emitted);
		stats["total_outer_faces_clipped"] = static_cast<int64_t>(_total_mesh_stats.outer_faces_clipped);
		stats["total_outer_faces_fully_occluded"] = static_cast<int64_t>(_total_mesh_stats.outer_faces_fully_occluded);
		stats["total_inner_skipped_closed"] = static_cast<int64_t>(_total_mesh_stats.inner_skipped_closed);
		stats["total_isolated_cells"] = static_cast<int64_t>(_total_mesh_stats.isolated_cells);
		stats["total_occlusion_local_hits"] = static_cast<int64_t>(_total_mesh_stats.occlusion_local_hits);
		stats["total_template_builds"] = static_cast<int64_t>(_total_mesh_stats.template_builds);
		stats["total_triangles_built"] = static_cast<int64_t>(_total_mesh_stats.triangles);
		return stats;
	}

	godot::Dictionary VoxelWorld::get_chunk_info(const godot::Vector3i &chunk_coord) const
	{
		godot::Dictionary info;
		const auto it = _chunks.find({chunk_coord.x, chunk_coord.y, chunk_coord.z});
		info["loaded"] = it != _chunks.end();
		if (it != _chunks.end())
		{
			const LoadedChunk &chunk = it->second;
			info["triangles"] = chunk.triangles;
			info["translucent_triangles"] = chunk.translucent_triangles;
			info["vertices"] = chunk.vertices;
			info["volume_version"] = static_cast<int64_t>(chunk.volume_version);
			info["mesh_version"] = static_cast<int64_t>(chunk.mesh_version);
			info["has_mesh"] = chunk.mesh != nullptr || chunk.mesh_translucent != nullptr;
			info["has_translucent_mesh"] = chunk.mesh_translucent != nullptr;
			info["has_collision"] = chunk.body != nullptr;
		}
		return info;
	}

	bool VoxelWorld::is_chunk_loaded(const godot::Vector3i &chunk_coord) const
	{
		return _chunks.find({chunk_coord.x, chunk_coord.y, chunk_coord.z}) != _chunks.end();
	}

	int VoxelWorld::get_voxel(const godot::Vector3i &global_cell) const
	{
		const ChunkCoord key = _chunk_coord_for_cell(global_cell);
		const auto it = _chunks.find(key);
		if (it == _chunks.end())
		{
			return 0;
		}
		const godot::Vector3i local(
			global_cell.x - key.x * _chunk_size,
			global_cell.y - key.y * _chunk_size,
			global_cell.z - key.z * _chunk_size);
		return it->second.volume->at(local.x, local.y, local.z);
	}

	int VoxelWorld::get_voxel_orientation(const godot::Vector3i &global_cell) const
	{
		const ChunkCoord key = _chunk_coord_for_cell(global_cell);
		const auto it = _chunks.find(key);
		if (it == _chunks.end())
		{
			return 0;
		}
		const godot::Vector3i local(
			global_cell.x - key.x * _chunk_size,
			global_cell.y - key.y * _chunk_size,
			global_cell.z - key.z * _chunk_size);
		return it->second.volume->orientation_at(local.x, local.y, local.z);
	}

	godot::Dictionary VoxelWorld::raycast_voxel(const godot::Vector3 &from, const godot::Vector3 &direction, float max_distance) const
	{
		godot::Dictionary result;
		result["hit"] = false;
		if (direction.length_squared() < 1.0e-8f || max_distance <= 0.0f)
		{
			return result;
		}
		const godot::Vector3 dir = direction.normalized();
		const godot::Vector3 start = from / _voxel_size;
		godot::Vector3i cell(
			static_cast<int>(std::floor(start.x)),
			static_cast<int>(std::floor(start.y)),
			static_cast<int>(std::floor(start.z)));
		const godot::Vector3i step(
			dir.x > 0.0f ? 1 : (dir.x < 0.0f ? -1 : 0),
			dir.y > 0.0f ? 1 : (dir.y < 0.0f ? -1 : 0),
			dir.z > 0.0f ? 1 : (dir.z < 0.0f ? -1 : 0));
		const auto axis_setup = [&](float origin, float d, int cell_i, int sign, float &t_max, float &t_delta) {
			if (std::abs(d) < 1.0e-8f)
			{
				t_max = std::numeric_limits<float>::infinity();
				t_delta = std::numeric_limits<float>::infinity();
				return;
			}
			const float boundary = static_cast<float>(cell_i + (sign > 0 ? 1 : 0));
			t_max = (boundary - origin) / d;
			t_delta = static_cast<float>(sign) / d;
		};
		float t_max_x = 0.0f;
		float t_max_y = 0.0f;
		float t_max_z = 0.0f;
		float t_delta_x = 0.0f;
		float t_delta_y = 0.0f;
		float t_delta_z = 0.0f;
		axis_setup(start.x, dir.x, cell.x, step.x, t_max_x, t_delta_x);
		axis_setup(start.y, dir.y, cell.y, step.y, t_max_y, t_delta_y);
		axis_setup(start.z, dir.z, cell.z, step.z, t_max_z, t_delta_z);
		// If starting inside a solid cell, report it immediately.
		if (get_voxel(cell) != 0)
		{
			result["hit"] = true;
			result["cell"] = cell;
			result["normal"] = godot::Vector3i(0, 0, 0);
			result["distance"] = 0.0f;
			return result;
		}
		const float max_t = max_distance / _voxel_size;
		float t = 0.0f;
		godot::Vector3i normal(0, 0, 0);
		for (int guard = 0; guard < 4096 && t <= max_t; ++guard)
		{
			if (t_max_x <= t_max_y && t_max_x <= t_max_z)
			{
				t = t_max_x;
				t_max_x += t_delta_x;
				cell.x += step.x;
				normal = godot::Vector3i(-step.x, 0, 0);
			}
			else if (t_max_y <= t_max_z)
			{
				t = t_max_y;
				t_max_y += t_delta_y;
				cell.y += step.y;
				normal = godot::Vector3i(0, -step.y, 0);
			}
			else
			{
				t = t_max_z;
				t_max_z += t_delta_z;
				cell.z += step.z;
				normal = godot::Vector3i(0, 0, -step.z);
			}
			if (t > max_t)
			{
				break;
			}
			if (get_voxel(cell) != 0)
			{
				result["hit"] = true;
				result["cell"] = cell;
				result["normal"] = normal;
				result["distance"] = t * _voxel_size;
				return result;
			}
		}
		return result;
	}
}
