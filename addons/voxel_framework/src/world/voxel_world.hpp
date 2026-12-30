#pragma once

#include <atomic>
#include <condition_variable>
#include <deque>
#include <map>
#include <mutex>
#include <set>
#include <thread>
#include <vector>

#include <godot_cpp/classes/collision_shape3d.hpp>
#include <godot_cpp/classes/mesh_instance3d.hpp>
#include <godot_cpp/classes/node3d.hpp>
#include <godot_cpp/classes/standard_material3d.hpp>
#include <godot_cpp/classes/static_body3d.hpp>
#include <godot_cpp/variant/array.hpp>

#include "voxel_content.hpp"
#include "voxel_mesh.hpp"

namespace vx
{
	struct ChunkCoord
	{
		int x = 0;
		int y = 0;
		int z = 0;

		[[nodiscard]] bool operator<(const ChunkCoord &other) const noexcept
		{
			if (x != other.x)
			{
				return x < other.x;
			}
			if (y != other.y)
			{
				return y < other.y;
			}
			return z < other.z;
		}
		[[nodiscard]] bool operator==(const ChunkCoord &other) const noexcept
		{
			return x == other.x && y == other.y && z == other.z;
		}
	};

	/// Server-style voxel world: 3D chunk grid, deterministic terrain generation on a
	/// worker thread, streaming around a target, shape-aware meshing, collision bodies,
	/// DDA raycast and voxel edits.
	class VoxelWorld : public godot::Node3D
	{
		GDCLASS(VoxelWorld, godot::Node3D)

	private:
		struct ChunkResult
		{
			ChunkCoord coord;
			Volume volume;
			MeshArrays arrays;
			double generation_ms = 0.0;
			double mesh_ms = 0.0;
		};

		struct LoadedChunk
		{
			Volume volume;
			godot::MeshInstance3D *mesh = nullptr;
			godot::StaticBody3D *body = nullptr;
			godot::CollisionShape3D *collision = nullptr;
			int triangles = 0;
		};

		godot::Ref<VoxelRegistry> _registry;
		int _seed = 1337;
		float _voxel_size = 1.0f;
		int _chunk_size = 16;
		int _view_distance = 3;
		int _vertical_radius = 2;
		godot::Vector3 _stream_center{0.0f, 16.0f, 0.0f};
		godot::NodePath _stream_target;
		bool _collision_enabled = true;
		bool _needs_restart = true;

		std::thread _worker;
		mutable std::mutex _mutex;
		std::condition_variable _cv;
		std::deque<ChunkCoord> _pending;
		std::set<ChunkCoord> _queued;
		std::vector<ChunkResult> _completed;
		bool _stop = false;
		bool _worker_running = false;

		MeshSpec _worker_spec;
		godot::Ref<godot::StandardMaterial3D> _material;
		int _worker_seed = 1337;
		int _worker_chunk_size = 16;

		std::map<ChunkCoord, LoadedChunk> _chunks;
		int _generated_chunks = 0;
		int _loaded_triangles = 0;
		double _last_generation_ms = 0.0;
		double _last_mesh_ms = 0.0;

		void _stop_worker();
		void _start_worker();
		void _worker_loop();
		void _drain_completed();
		void _refresh_configuration();
		void _update_streaming();
		void _queue_neighbors(const ChunkCoord &coord);
		[[nodiscard]] godot::Vector3 _target_position() const;
		[[nodiscard]] ChunkCoord _chunk_coord_at(const godot::Vector3 &position) const;
		[[nodiscard]] ChunkCoord _chunk_coord_for_cell(const godot::Vector3i &cell) const;
		[[nodiscard]] ChunkCoord _key_for(int x, int y, int z) const;
		void _load_result(ChunkResult &&result);
		void _free_chunk(LoadedChunk &chunk);
		void _rebuild_chunk_nodes(const ChunkCoord &coord, LoadedChunk &chunk);
		[[nodiscard]] Volume _generate_volume(const ChunkCoord &coord, int seed, int chunk_size) const;
		[[nodiscard]] int _terrain_height(int world_x, int world_z, int seed) const;

	protected:
		static void _bind_methods();

	public:
		VoxelWorld() = default;
		~VoxelWorld() override;
		void _ready() override;
		void _process(double delta) override;
		void _exit_tree() override;

		void set_registry(const godot::Ref<VoxelRegistry> &registry);
		[[nodiscard]] godot::Ref<VoxelRegistry> get_registry() const;
		void set_seed(int seed);
		[[nodiscard]] int get_seed() const;
		void set_voxel_size(float size);
		[[nodiscard]] float get_voxel_size() const;
		void set_chunk_size(int size);
		[[nodiscard]] int get_chunk_size() const;
		void set_view_distance(int distance);
		[[nodiscard]] int get_view_distance() const;
		void set_vertical_radius(int radius);
		[[nodiscard]] int get_vertical_radius() const;
		void set_stream_center(const godot::Vector3 &center);
		[[nodiscard]] godot::Vector3 get_stream_center() const;
		void set_stream_target(const godot::NodePath &path);
		[[nodiscard]] godot::NodePath get_stream_target() const;
		void set_collision_enabled(bool enabled);
		[[nodiscard]] bool get_collision_enabled() const;

		void reload_content();
		[[nodiscard]] godot::Dictionary get_stats() const;
		[[nodiscard]] godot::Dictionary raycast_voxel(const godot::Vector3 &from, const godot::Vector3 &direction, float max_distance) const;
		bool set_voxel(const godot::Vector3i &global_cell, int id);
		bool set_voxel_oriented(const godot::Vector3i &global_cell, int id, int horizontal_turns, bool vertical_flip);
		int apply_voxel_edits(const godot::Array &edits);
		[[nodiscard]] bool is_chunk_loaded(const godot::Vector3i &chunk_coord) const;
		[[nodiscard]] int get_voxel(const godot::Vector3i &global_cell) const;
		[[nodiscard]] int get_voxel_orientation(const godot::Vector3i &global_cell) const;
		[[nodiscard]] int get_terrain_height_at(int world_x, int world_z) const;
		[[nodiscard]] godot::Dictionary debug_generate_chunk(const godot::Vector3i &chunk_coord) const;
	};
}
