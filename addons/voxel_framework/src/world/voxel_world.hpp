#pragma once

#include <array>
#include <condition_variable>
#include <cstdint>
#include <map>
#include <memory>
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
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>

#include "voxel_content.hpp"
#include "voxel_mesh.hpp"
#include "voxel_mesher.hpp"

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

	struct NoiseOctave
	{
		float frequency = 0.05f;
		float weight = 1.0f;
		float offset_x = 0.0f;
		float offset_y = 0.0f;
		int seed_offset = 0;
	};

	/// Data-driven built-in terrain generator profile (configurable from GDScript via
	/// VoxelWorld.terrain_profile). Defaults reproduce the framework starter terrain; games
	/// override height noise/layers/trees/plateau for their own world identity.
	struct TerrainProfile
	{
		float base_height = 6.0f;
		float amplitude = 10.0f;
		int min_height = 3;
		int max_height = 24;
		int cutoff_y = 40;
		std::vector<NoiseOctave> octaves;
		int32_t layer_surface = 3;
		int32_t layer_subsurface = 2;
		int32_t layer_fill = 1;
		int subsurface_depth = 3;
		bool trees_enabled = true;
		int tree_density = 256;
		int tree_min_surface = 7;
		int tree_trunk_min = 4;
		int tree_trunk_max = 5;
		int32_t tree_trunk_id = 4;
		int32_t tree_leaf_id = 5;
		bool plateau_enabled = true;
		int plateau_min_x = -14;
		int plateau_max_x = 15;
		int plateau_min_z = -19;
		int plateau_max_z = 30;
		int plateau_top = 10;
		int plateau_tree_margin = 3;
	};

	/// Authoritative voxel world: 3D chunk grid with worker-thread generation + occlusion
	/// meshing, immutable volume snapshots shared with workers, multi-observer streaming
	/// (local player + extra observers such as networked players), synchronous edits
	/// with neighbour-aware remeshing and an optional remote chunk source for clients.
	class VoxelWorld : public godot::Node3D
	{
		GDCLASS(VoxelWorld, godot::Node3D)

	private:
		struct StreamObserver
		{
			std::int64_t id = 0;
			godot::Vector3 position{};
			godot::NodePath target;
			int view_distance = -1; // -1 uses the world default
			int vertical_radius = -1;
			int priority = 0;
		};

		struct ObserverRuntime
		{
			std::int64_t id = 0;
			godot::Vector3 position{};
			ChunkCoord center{};
			int view_distance = 0;
			int vertical_radius = 0;
			int priority = 0;
		};

		struct ObserverState
		{
			ChunkCoord center{};
			int view_distance = 0;
			int vertical_radius = 0;
			int priority = 0;

			[[nodiscard]] bool operator==(const ObserverState &other) const noexcept
			{
				return center == other.center && view_distance == other.view_distance &&
					   vertical_radius == other.vertical_radius && priority == other.priority;
			}
		};

		struct VolumeSnapshot
		{
			VolumePtr volume;
			std::uint64_t version = 0;
		};

		struct MeshJob
		{
			ChunkCoord coord;
			bool generate = true;
			std::uint64_t version = 0;
			VolumePtr target;
			std::array<VolumePtr, kDirectionCount> neighbours{};
			std::int64_t cost = 0;
		};

		struct ChunkResult
		{
			ChunkCoord coord;
			bool remesh = false;
			std::uint64_t version = 0;
			VolumePtr volume;
			std::array<std::uint64_t, kDirectionCount> seen_neighbour_versions{};
			MeshArrays arrays;
			MeshStats stats;
			double generation_ms = 0.0;
			double mesh_ms = 0.0;
		};

		struct LoadedChunk
		{
			VolumePtr volume;
			std::uint64_t volume_version = 0;
			std::uint64_t mesh_version = 0;
			godot::MeshInstance3D *mesh = nullptr;
			godot::MeshInstance3D *mesh_translucent = nullptr;
			godot::StaticBody3D *body = nullptr;
			godot::CollisionShape3D *collision = nullptr;
			int triangles = 0;
			int translucent_triangles = 0;
			int vertices = 0;
		};

		struct LocalEdit
		{
			int x = 0;
			int y = 0;
			int z = 0;
			int32_t id = 0;
			std::uint8_t orientation = 0;
		};

		// World configuration.
		godot::Ref<VoxelRegistry> _registry;
		int _seed = 1337;
		float _voxel_size = 1.0f;
		int _chunk_size = 16;
		int _view_distance = 3;
		int _vertical_radius = 2;
		int _stream_priority = 0;
		int _worker_threads = 2;
		bool _remote_source = false;
		bool _local_observer_enabled = true;
		godot::Vector3 _stream_center{0.0f, 16.0f, 0.0f};
		godot::NodePath _stream_target;
		TerrainProfile _terrain_profile;
		TerrainProfile _worker_terrain_profile;
		bool _collision_enabled = true;
		bool _needs_restart = true;
		bool _stream_dirty = true;

		// Worker pipeline state guarded by _mutex.
		mutable std::mutex _mutex;
		std::condition_variable _cv;
		std::vector<MeshJob> _jobs; // binary heap, highest priority at front
		std::vector<ChunkResult> _completed;
		std::map<ChunkCoord, VolumeSnapshot> _snapshots;
		std::set<ChunkCoord> _queued_generate;
		int _pending_remesh = 0;
		bool _stop = false;
		std::vector<std::thread> _workers;
		MeshSpecPtr _worker_spec;
		std::shared_ptr<OcclusionCache> _worker_cache;
		int _worker_seed = 1337;
		int _worker_chunk_size = 16;

		// Main-thread world state.
		std::unique_ptr<Mesher> _main_mesher;
		godot::Ref<godot::StandardMaterial3D> _material;
		godot::Ref<godot::StandardMaterial3D> _translucent_material;
		std::map<ChunkCoord, LoadedChunk> _chunks;
		std::uint64_t _next_version = 0;

		// Multi-observer streaming state (main thread only).
		std::map<std::int64_t, StreamObserver> _observers; // extra observers, id > 0
		std::map<std::int64_t, ObserverState> _observer_state;
		std::map<std::int64_t, std::vector<ChunkCoord>> _observer_chunks;
		std::map<ChunkCoord, std::int64_t> _wanted_costs;
		std::set<ChunkCoord> _requested;

		// Diagnostics (main thread).
		int _generated_chunks = 0;
		int _remeshed_chunks = 0;
		int _loaded_triangles = 0;
		double _last_generation_ms = 0.0;
		double _last_mesh_ms = 0.0;
		MeshStats _last_mesh_stats;
		MeshStats _total_mesh_stats;

		void _stop_workers();
		void _start_workers();
		void _worker_loop();
		void _refresh_configuration();
		void _drain_completed();
		void _update_streaming();
		void _recompute_streaming(const std::vector<ObserverRuntime> &observers);
		void _accept_generated(ChunkResult &&result);
		void _accept_remeshed(ChunkResult &&result);
		void _install_chunk(
			const ChunkCoord &coord,
			VolumePtr volume,
			const MeshArrays &arrays,
			const MeshStats &stats,
			const std::array<std::uint64_t, kDirectionCount> &seen_neighbour_versions);
		void _reconcile_loaded_chunk(
			const ChunkCoord &coord,
			const Volume &volume,
			const std::array<std::uint64_t, kDirectionCount> &seen_neighbour_versions);
		void _queue_remesh(const ChunkCoord &coord, std::int64_t cost = -1000000);
		void _cancel_remesh_jobs(const std::set<ChunkCoord> &coords);
		void _record_mesh_stats(const MeshStats &stats, double mesh_ms);

		[[nodiscard]] godot::Vector3 _target_position() const;
		[[nodiscard]] godot::Vector3 _observer_position(const StreamObserver &observer) const;
		[[nodiscard]] std::vector<ObserverRuntime> _collect_observers() const;
		[[nodiscard]] ChunkCoord _chunk_coord_at(const godot::Vector3 &position) const;
		[[nodiscard]] ChunkCoord _chunk_coord_for_cell(const godot::Vector3i &cell) const;
		[[nodiscard]] ChunkCoord _key_for(int x, int y, int z) const;
		[[nodiscard]] static ChunkCoord _offset_coord(const ChunkCoord &coord, int direction) noexcept;
		[[nodiscard]] static bool _job_lower_priority(const MeshJob &a, const MeshJob &b) noexcept;

		void _free_chunk_nodes(LoadedChunk &chunk);
		void _apply_mesh(LoadedChunk &chunk, const ChunkCoord &coord, const MeshArrays &arrays);
		[[nodiscard]] bool _boundary_layer_has_solid(const Volume &volume, int direction) const noexcept;
		[[nodiscard]] bool _boundary_planes_interact(const Volume &a, int direction, const Volume &b) const noexcept;

		void _publish_snapshot(const ChunkCoord &coord, const VolumePtr &volume, std::uint64_t volume_version);
		void _remove_snapshot(const ChunkCoord &coord);
		void _capture_neighbours_locked(
			const ChunkCoord &coord,
			std::array<VolumePtr, kDirectionCount> &out_volumes,
			std::array<std::uint64_t, kDirectionCount> &out_versions) const;
		void _capture_target_locked(
			const ChunkCoord &coord,
			VolumePtr &out_target,
			std::array<VolumePtr, kDirectionCount> &out_neighbours) const;
		int _apply_edits(std::map<ChunkCoord, std::vector<LocalEdit>> &edits, std::vector<godot::Dictionary> *applied_edits = nullptr);

		[[nodiscard]] static TerrainProfile _parse_terrain_profile(const godot::Dictionary &config);
		[[nodiscard]] static godot::Dictionary _terrain_profile_to_dict(const TerrainProfile &profile);
		[[nodiscard]] Volume _generate_volume(const ChunkCoord &coord, int seed, int chunk_size, const TerrainProfile &profile) const;

	protected:
		static void _bind_methods();

	public:
		VoxelWorld();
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
		void set_stream_priority(int priority);
		[[nodiscard]] int get_stream_priority() const;
		void set_worker_threads(int threads);
		[[nodiscard]] int get_worker_threads() const;
		void set_stream_center(const godot::Vector3 &center);
		[[nodiscard]] godot::Vector3 get_stream_center() const;
		void set_stream_target(const godot::NodePath &path);
		[[nodiscard]] godot::NodePath get_stream_target() const;
		void set_terrain_profile(const godot::Dictionary &profile);
		[[nodiscard]] godot::Dictionary get_terrain_profile() const;
		void set_collision_enabled(bool enabled);
		[[nodiscard]] bool get_collision_enabled() const;
		void set_local_observer_enabled(bool enabled);
		[[nodiscard]] bool get_local_observer_enabled() const;

		// Multi-observer streaming (extra observers, id > 0; id 0 is the local observer).
		bool set_stream_observer(std::int64_t id, const godot::Vector3 &position, int view_distance = -1, int vertical_radius = -1, int priority = 0);
		bool set_stream_observer_target(std::int64_t id, const godot::NodePath &target, int view_distance = -1, int vertical_radius = -1, int priority = 0);
		bool remove_stream_observer(std::int64_t id);
		void clear_stream_observers();
		[[nodiscard]] godot::Array get_stream_observers() const;
		[[nodiscard]] godot::Array get_observer_chunks(std::int64_t id) const;
		[[nodiscard]] godot::Array get_wanted_chunks() const;
		[[nodiscard]] godot::Array get_loaded_chunks() const;

		// Network-facing chunk source/sink (client side streaming).
		void set_remote_source(bool enabled);
		[[nodiscard]] bool get_remote_source() const;
		bool supply_chunk_volume(const godot::Vector3i &coord, const godot::PackedInt32Array &ids, const godot::PackedByteArray &orientations);
		[[nodiscard]] godot::Dictionary export_chunk_volume(const godot::Vector3i &coord) const;

		void reload_content();
		[[nodiscard]] godot::Dictionary get_stats() const;
		[[nodiscard]] godot::Dictionary get_chunk_info(const godot::Vector3i &chunk_coord) const;
		[[nodiscard]] godot::Dictionary raycast_voxel(const godot::Vector3 &from, const godot::Vector3 &direction, float max_distance) const;
		bool set_voxel(const godot::Vector3i &global_cell, int id);
		bool set_voxel_oriented(const godot::Vector3i &global_cell, int id, int horizontal_turns, bool vertical_flip);
		int apply_voxel_edits(const godot::Array &edits);
		[[nodiscard]] bool is_chunk_loaded(const godot::Vector3i &chunk_coord) const;
		[[nodiscard]] int get_voxel(const godot::Vector3i &global_cell) const;
		[[nodiscard]] int get_voxel_orientation(const godot::Vector3i &global_cell) const;
		[[nodiscard]] int get_terrain_height_at(int world_x, int world_z) const;
		[[nodiscard]] godot::Dictionary debug_generate_chunk(const godot::Vector3i &chunk_coord) const;
		[[nodiscard]] godot::Dictionary generate_chunk_volume(const godot::Vector3i &chunk_coord) const;
	};
}
