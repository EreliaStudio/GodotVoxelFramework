#include "voxel_world.hpp"

#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <limits>
#include <utility>

#include <godot_cpp/classes/scene_tree.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/utility_functions.hpp>

namespace vx
{
	namespace
	{
		constexpr int32_t IdStone = 1;
		constexpr int32_t IdDirt = 2;
		constexpr int32_t IdGrass = 3;
		constexpr int32_t IdWood = 4;
		constexpr int32_t IdLeaves = 5;

		// Flat spawn plateau reserved for the predefined room structure. Kept in sync with
		// game/predefined_room.gd (PLATEAU_* constants).
		constexpr int kPlateauMinX = -14;
		constexpr int kPlateauMaxX = 15;
		constexpr int kPlateauMinZ = -19;
		constexpr int kPlateauMaxZ = 30;
		constexpr int kPlateauTopCell = 10;
		constexpr int kPlateauTreeMargin = 3;

		[[nodiscard]] bool in_spawn_plateau(int x, int z) noexcept
		{
			return x >= kPlateauMinX && x <= kPlateauMaxX && z >= kPlateauMinZ && z <= kPlateauMaxZ;
		}

		[[nodiscard]] bool in_plateau_tree_margin(int x, int z) noexcept
		{
			return x >= kPlateauMinX - kPlateauTreeMargin && x <= kPlateauMaxX + kPlateauTreeMargin &&
				z >= kPlateauMinZ - kPlateauTreeMargin && z <= kPlateauMaxZ + kPlateauTreeMargin;
		}

		[[nodiscard]] double now_ms()
		{
			return std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now().time_since_epoch()).count();
		}

		[[nodiscard]] int floor_div(int value, int divisor)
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

		[[nodiscard]] float terrain_noise(float x, float z, int seed) noexcept
		{
			float value = 0.0f;
			value += value_noise(x * 0.035f, z * 0.035f, seed) * 0.65f;
			value += value_noise(x * 0.085f + 13.7f, z * 0.085f - 4.1f, seed + 17) * 0.25f;
			value += value_noise(x * 0.19f - 3.3f, z * 0.19f + 9.2f, seed + 41) * 0.10f;
			return value;
		}

		[[nodiscard]] godot::Vector3 floor_vec(const godot::Vector3 &v)
		{
			return {std::floor(v.x), std::floor(v.y), std::floor(v.z)};
		}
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

		godot::ClassDB::bind_method(godot::D_METHOD("set_stream_center", "center"), &VoxelWorld::set_stream_center);
		godot::ClassDB::bind_method(godot::D_METHOD("get_stream_center"), &VoxelWorld::get_stream_center);
		ADD_PROPERTY(godot::PropertyInfo(godot::Variant::VECTOR3, "stream_center"), "set_stream_center", "get_stream_center");

		godot::ClassDB::bind_method(godot::D_METHOD("set_stream_target", "path"), &VoxelWorld::set_stream_target);
		godot::ClassDB::bind_method(godot::D_METHOD("get_stream_target"), &VoxelWorld::get_stream_target);
		ADD_PROPERTY(godot::PropertyInfo(godot::Variant::NODE_PATH, "stream_target"), "set_stream_target", "get_stream_target");

		godot::ClassDB::bind_method(godot::D_METHOD("set_collision_enabled", "enabled"), &VoxelWorld::set_collision_enabled);
		godot::ClassDB::bind_method(godot::D_METHOD("get_collision_enabled"), &VoxelWorld::get_collision_enabled);
		ADD_PROPERTY(godot::PropertyInfo(godot::Variant::BOOL, "collision_enabled"), "set_collision_enabled", "get_collision_enabled");

		godot::ClassDB::bind_method(godot::D_METHOD("reload_content"), &VoxelWorld::reload_content);
		godot::ClassDB::bind_method(godot::D_METHOD("get_stats"), &VoxelWorld::get_stats);
		godot::ClassDB::bind_method(godot::D_METHOD("raycast_voxel", "from", "direction", "max_distance"), &VoxelWorld::raycast_voxel);
		godot::ClassDB::bind_method(godot::D_METHOD("set_voxel", "global_cell", "id"), &VoxelWorld::set_voxel);
		godot::ClassDB::bind_method(godot::D_METHOD("set_voxel_oriented", "global_cell", "id", "horizontal_turns", "vertical_flip"), &VoxelWorld::set_voxel_oriented, DEFVAL(0), DEFVAL(false));
		godot::ClassDB::bind_method(godot::D_METHOD("apply_voxel_edits", "edits"), &VoxelWorld::apply_voxel_edits);
		godot::ClassDB::bind_method(godot::D_METHOD("is_chunk_loaded", "chunk_coord"), &VoxelWorld::is_chunk_loaded);
		godot::ClassDB::bind_method(godot::D_METHOD("get_voxel", "global_cell"), &VoxelWorld::get_voxel);
		godot::ClassDB::bind_method(godot::D_METHOD("get_voxel_orientation", "global_cell"), &VoxelWorld::get_voxel_orientation);
		godot::ClassDB::bind_method(godot::D_METHOD("get_terrain_height_at", "world_x", "world_z"), &VoxelWorld::get_terrain_height_at);
		godot::ClassDB::bind_method(godot::D_METHOD("debug_generate_chunk", "chunk_coord"), &VoxelWorld::debug_generate_chunk);

		ADD_SIGNAL(godot::MethodInfo("chunk_loaded", godot::PropertyInfo(godot::Variant::VECTOR3I, "chunk_coord")));
		ADD_SIGNAL(godot::MethodInfo("chunk_unloaded", godot::PropertyInfo(godot::Variant::VECTOR3I, "chunk_coord")));
		ADD_SIGNAL(godot::MethodInfo("voxel_changed", godot::PropertyInfo(godot::Variant::VECTOR3I, "cell"), godot::PropertyInfo(godot::Variant::INT, "id")));
		ADD_SIGNAL(godot::MethodInfo("voxels_changed", godot::PropertyInfo(godot::Variant::INT, "count")));
	}

	VoxelWorld::~VoxelWorld()
	{
		_stop_worker();
	}

	void VoxelWorld::_ready()
	{
		_needs_restart = true;
	}

	void VoxelWorld::_exit_tree()
	{
		_stop_worker();
		for (auto &[coord, chunk] : _chunks)
		{
			if (chunk.mesh != nullptr)
			{
				chunk.mesh->queue_free();
				chunk.mesh = nullptr;
			}
			if (chunk.body != nullptr)
			{
				chunk.body->queue_free();
				chunk.body = nullptr;
			}
		}
		_chunks.clear();
	}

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
		_view_distance = std::clamp(distance, 0, 8);
	}

	int VoxelWorld::get_view_distance() const
	{
		return _view_distance;
	}

	void VoxelWorld::set_vertical_radius(int radius)
	{
		_vertical_radius = std::clamp(radius, 0, 4);
	}

	int VoxelWorld::get_vertical_radius() const
	{
		return _vertical_radius;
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

	void VoxelWorld::set_collision_enabled(bool enabled)
	{
		_collision_enabled = enabled;
	}

	bool VoxelWorld::get_collision_enabled() const
	{
		return _collision_enabled;
	}

	void VoxelWorld::reload_content()
	{
		_needs_restart = true;
	}

	void VoxelWorld::_stop_worker()
	{
		{
			const std::lock_guard<std::mutex> lock(_mutex);
			_stop = true;
			_pending.clear();
			_queued.clear();
			_completed.clear();
		}
		_cv.notify_all();
		if (_worker.joinable())
		{
			_worker.join();
		}
		_worker_running = false;
	}

	void VoxelWorld::_refresh_configuration()
	{
		_stop_worker();
		for (auto &[coord, chunk] : _chunks)
		{
			_free_chunk(chunk);
		}
		_chunks.clear();
		_loaded_triangles = 0;
		_worker_spec = MeshSpec();
		_material = default_shape_material();
		if (_registry.is_valid())
		{
			_worker_spec = _registry->make_mesh_spec();
			_material = _registry->make_material();
		}
		_worker_seed = _seed;
		_worker_chunk_size = _chunk_size;
		{
			const std::lock_guard<std::mutex> lock(_mutex);
			_stop = false;
			_pending.clear();
			_queued.clear();
			_completed.clear();
		}
		_worker = std::thread(&VoxelWorld::_worker_loop, this);
		_worker_running = true;
		_needs_restart = false;
	}

	void VoxelWorld::_start_worker()
	{
		_refresh_configuration();
	}

	void VoxelWorld::_worker_loop()
	{
		for (;;)
		{
			ChunkCoord coord;
			{
				std::unique_lock<std::mutex> lock(_mutex);
				_cv.wait(lock, [this]() { return _stop || !_pending.empty(); });
				if (_stop)
				{
					return;
				}
				coord = _pending.front();
				_pending.pop_front();
			}
			const double start = now_ms();
			Volume volume = _generate_volume(coord, _worker_seed, _worker_chunk_size);
			const double gen_end = now_ms();
			const MeshArrays arrays = build_volume_mesh(volume, _worker_spec, false);
			const double mesh_end = now_ms();
			ChunkResult result;
			result.coord = coord;
			result.volume = std::move(volume);
			result.arrays = arrays;
			result.generation_ms = gen_end - start;
			result.mesh_ms = mesh_end - gen_end;
			{
				const std::lock_guard<std::mutex> lock(_mutex);
				_completed.push_back(std::move(result));
			}
		}
	}

	void VoxelWorld::_drain_completed()
	{
		std::vector<ChunkResult> results;
		{
			const std::lock_guard<std::mutex> lock(_mutex);
			results.swap(_completed);
		}
		for (ChunkResult &result : results)
		{
			_queued.erase(result.coord);
			if (_chunks.find(result.coord) != _chunks.end())
			{
				continue;
			}
			_last_generation_ms = result.generation_ms;
			_last_mesh_ms = result.mesh_ms;
			++_generated_chunks;
			_load_result(std::move(result));
		}
	}

	void VoxelWorld::_load_result(ChunkResult &&result)
	{
		LoadedChunk chunk;
		chunk.volume = std::move(result.volume);
		_chunks[result.coord] = LoadedChunk();
		LoadedChunk &stored = _chunks[result.coord];
		stored.volume = std::move(chunk.volume);
		if (!result.arrays.indices.empty())
		{
			godot::MeshInstance3D *mesh_instance = memnew(godot::MeshInstance3D);
			mesh_instance->set_name("Chunk");
			mesh_instance->set_mesh(mesh_from_arrays(result.arrays, _material));
			const godot::Vector3 origin(
				static_cast<float>(result.coord.x * _chunk_size) * _voxel_size,
				static_cast<float>(result.coord.y * _chunk_size) * _voxel_size,
				static_cast<float>(result.coord.z * _chunk_size) * _voxel_size);
			mesh_instance->set_position(origin);
			add_child(mesh_instance);
			stored.mesh = mesh_instance;
			stored.triangles = result.arrays.triangle_count();
			_loaded_triangles += stored.triangles;
			if (_collision_enabled)
			{
				godot::StaticBody3D *body = memnew(godot::StaticBody3D);
				godot::CollisionShape3D *collision = memnew(godot::CollisionShape3D);
				collision->set_shape(collision_from_arrays(result.arrays));
				body->set_position(origin);
				body->add_child(collision);
				add_child(body);
				stored.body = body;
				stored.collision = collision;
			}
		}
		emit_signal("chunk_loaded", godot::Vector3i(result.coord.x, result.coord.y, result.coord.z));
	}

	void VoxelWorld::_free_chunk(LoadedChunk &chunk)
	{
		_loaded_triangles -= chunk.triangles;
		if (chunk.mesh != nullptr)
		{
			chunk.mesh->queue_free();
			chunk.mesh = nullptr;
		}
		if (chunk.body != nullptr)
		{
			chunk.body->queue_free();
			chunk.body = nullptr;
			chunk.collision = nullptr;
		}
		chunk.triangles = 0;
	}

	void VoxelWorld::_rebuild_chunk_nodes(const ChunkCoord &coord, LoadedChunk &chunk)
	{
		if (chunk.mesh != nullptr)
		{
			chunk.mesh->queue_free();
			chunk.mesh = nullptr;
		}
		if (chunk.body != nullptr)
		{
			chunk.body->queue_free();
			chunk.body = nullptr;
			chunk.collision = nullptr;
		}
		_loaded_triangles -= chunk.triangles;
		chunk.triangles = 0;
		MeshSpec spec = _registry.is_valid() ? _registry->make_mesh_spec() : MeshSpec();
		const MeshArrays arrays = build_volume_mesh(chunk.volume, spec, false);
		if (arrays.indices.empty())
		{
			return;
		}
		const godot::Vector3 origin(
			static_cast<float>(coord.x * _chunk_size) * _voxel_size,
			static_cast<float>(coord.y * _chunk_size) * _voxel_size,
			static_cast<float>(coord.z * _chunk_size) * _voxel_size);
		godot::MeshInstance3D *mesh_instance = memnew(godot::MeshInstance3D);
		mesh_instance->set_mesh(mesh_from_arrays(arrays, _material));
		mesh_instance->set_position(origin);
		add_child(mesh_instance);
		chunk.mesh = mesh_instance;
		chunk.triangles = arrays.triangle_count();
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

	void VoxelWorld::_update_streaming()
	{
		const ChunkCoord center = _chunk_coord_at(_target_position());
		const int horizontal = _view_distance;
		const int vertical = _vertical_radius;
		struct Candidate
		{
			ChunkCoord coord;
			int distance = 0;
		};
		std::vector<Candidate> candidates;
		for (int dx = -horizontal; dx <= horizontal; ++dx)
		{
			for (int dz = -horizontal; dz <= horizontal; ++dz)
			{
				if (dx * dx + dz * dz > horizontal * horizontal + horizontal)
				{
					continue;
				}
				for (int dy = -vertical; dy <= vertical; ++dy)
				{
					const ChunkCoord coord = _key_for(center.x + dx, center.y + dy, center.z + dz);
					if (coord.y < 0)
					{
						continue;
					}
					if (_chunks.find(coord) != _chunks.end() || _queued.find(coord) != _queued.end())
					{
						continue;
					}
					candidates.push_back({coord, dx * dx + dz * dz + 2 * dy * dy});
				}
			}
		}
		std::sort(candidates.begin(), candidates.end(), [](const Candidate &a, const Candidate &b) {
			return a.distance < b.distance;
		});
		if (!candidates.empty())
		{
			std::vector<ChunkCoord> to_queue;
			const std::lock_guard<std::mutex> lock(_mutex);
			for (const Candidate &candidate : candidates)
			{
				if (_queued.find(candidate.coord) == _queued.end())
				{
					_queued.insert(candidate.coord);
					_pending.push_back(candidate.coord);
					to_queue.push_back(candidate.coord);
				}
			}
			if (!to_queue.empty())
			{
				_cv.notify_one();
			}
		}
		for (auto it = _chunks.begin(); it != _chunks.end();)
		{
			const ChunkCoord coord = it->first;
			const int dx = coord.x - center.x;
			const int dz = coord.z - center.z;
			const int dy = coord.y - center.y;
			if (std::abs(dx) > horizontal + 1 || std::abs(dz) > horizontal + 1 || std::abs(dy) > vertical + 1)
			{
				emit_signal("chunk_unloaded", godot::Vector3i(coord.x, coord.y, coord.z));
				_free_chunk(it->second);
				it = _chunks.erase(it);
			}
			else
			{
				++it;
			}
		}
	}

	void VoxelWorld::_process(double delta)
	{
		(void)delta;
		if (_needs_restart)
		{
			_start_worker();
		}
		_drain_completed();
		_update_streaming();
	}

	Volume VoxelWorld::_generate_volume(const ChunkCoord &coord, int seed, int chunk_size) const
	{
		Volume volume;
		volume.allocate(godot::Vector3i(chunk_size, chunk_size, chunk_size));
		const int origin_x = coord.x * chunk_size;
		const int origin_y = coord.y * chunk_size;
		const int origin_z = coord.z * chunk_size;
		if (origin_y >= 40)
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
				const int height = _terrain_height(wx, wz, seed);
				for (int ly = 0; ly < chunk_size; ++ly)
				{
					const int wy = origin_y + ly;
					if (wy < 0 || wy > height)
					{
						continue;
					}
					int32_t id = IdStone;
					if (wy == height)
					{
						id = IdGrass;
					}
					else if (wy >= height - 3)
					{
						id = IdDirt;
					}
					volume.set(lx, ly, lz, id);
				}
			}
		}
		// Deterministic trees (trunks + leaf blobs, may cross chunk borders).
		for (int tz = origin_z - 2; tz < origin_z + chunk_size + 2; ++tz)
		{
			for (int tx = origin_x - 2; tx < origin_x + chunk_size + 2; ++tx)
			{
				if (in_plateau_tree_margin(tx, tz))
				{
					continue;
				}
				const std::uint64_t h = mix64(
					static_cast<std::uint64_t>(static_cast<std::uint32_t>(tx)) * 0x9e3779b185ebca87ull ^
					static_cast<std::uint64_t>(static_cast<std::uint32_t>(tz)) * 0xc2b2ae3d27d4eb4full ^
					static_cast<std::uint64_t>(static_cast<std::uint32_t>(seed)) * 0x165667b19e3779f9ull);
				if ((h & 0xff) != 0)
				{
					continue;
				}
				const int height = _terrain_height(tx, tz, seed);
				if (height < 7)
				{
					continue;
				}
				const int trunk_height = 4 + static_cast<int>((h >> 8) & 1);
				for (int y = height + 1; y <= height + trunk_height; ++y)
				{
					const int lx = tx - origin_x;
					const int ly = y - origin_y;
					const int lz = tz - origin_z;
					if (lx >= 0 && lx < chunk_size && ly >= 0 && ly < chunk_size && lz >= 0 && lz < chunk_size)
					{
						volume.set(lx, ly, lz, IdWood);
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
									volume.set(lx, ly, lz, IdLeaves);
								}
							}
						}
					}
				}
			}
		}
		return volume;
	}

	int VoxelWorld::_terrain_height(int world_x, int world_z, int seed) const
	{
		if (in_spawn_plateau(world_x, world_z))
		{
			return kPlateauTopCell;
		}
		const float n = terrain_noise(static_cast<float>(world_x), static_cast<float>(world_z), seed);
		return std::clamp(6 + static_cast<int>(std::round(n * 10.0f)), 3, 24);
	}

	int VoxelWorld::get_terrain_height_at(int world_x, int world_z) const
	{
		return _terrain_height(world_x, world_z, _seed);
	}

	godot::Dictionary VoxelWorld::debug_generate_chunk(const godot::Vector3i &chunk_coord) const
	{
		const Volume volume = _generate_volume({chunk_coord.x, chunk_coord.y, chunk_coord.z}, _seed, _chunk_size);
		godot::Dictionary result;
		result["hash"] = godot::String(hex_hash(volume_hash(volume)).c_str());
		result["voxel_count"] = volume.voxel_count();
		result["size"] = volume.size;
		return result;
	}

	godot::Dictionary VoxelWorld::get_stats() const
	{
		godot::Dictionary stats;
		stats["loaded_chunks"] = static_cast<int>(_chunks.size());
		stats["generated_chunks"] = _generated_chunks;
		stats["loaded_triangles"] = _loaded_triangles;
		stats["view_distance"] = _view_distance;
		stats["vertical_radius"] = _vertical_radius;
		stats["chunk_size"] = _chunk_size;
		stats["last_generation_ms"] = _last_generation_ms;
		stats["last_mesh_ms"] = _last_mesh_ms;
		return stats;
	}

	bool VoxelWorld::set_voxel(const godot::Vector3i &global_cell, int id)
	{
		return set_voxel_oriented(global_cell, id, 0, false);
	}

	bool VoxelWorld::set_voxel_oriented(const godot::Vector3i &global_cell, int id, int horizontal_turns, bool vertical_flip)
	{
		const ChunkCoord key = _chunk_coord_for_cell(global_cell);
		auto it = _chunks.find(key);
		if (it == _chunks.end())
		{
			return false;
		}
		const godot::Vector3i local(
			global_cell.x - key.x * _chunk_size,
			global_cell.y - key.y * _chunk_size,
			global_cell.z - key.z * _chunk_size);
		if (!it->second.volume.in_bounds(local.x, local.y, local.z))
		{
			return false;
		}
		const int turns = ((horizontal_turns % 4) + 4) % 4;
		const std::uint8_t orientation = static_cast<std::uint8_t>(turns | (vertical_flip ? 4 : 0));
		it->second.volume.set_oriented(local.x, local.y, local.z, id, orientation);
		_rebuild_chunk_nodes(key, it->second);
		emit_signal("voxel_changed", global_cell, id);
		return true;
	}

	int VoxelWorld::apply_voxel_edits(const godot::Array &edits)
	{
		std::set<ChunkCoord> dirty;
		int applied = 0;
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
			auto it = _chunks.find(key);
			if (it == _chunks.end())
			{
				continue;
			}
			const godot::Vector3i local(
				cell.x - key.x * _chunk_size,
				cell.y - key.y * _chunk_size,
				cell.z - key.z * _chunk_size);
			if (!it->second.volume.in_bounds(local.x, local.y, local.z))
			{
				continue;
			}
			const int clamped_turns = ((turns % 4) + 4) % 4;
			const std::uint8_t orientation = static_cast<std::uint8_t>(clamped_turns | (flip ? 4 : 0));
			it->second.volume.set_oriented(local.x, local.y, local.z, id, orientation);
			dirty.insert(key);
			++applied;
		}
		for (const ChunkCoord &key : dirty)
		{
			auto it = _chunks.find(key);
			if (it != _chunks.end())
			{
				_rebuild_chunk_nodes(key, it->second);
			}
		}
		if (applied > 0)
		{
			emit_signal("voxels_changed", applied);
		}
		return applied;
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
		return it->second.volume.at(local.x, local.y, local.z);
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
		return it->second.volume.orientation_at(local.x, local.y, local.z);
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
