#pragma once

#include <memory>

#include <godot_cpp/classes/node.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/string.hpp>
#include <godot_cpp/variant/vector3i.hpp>

namespace vx
{
	/// Native C++ world-generation engine. Data-only profiles (fields/rules), prefabs,
	/// placement/scatter passes, caves/ores/replace passes and chunk generation run in native
	/// code with a persistent column cache, prefab chunk-bucket buffer and native worker
	/// threads (std::thread pool). `attach(world)` switches a VoxelWorld to remote-source
	/// mode, listens to `chunk_requested`, generates chunks in parallel and supplies finished
	/// volumes on the main thread (Node `_process`). The GDScript `VoxelGenerator` pass
	/// pipeline remains available for custom/script passes; production/world data pipelines
	/// should use this native engine.
	class VoxelNativeGenerator : public godot::Node
	{
		GDCLASS(VoxelNativeGenerator, godot::Node)

	private:
		struct Impl;
		std::unique_ptr<Impl> _impl;

	protected:
		static void _bind_methods();

	public:
		VoxelNativeGenerator();
		~VoxelNativeGenerator() override;

		void _ready() override;
		void _process(double delta) override;
		void _exit_tree() override;

		void set_seed(int p_seed);
		[[nodiscard]] int get_seed() const;
		void set_chunk_size(int p_size);
		[[nodiscard]] int get_chunk_size() const;
		void set_worker_threads(int p_threads);
		[[nodiscard]] int get_worker_threads() const;
		[[nodiscard]] int get_column_cache_limit() const;
		void set_column_cache_limit(int limit);

		void register_prefab(const godot::String &id, const godot::Dictionary &data);
		void add_empty_pass(const godot::String &pass_name = "empty_chunk");
		void add_data_pass(const godot::Dictionary &data, const godot::Dictionary &voxel_map = godot::Dictionary(), const godot::String &pass_name = "height");
		void add_caves(const godot::Dictionary &config);
		void add_ore_veins(const godot::Dictionary &config);
		void add_replace(const godot::Dictionary &config);
		void add_placement(const godot::Dictionary &config);
		void add_scatter(const godot::Dictionary &config);
		void clear_configuration();

		[[nodiscard]] godot::Array get_pass_names() const;
		[[nodiscard]] godot::Dictionary describe() const;
		[[nodiscard]] godot::Array get_generated_markers(const godot::String &tag = "") const;
		void clear_generated_markers();
		[[nodiscard]] godot::Dictionary prefab_buffer_stats() const;
		void clear_prefab_buffer();
		[[nodiscard]] godot::Dictionary column_stats() const;
		void clear_column_cache();
		[[nodiscard]] int sample_height(int world_x, int world_z);
		[[nodiscard]] godot::Dictionary get_column_info(int world_x, int world_z);
		[[nodiscard]] godot::Dictionary generate_chunk(const godot::Vector3i &coord);
		[[nodiscard]] godot::Dictionary get_stats() const;
		[[nodiscard]] int get_generated_chunks() const;
		[[nodiscard]] double get_total_generation_ms() const;
		[[nodiscard]] godot::Dictionary get_last_stats() const;

		void attach(godot::Node *p_world);
		void detach();
		[[nodiscard]] bool is_attached() const;

	private:
		void _on_chunk_requested(const godot::Vector3i &coord);
	};
}
