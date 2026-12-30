#include "voxel_generator_native.hpp"
#include "voxel_world.hpp"

#include <algorithm>
#include <atomic>
#include <chrono>
#include <cmath>
#include <condition_variable>
#include <cstdint>
#include <deque>
#include <limits>
#include <mutex>
#include <string>
#include <thread>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <vector>

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/callable.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/string.hpp>
#include <godot_cpp/variant/vector3.hpp>

namespace vx
{
	namespace
	{
		int64_t read_int_variant(const godot::Variant &value, int64_t fallback)
		{
			if (value.get_type() == godot::Variant::INT || value.get_type() == godot::Variant::FLOAT)
			{
				return static_cast<int64_t>(std::llround(static_cast<double>(value)));
			}
			return fallback;
		}

		double read_double_variant(const godot::Variant &value, double fallback)
		{
			if (value.get_type() == godot::Variant::INT || value.get_type() == godot::Variant::FLOAT)
			{
				return static_cast<double>(value);
			}
			return fallback;
		}

		bool read_bool_variant(const godot::Variant &value, bool fallback)
		{
			if (value.get_type() == godot::Variant::BOOL)
			{
				return static_cast<bool>(value);
			}
			return fallback;
		}

		std::string read_string_variant(const godot::Variant &value, const char *fallback = "")
		{
			if (value.get_type() == godot::Variant::STRING || value.get_type() == godot::Variant::STRING_NAME)
			{
				return std::string(godot::String(value).utf8().get_data());
			}
			return std::string(fallback);
		}

		godot::Dictionary sub_dict(const godot::Dictionary &parent, const char *key)
		{
			if (!parent.has(key))
			{
				return {};
			}
			const godot::Variant value = parent[key];
			return value.get_type() == godot::Variant::DICTIONARY ? godot::Dictionary(value) : godot::Dictionary();
		}

		godot::Array sub_array(const godot::Dictionary &parent, const char *key)
		{
			if (!parent.has(key))
			{
				return {};
			}
			const godot::Variant value = parent[key];
			return value.get_type() == godot::Variant::ARRAY ? godot::Array(value) : godot::Array();
		}

		int read_dict_int(const godot::Dictionary &dict, const char *key, int fallback)
		{
			return dict.has(key) ? static_cast<int>(read_int_variant(dict[key], fallback)) : fallback;
		}

		double read_dict_double(const godot::Dictionary &dict, const char *key, double fallback)
		{
			return dict.has(key) ? read_double_variant(dict[key], fallback) : fallback;
		}

		bool read_dict_bool(const godot::Dictionary &dict, const char *key, bool fallback)
		{
			return dict.has(key) ? read_bool_variant(dict[key], fallback) : fallback;
		}

		std::string read_dict_string(const godot::Dictionary &dict, const char *key, const char *fallback = "")
		{
			return dict.has(key) ? read_string_variant(dict[key], fallback) : std::string(fallback);
		}

		godot::Vector3i read_vec3i(const godot::Variant &value, godot::Vector3i fallback = godot::Vector3i(0, 0, 0))
		{
			if (value.get_type() == godot::Variant::VECTOR3I)
			{
				return godot::Vector3i(value);
			}
			if (value.get_type() == godot::Variant::VECTOR3)
			{
				const godot::Vector3 v = godot::Vector3(value);
				return godot::Vector3i(static_cast<int>(std::llround(v.x)), static_cast<int>(std::llround(v.y)), static_cast<int>(std::llround(v.z)));
			}
			if (value.get_type() == godot::Variant::ARRAY)
			{
				const godot::Array arr = godot::Array(value);
				if (arr.size() >= 3)
				{
					return godot::Vector3i(
						static_cast<int>(std::llround(read_double_variant(arr[0], 0.0))),
						static_cast<int>(std::llround(read_double_variant(arr[1], 0.0))),
						static_cast<int>(std::llround(read_double_variant(arr[2], 0.0))));
				}
			}
			return fallback;
		}

		godot::Vector3 read_vec3(const godot::Variant &value, godot::Vector3 fallback = godot::Vector3(0, 0, 0))
		{
			if (value.get_type() == godot::Variant::VECTOR3)
			{
				return godot::Vector3(value);
			}
			if (value.get_type() == godot::Variant::VECTOR3I)
			{
				const godot::Vector3i v = godot::Vector3i(value);
				return godot::Vector3(static_cast<float>(v.x), static_cast<float>(v.y), static_cast<float>(v.z));
			}
			if (value.get_type() == godot::Variant::ARRAY)
			{
				const godot::Array arr = godot::Array(value);
				if (arr.size() >= 3)
				{
					return godot::Vector3(
						static_cast<float>(read_double_variant(arr[0], 0.0)),
						static_cast<float>(read_double_variant(arr[1], 0.0)),
						static_cast<float>(read_double_variant(arr[2], 0.0)));
				}
			}
			return fallback;
		}

		int floor_div(int value, int divisor)
		{
			int q = value / divisor;
			const int r = value % divisor;
			if (r != 0 && ((r < 0) != (divisor < 0)))
			{
				--q;
			}
			return q;
		}

		uint32_t mix32(uint32_t x)
		{
			x ^= x >> 16;
			x *= 0x7feb352dU;
			x ^= x >> 15;
			x *= 0x846ca68bU;
			x ^= x >> 16;
			return x;
		}

		uint32_t hash2u(int x, int z, uint32_t seed)
		{
			uint32_t h = static_cast<uint32_t>(x) * 374761393U;
			h ^= static_cast<uint32_t>(z) * 668265263U;
			h ^= seed * 2246822519U;
			return mix32(h);
		}

		double hash_unit2(int x, int z, int salt, int seed)
		{
			return static_cast<double>(hash2u(x, z, static_cast<uint32_t>(seed + salt * 1442695041))) / 4294967296.0;
		}

		double hash_unit3(int x, int y, int z, int salt, int seed)
		{
			uint32_t h = static_cast<uint32_t>(x) * 374761393U;
			h ^= static_cast<uint32_t>(y) * 668265263U;
			h ^= static_cast<uint32_t>(z) * 2147483647U;
			h ^= static_cast<uint32_t>(seed + salt * 1442695041) * 2246822519U;
			return static_cast<double>(mix32(h)) / 4294967296.0;
		}

		uint32_t hash3u(int x, int y, int z, uint32_t seed)
		{
			uint32_t h = static_cast<uint32_t>(x) * 374761393U;
			h ^= static_cast<uint32_t>(y) * 668265263U;
			h ^= static_cast<uint32_t>(z) * 2147483647U;
			h ^= seed * 2246822519U;
			return mix32(h);
		}

		double fade(double t)
		{
			return t * t * t * (t * (t * 6.0 - 15.0) + 10.0);
		}

		double grad2(uint32_t hash, double x, double y)
		{
			switch (hash & 7U)
			{
			case 0: return x + y;
			case 1: return -x + y;
			case 2: return x - y;
			case 3: return -x - y;
			case 4: return x;
			case 5: return -x;
			case 6: return y;
			default: return -y;
			}
		}

		double perlin2(double x, double z, uint32_t seed)
		{
			const int ix = static_cast<int>(std::floor(x));
			const int iz = static_cast<int>(std::floor(z));
			const double fx = x - static_cast<double>(ix);
			const double fz = z - static_cast<double>(iz);
			const double u = fade(fx);
			const double v = fade(fz);
			const double n00 = grad2(hash2u(ix, iz, seed), fx, fz);
			const double n10 = grad2(hash2u(ix + 1, iz, seed), fx - 1.0, fz);
			const double n01 = grad2(hash2u(ix, iz + 1, seed), fx, fz - 1.0);
			const double n11 = grad2(hash2u(ix + 1, iz + 1, seed), fx - 1.0, fz - 1.0);
			const double nx0 = n00 + (n10 - n00) * u;
			const double nx1 = n01 + (n11 - n01) * u;
			return (nx0 + (nx1 - nx0) * v) * 0.70710678;
		}

		double value2(double x, double z, uint32_t seed)
		{
			const int ix = static_cast<int>(std::floor(x));
			const int iz = static_cast<int>(std::floor(z));
			const double fx = fade(x - static_cast<double>(ix));
			const double fz = fade(z - static_cast<double>(iz));
			const double a = hash2u(ix, iz, seed) / 4294967296.0;
			const double b = hash2u(ix + 1, iz, seed) / 4294967296.0;
			const double c = hash2u(ix, iz + 1, seed) / 4294967296.0;
			const double d = hash2u(ix + 1, iz + 1, seed) / 4294967296.0;
			const double nx0 = a + (b - a) * fx;
			const double nx1 = c + (d - c) * fx;
			return (nx0 + (nx1 - nx0) * fz) * 2.0 - 1.0;
		}

		double value3(double x, double y, double z, uint32_t seed)
		{
			const int ix = static_cast<int>(std::floor(x));
			const int iy = static_cast<int>(std::floor(y));
			const int iz = static_cast<int>(std::floor(z));
			const double fx = fade(x - static_cast<double>(ix));
			const double fy = fade(y - static_cast<double>(iy));
			const double fz = fade(z - static_cast<double>(iz));
			auto at = [seed](int ax, int ay, int az) {
				return hash3u(ax, ay, az, seed) / 4294967296.0;
			};
			const double x00 = at(ix, iy, iz) + (at(ix + 1, iy, iz) - at(ix, iy, iz)) * fx;
			const double x10 = at(ix, iy + 1, iz) + (at(ix + 1, iy + 1, iz) - at(ix, iy + 1, iz)) * fx;
			const double x01 = at(ix, iy, iz + 1) + (at(ix + 1, iy, iz + 1) - at(ix, iy, iz + 1)) * fx;
			const double x11 = at(ix, iy + 1, iz + 1) + (at(ix + 1, iy + 1, iz + 1) - at(ix, iy + 1, iz + 1)) * fx;
			const double y0 = x00 + (x10 - x00) * fy;
			const double y1 = x01 + (x11 - x01) * fy;
			return y0 + (y1 - y0) * fz;
		}

		double fbm3(double x, double y, double z, double frequency, int seed_salt, int octaves, double gain, int seed)
		{
			double sum = 0.0;
			double weight = 1.0;
			double total = 0.0;
			double freq = frequency;
			for (int octave = 0; octave < std::max(1, octaves); ++octave)
			{
				sum += value3(x * freq, y * freq, z * freq, static_cast<uint32_t>(seed + seed_salt + octave * 131)) * weight;
				total += weight;
				weight *= gain;
				freq *= 2.0;
			}
			return sum / std::max(total, 0.0001);
		}

		double sample_noise_type(const std::string &noise, double x, double z, uint32_t seed)
		{
			if (noise == "value" || noise == "value_cubic")
			{
				return value2(x, z, seed);
			}
			if (noise == "cellular")
			{
				const int ix = static_cast<int>(std::floor(x));
				const int iz = static_cast<int>(std::floor(z));
				double best = 1.0e9;
				for (int dz = -1; dz <= 1; ++dz)
				{
					for (int dx = -1; dx <= 1; ++dx)
					{
						const double px = static_cast<double>(ix + dx) + hash2u(ix + dx, iz + dz, seed ^ 0x9e3779b9U) / 4294967296.0;
						const double pz = static_cast<double>(iz + dz) + hash2u(ix + dx, iz + dz, seed ^ 0x85ebca6bU) / 4294967296.0;
						const double ddx = px - x;
						const double ddz = pz - z;
						best = std::min(best, ddx * ddx + ddz * ddz);
					}
				}
				return std::clamp(std::sqrt(best) * 1.4 - 0.7, -1.0, 1.0);
			}
			// perlin / simplex / simplex_smooth: native gradient noise
			return perlin2(x, z, seed);
		}
	}

	struct VoxelNativeGenerator::Impl
	{
		struct CoordKey
		{
			int x = 0;
			int y = 0;
			int z = 0;
			[[nodiscard]] bool operator==(const CoordKey &other) const noexcept
			{
				return x == other.x && y == other.y && z == other.z;
			}
		};
		struct CoordKeyHash
		{
			std::size_t operator()(const CoordKey &c) const noexcept
			{
				std::size_t h = static_cast<std::size_t>(static_cast<uint32_t>(c.x));
				h = h * 1000003U ^ static_cast<std::size_t>(static_cast<uint32_t>(c.y));
				h = h * 1000003U ^ static_cast<std::size_t>(static_cast<uint32_t>(c.z));
				return h;
			}
		};

		struct NoiseField
		{
			std::string name;
			bool constant = false;
			double value = 0.0;
			std::string noise = "perlin";
			double frequency = 0.01;
			int octaves = 1;
			double gain = 0.5;
			double lacunarity = 2.0;
			int seed_salt = 0;
			double base = 0.0;
			double amplitude = 1.0;
		};

		struct FlatRegion
		{
			int min_x = 0;
			int max_x = 0;
			int min_z = 0;
			int max_z = 0;
			int top = 0;
			int blend = 0;
		};

		struct RuleCondition
		{
			int field_index = -1;
			int mode = 0; // 0 range [a,b], 1 min, 2 max, 3 equal
			double a = 0.0;
			double b = 0.0;
		};

		struct DataRule
		{
			std::string id;
			std::vector<RuleCondition> conditions;
			int surface_id = 0;
			int subsurface_id = 0;
			int fill_id = 0;
			int subsurface_depth = 2;
		};

		struct DataPass
		{
			std::string name;
			std::vector<NoiseField> fields;
			std::unordered_map<std::string, int> field_indices;
			int height_field = -1;
			int min_height = 0;
			int max_height = 255;
			int min_y = 0;
			std::vector<FlatRegion> flat_regions;
			std::vector<DataRule> rules;
			bool has_default_rule = false;
			DataRule default_rule;
		};

		struct CavesPass
		{
			std::string name;
			double threshold = 0.64;
			double frequency = 0.07;
			int min_y = 2;
			int max_y = 30;
			int surface_margin = 4;
			int octaves = 2;
			double gain = 0.5;
			int seed_salt = 911;
			std::vector<int> carve_ids;
		};

		struct OrePass
		{
			std::string name;
			double threshold = 0.68;
			double frequency = 0.16;
			int min_y = 1;
			int max_y = 32;
			int octaves = 2;
			int seed_salt = 733;
			int with_id = 10;
			std::vector<int> replace_ids;
		};

		struct ReplacePass
		{
			std::string name;
			std::vector<int> from_ids;
			int to_id = 0;
			int min_y = -100000;
			int max_y = 100000;
			double chance = 1.0;
			int seed_salt = 31337;
			int output_turns = 0;
			bool output_flip = false;
		};

		struct PrefabBlock
		{
			int x = 0;
			int y = 0;
			int z = 0;
			int id = 0;
			int turns = 0;
			bool flip = false;
		};

		struct PrefabMarker
		{
			int id = 0;
			std::string tag;
			std::string text;
			godot::Vector3 position;
		};

		struct PrefabDef
		{
			std::string id;
			std::vector<PrefabBlock> blocks;
			std::vector<PrefabMarker> markers;
		};

		struct PlacementItem
		{
			std::string prefab_id;
			godot::Vector3i origin;
			int turns = 0;
			bool snap_to_surface = false;
			int surface_offset = 0;
			bool skip_existing = false;
		};

		struct PlacementPass
		{
			std::string name;
			std::vector<PlacementItem> items;
		};

		struct ScatterVariant
		{
			std::string prefab_id;
			double weight = 1.0;
		};

		struct RectZone
		{
			int min_x = 0;
			int max_x = -1;
			int min_z = 0;
			int max_z = -1;
		};

		struct ScatterPass
		{
			std::string name;
			std::vector<ScatterVariant> variants;
			int spacing = 10;
			double chance = 0.5;
			int region_min_x = -1000000;
			int region_max_x = 1000000;
			int region_min_z = -1000000;
			int region_max_z = 1000000;
			std::vector<RectZone> exclusion_regions;
			std::vector<std::string> biome_ids;
			std::vector<int> surface_ids;
			int min_height = std::numeric_limits<int>::min() / 2;
			int max_height = std::numeric_limits<int>::max() / 2;
			double max_slope = -1.0;
			int jitter = 0;
			int fixed_y = -1;
			int surface_offset = 0;
			int base_turns = 0;
			bool random_turns = true;
			bool skip_existing = false;
			int seed_salt = 4242;
		};

		enum class PassKind
		{
			Empty,
			Data,
			Caves,
			Ore,
			Replace,
			Placement,
			Scatter
		};

		struct PassRef
		{
			PassKind kind = PassKind::Empty;
			int index = 0;
			std::string name;
		};

		struct Edit
		{
			int x = 0;
			int y = 0;
			int z = 0;
			int id = 0;
			int turns = 0;
			bool flip = false;
		};

		struct MarkerWorld
		{
			int id = 0;
			std::string tag;
			std::string text;
			godot::Vector3 position;
			std::string placement_key;
		};

		struct BuiltPrefab
		{
			std::vector<Edit> edits;
			std::vector<MarkerWorld> markers;
		};

		struct AnchorDecision
		{
			bool valid = false;
			int variant = 0;
			int turns = 0;
			int jx = 0;
			int jz = 0;
		};

		struct Column
		{
			int x = 0;
			int z = 0;
			int height = 0;
			bool has_height = false;
			std::unordered_map<std::string, double> fields;
			std::string biome_id;
			int surface_id = 0;
			int subsurface_id = 0;
			int fill_id = 0;
			int subsurface_depth = 0;
			std::unordered_map<std::string, AnchorDecision> decisions;
			std::mutex mutex;
		};

		struct BufferPlacement
		{
			std::vector<Edit> edits;
			std::vector<MarkerWorld> markers;
			std::vector<CoordKey> chunks;
			bool spilled = false;
			std::vector<std::string> bucket_keys;
		};

		struct GenJob
		{
			godot::Vector3i coord;
			int size = 16;
			int seed = 1337;
			uint64_t epoch = 0;
			Volume volume;
			std::vector<std::pair<std::string, double>> timings;
			int pass_count = 0;
			double elapsed_ms = 0.0;
		};

		VoxelNativeGenerator *owner = nullptr;
		int seed = 1337;
		int chunk_size = 16;
		int worker_threads = 1;
		int column_cache_limit = 32768;

		std::vector<PassRef> passes;
		std::vector<DataPass> data_passes;
		std::vector<CavesPass> caves_passes;
		std::vector<OrePass> ore_passes;
		std::vector<ReplacePass> replace_passes;
		std::vector<PlacementPass> placement_passes;
		std::vector<ScatterPass> scatter_passes;
		std::unordered_map<std::string, PrefabDef> prefabs;

		// Columns.
		std::mutex columns_mutex;
		std::unordered_map<uint64_t, std::shared_ptr<Column>> columns;
		std::deque<uint64_t> column_order;
		int column_seed = std::numeric_limits<int>::min();
		int column_hits = 0;
		int column_misses = 0;

		// Prefab buffer + marker registry.
		std::mutex prefab_mutex;
		std::unordered_map<std::string, BufferPlacement> buffer_placements;
		std::deque<std::string> buffer_placement_order;
		std::unordered_map<std::string, std::vector<Edit>> buckets;
		std::deque<std::string> bucket_order;
		std::unordered_map<std::string, std::string> bucket_owner;
		int cached_cells = 0;
		int buffer_chunk_size = 16;
		int registered_placements = 0;
		int bucket_hits = 0;
		int bucket_misses = 0;
		int lazy_bucket_builds = 0;
		int cache_evictions = 0;
		int placement_evictions = 0;
		int cells_written = 0;
		int spill_chunk_threshold = 64;
		int spill_block_threshold = 16384;
		int max_cached_buckets = 4096;
		int max_placements = 4096;
		std::unordered_set<std::string> marker_keys;
		std::vector<MarkerWorld> generated_markers;
		std::vector<std::vector<MarkerWorld>> pending_marker_batches;

		// World attachment + stats.
		VoxelWorld *world = nullptr;
		bool attached = false;
		int generated_chunks = 0;
		double total_generation_ms = 0.0;
		godot::Dictionary last_stats;
		uint64_t epoch = 0;

		// Thread pool + async pipeline (main thread queues, workers generate).
		std::mutex job_mutex;
		std::condition_variable job_cv;
		std::condition_variable idle_cv;
		std::deque<std::shared_ptr<GenJob>> job_queue;
		std::deque<std::shared_ptr<GenJob>> completed_jobs;
		std::vector<std::thread> workers;
		bool stop_workers_flag = false;
		int active_jobs = 0;
		std::deque<godot::Vector3i> pending_requests;
		std::unordered_set<CoordKey, CoordKeyHash> queued_requests;
		std::unordered_set<CoordKey, CoordKeyHash> inflight_requests;
		int prepared_seed = std::numeric_limits<int>::min();
		int prepared_size = -1;

		Impl() = default;
		~Impl() { stop_worker_threads(); }

		static uint64_t column_key(int x, int z)
		{
			return (static_cast<uint64_t>(static_cast<uint32_t>(x)) << 32) | static_cast<uint64_t>(static_cast<uint32_t>(z));
		}

		static std::string bucket_key(const std::string &placement_key, int cx, int cy, int cz)
		{
			return placement_key + "|" + std::to_string(cx) + "," + std::to_string(cy) + "," + std::to_string(cz);
		}

		static CoordKey chunk_of(int x, int y, int z, int p_chunk_size)
		{
			return {floor_div(x, p_chunk_size), floor_div(y, p_chunk_size), floor_div(z, p_chunk_size)};
		}

		// ------------------------------------------------------------------
		// Noise / fields
		// ------------------------------------------------------------------
		static double sample_field(const NoiseField &field, int wx, int wz, int p_seed)
		{
			if (field.constant)
			{
				return field.value;
			}
			const uint32_t full_seed = static_cast<uint32_t>(p_seed + field.seed_salt);
			double sum = 0.0;
			double weight = 1.0;
			double total = 0.0;
			double freq = field.frequency;
			for (int octave = 0; octave < std::max(1, field.octaves); ++octave)
			{
				sum += sample_noise_type(field.noise, static_cast<double>(wx) * freq, static_cast<double>(wz) * freq, full_seed) * weight;
				total += weight;
				weight *= field.gain;
				freq *= field.lacunarity;
			}
			const double noise = sum / std::max(total, 0.0001);
			return field.base + noise * field.amplitude;
		}

		static int flatten_height(int height, int wx, int wz, const std::vector<FlatRegion> &regions, int min_height, int max_height)
		{
			for (const FlatRegion &region : regions)
			{
				const double dx = std::max(std::max(static_cast<double>(region.min_x - wx), static_cast<double>(wx - region.max_x)), 0.0);
				const double dz = std::max(std::max(static_cast<double>(region.min_z - wz), static_cast<double>(wz - region.max_z)), 0.0);
				if (dx > 0.0 || dz > 0.0)
				{
					if (region.blend <= 0)
					{
						continue;
					}
					const double dist = std::sqrt(dx * dx + dz * dz);
					if (dist >= static_cast<double>(region.blend))
					{
						continue;
					}
					const double t = 1.0 - dist / static_cast<double>(region.blend);
					const double weight = t * t * (3.0 - 2.0 * t);
					height = static_cast<int>(std::llround(static_cast<double>(height) + (static_cast<double>(region.top) - static_cast<double>(height)) * weight));
				}
				else
				{
					height = region.top;
				}
			}
			if (min_height >= 0 && max_height >= min_height)
			{
				height = std::clamp(height, min_height, max_height);
			}
			return height;
		}

		static bool rule_matches(const DataRule &rule, const std::vector<double> &values)
		{
			for (const RuleCondition &condition : rule.conditions)
			{
				if (condition.field_index < 0 || condition.field_index >= static_cast<int>(values.size()))
				{
					return false;
				}
				const double value = values[static_cast<std::size_t>(condition.field_index)];
				switch (condition.mode)
				{
				case 0:
					if (value < condition.a || value > condition.b)
					{
						return false;
					}
					break;
				case 1:
					if (value < condition.a)
					{
						return false;
					}
					break;
				case 2:
					if (value > condition.a)
					{
						return false;
					}
					break;
				default:
					if (std::abs(value - condition.a) > 0.000001)
					{
						return false;
					}
					break;
				}
			}
			return true;
		}

		// ------------------------------------------------------------------
		// Column cache
		// ------------------------------------------------------------------
		void clear_columns_locked()
		{
			columns.clear();
			column_order.clear();
			column_hits = 0;
			column_misses = 0;
		}

		void ensure_column_seed(int p_seed)
		{
			const std::lock_guard<std::mutex> lock(columns_mutex);
			if (p_seed != column_seed)
			{
				column_seed = p_seed;
				clear_columns_locked();
			}
		}

		void clear_columns()
		{
			const std::lock_guard<std::mutex> lock(columns_mutex);
			column_seed = std::numeric_limits<int>::min();
			clear_columns_locked();
		}

		std::shared_ptr<Column> compute_column(int wx, int wz, int p_seed)
		{
			auto column = std::make_shared<Column>();
			column->x = wx;
			column->z = wz;
			for (const PassRef &pass : passes)
			{
				if (pass.kind != PassKind::Data || pass.index < 0 || pass.index >= static_cast<int>(data_passes.size()))
				{
					continue;
				}
				const DataPass &data = data_passes[static_cast<std::size_t>(pass.index)];
				std::vector<double> values;
				values.reserve(data.fields.size());
				for (const NoiseField &field : data.fields)
				{
					values.push_back(sample_field(field, wx, wz, p_seed));
				}
				double height_raw = 0.0;
				if (data.height_field >= 0 && data.height_field < static_cast<int>(values.size()))
				{
					height_raw = values[static_cast<std::size_t>(data.height_field)];
				}
				int height = static_cast<int>(std::llround(height_raw));
				const int h_max = data.max_height >= data.min_height ? data.max_height : data.min_height;
				height = std::clamp(height, data.min_height, h_max);
				height = flatten_height(height, wx, wz, data.flat_regions, data.min_height, h_max);
				if (data.height_field >= 0 && data.height_field < static_cast<int>(values.size()))
				{
					values[static_cast<std::size_t>(data.height_field)] = static_cast<double>(height);
				}
				column->height = height;
				column->has_height = true;
				column->fields.clear();
				for (std::size_t i = 0; i < data.fields.size(); ++i)
				{
					column->fields[data.fields[i].name] = values[i];
				}
				DataRule rule;
				bool found = false;
				for (const DataRule &candidate : data.rules)
				{
					if (rule_matches(candidate, values))
					{
						rule = candidate;
						found = true;
						break;
					}
				}
				if (!found && data.has_default_rule)
				{
					rule = data.default_rule;
					found = true;
				}
				column->biome_id = found ? rule.id : "default";
				column->surface_id = found ? rule.surface_id : 0;
				column->subsurface_id = found ? rule.subsurface_id : 0;
				column->fill_id = found ? rule.fill_id : 0;
				column->subsurface_depth = found ? rule.subsurface_depth : 0;
			}
			if (!column->has_height)
			{
				column->height = 0;
				column->has_height = true;
			}
			return column;
		}

		std::shared_ptr<Column> get_column(int wx, int wz, int p_seed)
		{
			ensure_column_seed(p_seed);
			const uint64_t key = column_key(wx, wz);
			{
				const std::lock_guard<std::mutex> lock(columns_mutex);
				const auto it = columns.find(key);
				if (it != columns.end())
				{
					++column_hits;
					return it->second;
				}
				++column_misses;
			}
			auto column = compute_column(wx, wz, p_seed);
			{
				const std::lock_guard<std::mutex> lock(columns_mutex);
				const auto it = columns.find(key);
				if (it != columns.end())
				{
					return it->second;
				}
				columns[key] = column;
				column_order.push_back(key);
				while (static_cast<int>(columns.size()) > std::max(1, column_cache_limit) && !column_order.empty())
				{
					const uint64_t oldest = column_order.front();
					column_order.pop_front();
					columns.erase(oldest);
				}
			}
			return column;
		}

		// ------------------------------------------------------------------
		// Prefabs + buffer + markers
		// ------------------------------------------------------------------
		static godot::Vector3i rotate_cell(godot::Vector3i cell, int turns)
		{
			for (int i = 0; i < ((turns % 4) + 4) % 4; ++i)
			{
				cell = godot::Vector3i(cell.z, cell.y, -cell.x);
			}
			return cell;
		}

		static godot::Vector3 rotate_position(godot::Vector3 point, int turns)
		{
			for (int i = 0; i < ((turns % 4) + 4) % 4; ++i)
			{
				point = godot::Vector3(point.z, point.y, 1.0f - point.x);
			}
			return point;
		}

		BuiltPrefab build_prefab(const PrefabDef &prefab, godot::Vector3i origin, int turns)
		{
			BuiltPrefab built;
			const int norm_turns = ((turns % 4) + 4) % 4;
			built.edits.reserve(prefab.blocks.size());
			for (const PrefabBlock &block : prefab.blocks)
			{
				const godot::Vector3i rotated = rotate_cell(godot::Vector3i(block.x, block.y, block.z), norm_turns);
				Edit edit;
				edit.x = origin.x + rotated.x;
				edit.y = origin.y + rotated.y;
				edit.z = origin.z + rotated.z;
				edit.id = block.id;
				edit.turns = ((block.turns % 4) + norm_turns) % 4;
				edit.flip = block.flip;
				built.edits.push_back(edit);
			}
			const godot::Vector3 origin_f(static_cast<float>(origin.x), static_cast<float>(origin.y), static_cast<float>(origin.z));
			built.markers.reserve(prefab.markers.size());
			for (const PrefabMarker &marker : prefab.markers)
			{
				MarkerWorld world_marker;
				world_marker.id = marker.id;
				world_marker.tag = marker.tag;
				world_marker.text = marker.text;
				world_marker.position = rotate_position(marker.position, norm_turns) + origin_f;
				built.markers.push_back(world_marker);
			}
			return built;
		}

		void prepare_chunk_size(int p_chunk_size)
		{
			const std::lock_guard<std::mutex> lock(prefab_mutex);
			if (buffer_chunk_size == p_chunk_size)
			{
				return;
			}
			buffer_chunk_size = p_chunk_size;
			buffer_placements.clear();
			buffer_placement_order.clear();
			buckets.clear();
			bucket_order.clear();
			bucket_owner.clear();
			cached_cells = 0;
		}

		void store_bucket_locked(const std::string &placement_key, const CoordKey &coord, std::vector<Edit> entries)
		{
			if (entries.empty())
			{
				return;
			}
			const std::string bkey = bucket_key(placement_key, coord.x, coord.y, coord.z);
			if (!buckets.count(bkey))
			{
				bucket_order.push_back(bkey);
				buckets.emplace(bkey, entries);
				bucket_owner[bkey] = placement_key;
				cached_cells += static_cast<int>(entries.size());
				const auto placement_it = buffer_placements.find(placement_key);
				if (placement_it != buffer_placements.end())
				{
					placement_it->second.bucket_keys.push_back(bkey);
				}
			}
			while (static_cast<int>(buckets.size()) > std::max(1, max_cached_buckets))
			{
				evict_oldest_bucket_locked();
			}
		}

		void evict_oldest_bucket_locked()
		{
			while (!bucket_order.empty())
			{
				const std::string bkey = bucket_order.front();
				bucket_order.pop_front();
				const auto it = buckets.find(bkey);
				if (it == buckets.end())
				{
					continue;
				}
				cached_cells -= static_cast<int>(it->second.size());
				buckets.erase(it);
				const auto owner_it = bucket_owner.find(bkey);
				if (owner_it != bucket_owner.end())
				{
					const auto placement_it = buffer_placements.find(owner_it->second);
					if (placement_it != buffer_placements.end())
					{
						auto &keys = placement_it->second.bucket_keys;
						keys.erase(std::remove(keys.begin(), keys.end(), bkey), keys.end());
					}
					bucket_owner.erase(owner_it);
				}
				++cache_evictions;
				return;
			}
		}

		void enforce_placement_limit_locked()
		{
			while (static_cast<int>(buffer_placements.size()) > std::max(1, max_placements) && !buffer_placement_order.empty())
			{
				const std::string key = buffer_placement_order.front();
				buffer_placement_order.pop_front();
				const auto it = buffer_placements.find(key);
				if (it == buffer_placements.end())
				{
					continue;
				}
				for (const std::string &bkey : it->second.bucket_keys)
				{
					const auto bucket_it = buckets.find(bkey);
					if (bucket_it != buckets.end())
					{
						cached_cells -= static_cast<int>(bucket_it->second.size());
						buckets.erase(bucket_it);
					}
					bucket_owner.erase(bkey);
				}
				buffer_placements.erase(it);
				++placement_evictions;
			}
		}

		std::string place_buffer_locked(const std::string &prefab_id, godot::Vector3i origin, int turns, const std::string &key)
		{
			if (buffer_placements.count(key))
			{
				return key;
			}
			const auto prefab_it = prefabs.find(prefab_id);
			if (prefab_it == prefabs.end())
			{
				return {};
			}
			const BuiltPrefab built = build_prefab(prefab_it->second, origin, turns);
			BufferPlacement record;
			record.edits = built.edits;
			record.markers = built.markers;
			std::unordered_set<CoordKey, CoordKeyHash> touched;
			for (const Edit &edit : record.edits)
			{
				touched.insert(chunk_of(edit.x, edit.y, edit.z, buffer_chunk_size));
			}
			record.chunks.assign(touched.begin(), touched.end());
			record.spilled = static_cast<int>(record.chunks.size()) > spill_chunk_threshold || static_cast<int>(record.edits.size()) > spill_block_threshold;
			buffer_placements.emplace(key, std::move(record));
			buffer_placement_order.push_back(key);
			++registered_placements;
			const BufferPlacement &stored = buffer_placements.at(key);
			if (!stored.spilled)
			{
				for (const CoordKey &coord : stored.chunks)
				{
					std::vector<Edit> entries;
					for (const Edit &edit : stored.edits)
					{
						const CoordKey chunk = chunk_of(edit.x, edit.y, edit.z, buffer_chunk_size);
						if (chunk == coord)
						{
							entries.push_back(edit);
						}
					}
					store_bucket_locked(key, coord, std::move(entries));
				}
			}
			enforce_placement_limit_locked();
			return key;
		}

		const std::vector<Edit> *get_bucket_locked(const std::string &key, const CoordKey &coord)
		{
			const auto placement_it = buffer_placements.find(key);
			if (placement_it == buffer_placements.end())
			{
				return nullptr;
			}
			const std::string bkey = bucket_key(key, coord.x, coord.y, coord.z);
			const auto bucket_it = buckets.find(bkey);
			if (bucket_it != buckets.end())
			{
				++bucket_hits;
				return &bucket_it->second;
			}
			++bucket_misses;
			std::vector<Edit> entries;
			for (const Edit &edit : placement_it->second.edits)
			{
				const CoordKey chunk = chunk_of(edit.x, edit.y, edit.z, buffer_chunk_size);
				if (chunk == coord)
				{
					entries.push_back(edit);
				}
			}
			if (placement_it->second.spilled)
			{
				++lazy_bucket_builds;
			}
			if (entries.empty())
			{
				return nullptr;
			}
			store_bucket_locked(key, coord, std::move(entries));
			const auto stored_it = buckets.find(bkey);
			return stored_it == buckets.end() ? nullptr : &stored_it->second;
		}

		int stamp_prefab(const std::string &prefab_id, godot::Vector3i origin, int turns, const std::string &key, bool skip_existing, Volume &volume, godot::Vector3i chunk_coord, int p_chunk_size)
		{
			const std::lock_guard<std::mutex> lock(prefab_mutex);
			if (buffer_chunk_size != p_chunk_size)
			{
				buffer_chunk_size = p_chunk_size;
				buffer_placements.clear();
				buffer_placement_order.clear();
				buckets.clear();
				bucket_order.clear();
				bucket_owner.clear();
				cached_cells = 0;
			}
			const std::string placed_key = place_buffer_locked(prefab_id, origin, turns, key);
			if (placed_key.empty())
			{
				return 0;
			}
			if (!marker_keys.count(placed_key))
			{
				marker_keys.insert(placed_key);
				const auto placement_it = buffer_placements.find(placed_key);
				if (placement_it != buffer_placements.end() && !placement_it->second.markers.empty())
				{
					std::vector<MarkerWorld> batch;
					for (MarkerWorld marker : placement_it->second.markers)
					{
						marker.placement_key = placed_key;
						generated_markers.push_back(marker);
						batch.push_back(marker);
					}
					pending_marker_batches.push_back(std::move(batch));
				}
			}
			const CoordKey coord{chunk_coord.x, chunk_coord.y, chunk_coord.z};
			const std::vector<Edit> *entries = get_bucket_locked(placed_key, coord);
			if (entries == nullptr)
			{
				return 0;
			}
			const int origin_x = chunk_coord.x * p_chunk_size;
			const int origin_y = chunk_coord.y * p_chunk_size;
			const int origin_z = chunk_coord.z * p_chunk_size;
			const int size = p_chunk_size;
			int applied = 0;
			for (const Edit &edit : *entries)
			{
				const int lx = edit.x - origin_x;
				const int ly = edit.y - origin_y;
				const int lz = edit.z - origin_z;
				if (lx < 0 || ly < 0 || lz < 0 || lx >= size || ly >= size || lz >= size)
				{
					continue;
				}
				const int index = lx + ly * size + lz * size * size;
				if (skip_existing && volume.ids[static_cast<std::size_t>(index)] != 0)
				{
					continue;
				}
				volume.ids[static_cast<std::size_t>(index)] = edit.id;
				volume.orientations[static_cast<std::size_t>(index)] = edit.id == 0 ? 0 : static_cast<std::uint8_t>(((edit.turns % 4) + 4) % 4 | (edit.flip ? 4 : 0));
				++applied;
			}
			cells_written += applied;
			return applied;
		}

		// ------------------------------------------------------------------
		// Passes
		// ------------------------------------------------------------------
		static int column_height_safe(Impl &impl, int wx, int wz, int p_seed)
		{
			return impl.get_column(wx, wz, p_seed)->height;
		}

		void apply_empty(Volume &volume)
		{
			std::fill(volume.ids.begin(), volume.ids.end(), 0);
			std::fill(volume.orientations.begin(), volume.orientations.end(), 0);
		}

		void apply_data(const DataPass &data, Volume &volume, godot::Vector3i coord, int size, int p_seed, int min_y_override)
		{
			const int origin_x = coord.x * size;
			const int origin_y = coord.y * size;
			const int origin_z = coord.z * size;
			const int lower_y = min_y_override;
			for (int lz = 0; lz < size; ++lz)
			{
				const int wz = origin_z + lz;
				for (int lx = 0; lx < size; ++lx)
				{
					const int wx = origin_x + lx;
					const auto column = get_column(wx, wz, p_seed);
					const int height = column->height;
					const int surface = column->surface_id;
					const int subsurface = column->subsurface_id;
					const int fill = column->fill_id;
					const int depth = column->subsurface_depth;
					for (int ly = 0; ly < size; ++ly)
					{
						const int wy = origin_y + ly;
						if (wy < lower_y || wy > height)
						{
							continue;
						}
						int id = fill;
						if (wy == height)
						{
							id = surface;
						}
						else if (depth > 0 && wy >= height - depth)
						{
							id = subsurface;
						}
						const int index = lx + ly * size + lz * size * size;
						volume.ids[static_cast<std::size_t>(index)] = id;
						volume.orientations[static_cast<std::size_t>(index)] = 0;
					}
				}
			}
		}

		void apply_caves(const CavesPass &config, Volume &volume, godot::Vector3i coord, int size, int p_seed)
		{
			const int origin_x = coord.x * size;
			const int origin_y = coord.y * size;
			const int origin_z = coord.z * size;
			const int y_start = std::max(0, config.min_y - origin_y);
			const int y_cap = std::min(size - 1, config.max_y - origin_y);
			if (y_start > y_cap)
			{
				return;
			}
			for (int lz = 0; lz < size; ++lz)
			{
				const int wz = origin_z + lz;
				for (int lx = 0; lx < size; ++lx)
				{
					const int wx = origin_x + lx;
					int top = -1;
					for (int ly = size - 1; ly >= 0; --ly)
					{
						if (volume.ids[static_cast<std::size_t>(lx + ly * size + lz * size * size)] != 0)
						{
							top = ly;
							break;
						}
					}
					if (top < 0)
					{
						continue;
					}
					const int y_end = std::min(y_cap, top - config.surface_margin);
					if (y_end < y_start)
					{
						continue;
					}
					for (int ly = y_start; ly <= y_end; ++ly)
					{
						const int index = lx + ly * size + lz * size * size;
						const int id = volume.ids[static_cast<std::size_t>(index)];
						if (id == 0)
						{
							continue;
						}
						if (!config.carve_ids.empty() && std::find(config.carve_ids.begin(), config.carve_ids.end(), id) == config.carve_ids.end())
						{
							continue;
						}
						const int wy = origin_y + ly;
						const double noise = fbm3(static_cast<double>(wx) + 0.5, static_cast<double>(wy) + 0.5, static_cast<double>(wz) + 0.5, config.frequency, config.seed_salt, config.octaves, config.gain, p_seed);
						if (noise > config.threshold)
						{
							volume.ids[static_cast<std::size_t>(index)] = 0;
							volume.orientations[static_cast<std::size_t>(index)] = 0;
						}
					}
				}
			}
		}

		void apply_ore(const OrePass &config, Volume &volume, godot::Vector3i coord, int size, int p_seed)
		{
			const int origin_x = coord.x * size;
			const int origin_y = coord.y * size;
			const int origin_z = coord.z * size;
			const int y_start = std::max(0, config.min_y - origin_y);
			const int y_end = std::min(size - 1, config.max_y - origin_y);
			if (y_start > y_end)
			{
				return;
			}
			for (int lz = 0; lz < size; ++lz)
			{
				const int wz = origin_z + lz;
				for (int lx = 0; lx < size; ++lx)
				{
					const int wx = origin_x + lx;
					for (int ly = y_start; ly <= y_end; ++ly)
					{
						const int index = lx + ly * size + lz * size * size;
						const int id = volume.ids[static_cast<std::size_t>(index)];
						if (id == 0 || std::find(config.replace_ids.begin(), config.replace_ids.end(), id) == config.replace_ids.end())
						{
							continue;
						}
						const int wy = origin_y + ly;
						const double noise = fbm3(static_cast<double>(wx) + 0.5, static_cast<double>(wy) + 0.5, static_cast<double>(wz) + 0.5, config.frequency, config.seed_salt, config.octaves, 0.5, p_seed);
						if (noise > config.threshold)
						{
							volume.ids[static_cast<std::size_t>(index)] = config.with_id;
							volume.orientations[static_cast<std::size_t>(index)] = 0;
						}
					}
				}
			}
		}

		void apply_replace(const ReplacePass &config, Volume &volume, godot::Vector3i coord, int size, int p_seed)
		{
			const int origin_x = coord.x * size;
			const int origin_y = coord.y * size;
			const int origin_z = coord.z * size;
			const int y_start = std::max(0, config.min_y - origin_y);
			const int y_end = std::min(size - 1, config.max_y - origin_y);
			if (y_start > y_end)
			{
				return;
			}
			for (int lz = 0; lz < size; ++lz)
			{
				const int wz = origin_z + lz;
				for (int lx = 0; lx < size; ++lx)
				{
					const int wx = origin_x + lx;
					for (int ly = y_start; ly <= y_end; ++ly)
					{
						const int index = lx + ly * size + lz * size * size;
						const int id = volume.ids[static_cast<std::size_t>(index)];
						if (id == 0)
						{
							continue;
						}
						if (!config.from_ids.empty() && std::find(config.from_ids.begin(), config.from_ids.end(), id) == config.from_ids.end())
						{
							continue;
						}
						if (config.chance < 1.0)
						{
							const int wy = origin_y + ly;
							if (hash_unit3(wx, wy, wz, config.seed_salt, p_seed) > config.chance)
							{
								continue;
							}
						}
						volume.ids[static_cast<std::size_t>(index)] = config.to_id;
						volume.orientations[static_cast<std::size_t>(index)] = config.to_id == 0 ? 0 : static_cast<std::uint8_t>(((config.output_turns % 4) + 4) % 4 | (config.output_flip ? 4 : 0));
					}
				}
			}
		}

		void apply_placement(const PlacementPass &config, Volume &volume, godot::Vector3i coord, int size, int p_seed)
		{
			for (std::size_t i = 0; i < config.items.size(); ++i)
			{
				const PlacementItem &item = config.items[i];
				if (!prefabs.count(item.prefab_id))
				{
					continue;
				}
				godot::Vector3i origin = item.origin;
				if (item.snap_to_surface)
				{
					origin.y = get_column(origin.x, origin.z, p_seed)->height + 1 + item.surface_offset;
				}
				const std::string key = "placement:" + std::to_string(i) + ":" + item.prefab_id + ":" + std::to_string(origin.x) + "," + std::to_string(origin.y) + "," + std::to_string(origin.z) + ":" + std::to_string(((item.turns % 4) + 4) % 4);
				stamp_prefab(item.prefab_id, origin, item.turns, key, item.skip_existing, volume, coord, size);
			}
		}

		int compute_reach(const PrefabDef &prefab) const
		{
			int reach = 1;
			for (int turns = 0; turns < 4; ++turns)
			{
				for (const PrefabBlock &block : prefab.blocks)
				{
					const godot::Vector3i rotated = rotate_cell(godot::Vector3i(block.x, block.y, block.z), turns);
					reach = std::max(reach, std::max(std::abs(rotated.x), std::abs(rotated.z)) + 1);
				}
			}
			return reach;
		}

		int pick_variant(int gx, int gz, const std::vector<ScatterVariant> &variants, int seed_salt, int p_seed) const
		{
			if (variants.size() <= 1)
			{
				return 0;
			}
			double total = 0.0;
			for (const ScatterVariant &variant : variants)
			{
				total += variant.weight;
			}
			const double pick = hash_unit2(gx, gz, seed_salt + 211, p_seed) * total;
			double accumulated = 0.0;
			for (std::size_t i = 0; i < variants.size(); ++i)
			{
				accumulated += variants[i].weight;
				if (pick < accumulated)
				{
					return static_cast<int>(i);
				}
			}
			return static_cast<int>(variants.size() - 1);
		}

		bool scatter_excluded(const ScatterPass &config, int ax, int az) const
		{
			for (const RectZone &zone : config.exclusion_regions)
			{
				if (ax >= zone.min_x && ax <= zone.max_x && az >= zone.min_z && az <= zone.max_z)
				{
					return true;
				}
			}
			return false;
		}

		void apply_scatter(const ScatterPass &config, int pass_index, Volume &volume, godot::Vector3i coord, int size, int p_seed)
		{
			if (config.spacing <= 0 || config.variants.empty())
			{
				return;
			}
			std::vector<ScatterVariant> valid_variants;
			int reach = 0;
			for (const ScatterVariant &variant : config.variants)
			{
				const auto prefab_it = prefabs.find(variant.prefab_id);
				if (prefab_it == prefabs.end())
				{
					continue;
				}
				valid_variants.push_back(variant);
				reach = std::max(reach, compute_reach(prefab_it->second));
			}
			if (valid_variants.empty() || reach <= 0)
			{
				return;
			}
			const int origin_x = coord.x * size;
			const int origin_y = coord.y * size;
			const int origin_z = coord.z * size;
			const int pad = reach + std::max(0, config.jitter);
			const int gx_min = floor_div(origin_x - pad, config.spacing) - 1;
			const int gx_max = floor_div(origin_x + size - 1 + pad, config.spacing) + 1;
			const int gz_min = floor_div(origin_z - pad, config.spacing) - 1;
			const int gz_max = floor_div(origin_z + size - 1 + pad, config.spacing) + 1;
			const std::string decision_key = "scatter:" + std::to_string(pass_index) + ":" + std::to_string(config.seed_salt);
			for (int gz = gz_min; gz <= gz_max; ++gz)
			{
				const int az = gz * config.spacing;
				if (az < config.region_min_z || az > config.region_max_z)
				{
					continue;
				}
				for (int gx = gx_min; gx <= gx_max; ++gx)
				{
					const int ax = gx * config.spacing;
					if (ax < config.region_min_x || ax > config.region_max_x)
					{
						continue;
					}
					if (scatter_excluded(config, ax, az))
					{
						continue;
					}
					const auto column = get_column(ax, az, p_seed);
					AnchorDecision decision;
					bool cached = false;
					{
						const std::lock_guard<std::mutex> lock(column->mutex);
						const auto it = column->decisions.find(decision_key);
						if (it != column->decisions.end())
						{
							decision = it->second;
							cached = true;
						}
					}
					if (!cached)
					{
						bool valid = true;
						const int h = column->height;
						if (h < config.min_height || h > config.max_height)
						{
							valid = false;
						}
						if (valid && !config.biome_ids.empty() && std::find(config.biome_ids.begin(), config.biome_ids.end(), column->biome_id) == config.biome_ids.end())
						{
							valid = false;
						}
						if (valid && !config.surface_ids.empty() && std::find(config.surface_ids.begin(), config.surface_ids.end(), column->surface_id) == config.surface_ids.end())
						{
							valid = false;
						}
						if (valid && config.max_slope >= 0.0)
						{
							const int h_px = get_column(ax + 1, az, p_seed)->height;
							const int h_nx = get_column(ax - 1, az, p_seed)->height;
							const int h_pz = get_column(ax, az + 1, p_seed)->height;
							const int h_nz = get_column(ax, az - 1, p_seed)->height;
							const double slope = std::max(std::abs(static_cast<double>(h_px - h_nx)) * 0.5, std::abs(static_cast<double>(h_pz - h_nz)) * 0.5);
							if (slope > config.max_slope)
							{
								valid = false;
							}
						}
						if (valid && config.chance < 1.0 && hash_unit2(gx, gz, config.seed_salt, p_seed) > config.chance)
						{
							valid = false;
						}
						if (valid)
						{
							decision.valid = true;
							decision.variant = pick_variant(gx, gz, valid_variants, config.seed_salt, p_seed);
							decision.turns = config.base_turns;
							if (config.random_turns)
							{
								const uint32_t h = hash2u(gx, gz, static_cast<uint32_t>(p_seed + config.seed_salt + 17));
								decision.turns = ((config.base_turns + static_cast<int>(h % 4U)) % 4 + 4) % 4;
							}
							if (config.jitter > 0)
							{
								const int span = config.jitter * 2 + 1;
								decision.jx = static_cast<int>(hash2u(gx, gz, static_cast<uint32_t>(p_seed + config.seed_salt + 307)) % static_cast<uint32_t>(span)) - config.jitter;
								decision.jz = static_cast<int>(hash2u(gx, gz, static_cast<uint32_t>(p_seed + config.seed_salt + 409)) % static_cast<uint32_t>(span)) - config.jitter;
							}
						}
						{
							const std::lock_guard<std::mutex> lock(column->mutex);
							column->decisions[decision_key] = decision;
						}
					}
					if (!decision.valid)
					{
						continue;
					}
					const int px = ax + decision.jx;
					const int pz = az + decision.jz;
					const int variant_index = std::clamp(decision.variant, 0, static_cast<int>(valid_variants.size()) - 1);
					const ScatterVariant &variant = valid_variants[static_cast<std::size_t>(variant_index)];
					int ay = config.fixed_y;
					if (ay < 0)
					{
						ay = get_column(px, pz, p_seed)->height + 1 + config.surface_offset;
					}
					const std::string key = "scatter:" + std::to_string(pass_index) + ":" + std::to_string(config.seed_salt) + ":" + std::to_string(gx) + ":" + std::to_string(gz) + ":" + std::to_string(variant_index) + ":" + std::to_string(px) + "," + std::to_string(ay) + "," + std::to_string(pz);
					stamp_prefab(variant.prefab_id, godot::Vector3i(px, ay, pz), decision.turns, key, config.skip_existing, volume, coord, size);
				}
			}
		}

		// ------------------------------------------------------------------
		// Chunk generation
		// ------------------------------------------------------------------
		Volume generate_volume(godot::Vector3i coord, int p_size, int p_seed, std::vector<std::pair<std::string, double>> &timings, int &executed, double &elapsed_ms)
		{
			Volume volume;
			volume.allocate(godot::Vector3i(p_size, p_size, p_size));
			const auto started = std::chrono::steady_clock::now();
			executed = 0;
			for (const PassRef &pass : passes)
			{
				const auto pass_start = std::chrono::steady_clock::now();
				switch (pass.kind)
				{
				case PassKind::Empty:
					apply_empty(volume);
					break;
				case PassKind::Data:
					if (pass.index >= 0 && pass.index < static_cast<int>(data_passes.size()))
					{
						const DataPass &data = data_passes[static_cast<std::size_t>(pass.index)];
						apply_data(data, volume, coord, p_size, p_seed, data.min_y);
					}
					break;
				case PassKind::Caves:
					if (pass.index >= 0 && pass.index < static_cast<int>(caves_passes.size()))
					{
						apply_caves(caves_passes[static_cast<std::size_t>(pass.index)], volume, coord, p_size, p_seed);
					}
					break;
				case PassKind::Ore:
					if (pass.index >= 0 && pass.index < static_cast<int>(ore_passes.size()))
					{
						apply_ore(ore_passes[static_cast<std::size_t>(pass.index)], volume, coord, p_size, p_seed);
					}
					break;
				case PassKind::Replace:
					if (pass.index >= 0 && pass.index < static_cast<int>(replace_passes.size()))
					{
						apply_replace(replace_passes[static_cast<std::size_t>(pass.index)], volume, coord, p_size, p_seed);
					}
					break;
				case PassKind::Placement:
					if (pass.index >= 0 && pass.index < static_cast<int>(placement_passes.size()))
					{
						apply_placement(placement_passes[static_cast<std::size_t>(pass.index)], volume, coord, p_size, p_seed);
					}
					break;
				case PassKind::Scatter:
					if (pass.index >= 0 && pass.index < static_cast<int>(scatter_passes.size()))
					{
						apply_scatter(scatter_passes[static_cast<std::size_t>(pass.index)], pass.index, volume, coord, p_size, p_seed);
					}
					break;
				}
				const auto pass_end = std::chrono::steady_clock::now();
				timings.emplace_back(pass.name, std::chrono::duration<double, std::milli>(pass_end - pass_start).count());
				++executed;
			}
			const auto end = std::chrono::steady_clock::now();
			elapsed_ms = std::chrono::duration<double, std::milli>(end - started).count();
			return volume;
		}

		// ------------------------------------------------------------------
		// Thread pool
		// ------------------------------------------------------------------
		void worker_loop()
		{
			for (;;)
			{
				std::shared_ptr<GenJob> job;
				{
					std::unique_lock<std::mutex> lock(job_mutex);
					job_cv.wait(lock, [this]() { return stop_workers_flag || !job_queue.empty(); });
					if (stop_workers_flag && job_queue.empty())
					{
						return;
					}
					job = job_queue.front();
					job_queue.pop_front();
					++active_jobs;
				}
				job->volume = generate_volume(job->coord, job->size, job->seed, job->timings, job->pass_count, job->elapsed_ms);
				{
					const std::lock_guard<std::mutex> lock(job_mutex);
					--active_jobs;
					completed_jobs.push_back(job);
					idle_cv.notify_all();
				}
			}
		}

		void start_worker_threads(int count)
		{
			stop_worker_threads();
			if (count <= 1)
			{
				return;
			}
			stop_workers_flag = false;
			workers.reserve(static_cast<std::size_t>(count));
			for (int i = 0; i < count; ++i)
			{
				workers.emplace_back([this]() { worker_loop(); });
			}
		}

		void stop_worker_threads()
		{
			{
				const std::lock_guard<std::mutex> lock(job_mutex);
				stop_workers_flag = true;
				job_queue.clear();
			}
			job_cv.notify_all();
			for (std::thread &thread : workers)
			{
				if (thread.joinable())
				{
					thread.join();
				}
			}
			workers.clear();
			const std::lock_guard<std::mutex> lock(job_mutex);
			completed_jobs.clear();
			active_jobs = 0;
			stop_workers_flag = false;
		}

		void wait_jobs_idle()
		{
			std::unique_lock<std::mutex> lock(job_mutex);
			job_queue.clear();
			idle_cv.wait_for(lock, std::chrono::seconds(10), [this]() { return active_jobs == 0; });
			completed_jobs.clear();
		}

		void prepare_batch(int p_size, int p_seed)
		{
			if (prepared_size != p_size)
			{
				prepare_chunk_size(p_size);
				prepared_size = p_size;
			}
			if (prepared_seed != p_seed)
			{
				ensure_column_seed(p_seed);
				prepared_seed = p_seed;
			}
		}

		godot::Dictionary flush_marker_batches_to_signal(godot::Array &out_markers)
		{
			std::vector<std::vector<MarkerWorld>> batches;
			{
				const std::lock_guard<std::mutex> lock(prefab_mutex);
				batches.swap(pending_marker_batches);
			}
			out_markers = godot::Array();
			for (const auto &batch : batches)
			{
				godot::Array arr;
				for (const MarkerWorld &marker : batch)
				{
					godot::Dictionary entry;
					entry["id"] = marker.id;
					entry["tag"] = godot::String(marker.tag.c_str());
					entry["text"] = godot::String(marker.text.c_str());
					entry["position"] = marker.position;
					entry["cell"] = godot::Vector3i(static_cast<int>(std::floor(marker.position.x)), static_cast<int>(std::floor(marker.position.y)), static_cast<int>(std::floor(marker.position.z)));
					entry["placement_key"] = godot::String(marker.placement_key.c_str());
					arr.append(entry);
				}
				out_markers.append(arr);
			}
			return {};
		}
	};

	// ==================================================================
	// VoxelNativeGenerator
	// ==================================================================

	void VoxelNativeGenerator::_bind_methods()
	{
		godot::ClassDB::bind_method(godot::D_METHOD("set_seed", "seed"), &VoxelNativeGenerator::set_seed);
		godot::ClassDB::bind_method(godot::D_METHOD("get_seed"), &VoxelNativeGenerator::get_seed);
		godot::ClassDB::bind_method(godot::D_METHOD("set_chunk_size", "size"), &VoxelNativeGenerator::set_chunk_size);
		godot::ClassDB::bind_method(godot::D_METHOD("get_chunk_size"), &VoxelNativeGenerator::get_chunk_size);
		godot::ClassDB::bind_method(godot::D_METHOD("set_worker_threads", "threads"), &VoxelNativeGenerator::set_worker_threads);
		godot::ClassDB::bind_method(godot::D_METHOD("get_worker_threads"), &VoxelNativeGenerator::get_worker_threads);
		godot::ClassDB::bind_method(godot::D_METHOD("set_column_cache_limit", "limit"), &VoxelNativeGenerator::set_column_cache_limit);
		godot::ClassDB::bind_method(godot::D_METHOD("get_column_cache_limit"), &VoxelNativeGenerator::get_column_cache_limit);
		ADD_PROPERTY(godot::PropertyInfo(godot::Variant::INT, "seed"), "set_seed", "get_seed");
		ADD_PROPERTY(godot::PropertyInfo(godot::Variant::INT, "chunk_size"), "set_chunk_size", "get_chunk_size");
		ADD_PROPERTY(godot::PropertyInfo(godot::Variant::INT, "worker_threads"), "set_worker_threads", "get_worker_threads");
		ADD_PROPERTY(godot::PropertyInfo(godot::Variant::INT, "column_cache_limit"), "set_column_cache_limit", "get_column_cache_limit");

		godot::ClassDB::bind_method(godot::D_METHOD("register_prefab", "id", "data"), &VoxelNativeGenerator::register_prefab);
		godot::ClassDB::bind_method(godot::D_METHOD("add_empty_pass", "pass_name"), &VoxelNativeGenerator::add_empty_pass, DEFVAL("empty_chunk"));
		godot::ClassDB::bind_method(godot::D_METHOD("add_data_pass", "data", "voxel_map", "pass_name"), &VoxelNativeGenerator::add_data_pass, DEFVAL(godot::Dictionary()), DEFVAL("height"));
		godot::ClassDB::bind_method(godot::D_METHOD("add_caves", "config"), &VoxelNativeGenerator::add_caves);
		godot::ClassDB::bind_method(godot::D_METHOD("add_ore_veins", "config"), &VoxelNativeGenerator::add_ore_veins);
		godot::ClassDB::bind_method(godot::D_METHOD("add_replace", "config"), &VoxelNativeGenerator::add_replace);
		godot::ClassDB::bind_method(godot::D_METHOD("add_placement", "config"), &VoxelNativeGenerator::add_placement);
		godot::ClassDB::bind_method(godot::D_METHOD("add_scatter", "config"), &VoxelNativeGenerator::add_scatter);
		godot::ClassDB::bind_method(godot::D_METHOD("clear_configuration"), &VoxelNativeGenerator::clear_configuration);
		godot::ClassDB::bind_method(godot::D_METHOD("get_pass_names"), &VoxelNativeGenerator::get_pass_names);
		godot::ClassDB::bind_method(godot::D_METHOD("describe"), &VoxelNativeGenerator::describe);
		godot::ClassDB::bind_method(godot::D_METHOD("get_generated_markers", "tag"), &VoxelNativeGenerator::get_generated_markers, DEFVAL(""));
		godot::ClassDB::bind_method(godot::D_METHOD("clear_generated_markers"), &VoxelNativeGenerator::clear_generated_markers);
		godot::ClassDB::bind_method(godot::D_METHOD("prefab_buffer_stats"), &VoxelNativeGenerator::prefab_buffer_stats);
		godot::ClassDB::bind_method(godot::D_METHOD("clear_prefab_buffer"), &VoxelNativeGenerator::clear_prefab_buffer);
		godot::ClassDB::bind_method(godot::D_METHOD("column_stats"), &VoxelNativeGenerator::column_stats);
		godot::ClassDB::bind_method(godot::D_METHOD("clear_column_cache"), &VoxelNativeGenerator::clear_column_cache);
		godot::ClassDB::bind_method(godot::D_METHOD("sample_height", "world_x", "world_z"), &VoxelNativeGenerator::sample_height);
		godot::ClassDB::bind_method(godot::D_METHOD("get_column_info", "world_x", "world_z"), &VoxelNativeGenerator::get_column_info);
		godot::ClassDB::bind_method(godot::D_METHOD("generate_chunk", "coord"), &VoxelNativeGenerator::generate_chunk);
		godot::ClassDB::bind_method(godot::D_METHOD("get_stats"), &VoxelNativeGenerator::get_stats);
		godot::ClassDB::bind_method(godot::D_METHOD("get_generated_chunks"), &VoxelNativeGenerator::get_generated_chunks);
		godot::ClassDB::bind_method(godot::D_METHOD("get_total_generation_ms"), &VoxelNativeGenerator::get_total_generation_ms);
		godot::ClassDB::bind_method(godot::D_METHOD("get_last_stats"), &VoxelNativeGenerator::get_last_stats);
		ADD_PROPERTY(godot::PropertyInfo(godot::Variant::INT, "generated_chunks"), "", "get_generated_chunks");
		ADD_PROPERTY(godot::PropertyInfo(godot::Variant::FLOAT, "total_generation_ms"), "", "get_total_generation_ms");
		godot::ClassDB::bind_method(godot::D_METHOD("attach", "world"), &VoxelNativeGenerator::attach);
		godot::ClassDB::bind_method(godot::D_METHOD("detach"), &VoxelNativeGenerator::detach);
		godot::ClassDB::bind_method(godot::D_METHOD("is_attached"), &VoxelNativeGenerator::is_attached);
		godot::ClassDB::bind_method(godot::D_METHOD("_on_chunk_requested", "coord"), &VoxelNativeGenerator::_on_chunk_requested);

		ADD_SIGNAL(godot::MethodInfo("chunk_generated", godot::PropertyInfo(godot::Variant::VECTOR3I, "coord")));
		ADD_SIGNAL(godot::MethodInfo("prefab_markers_generated", godot::PropertyInfo(godot::Variant::ARRAY, "markers")));
	}

	VoxelNativeGenerator::VoxelNativeGenerator()
		: _impl(std::make_unique<Impl>())
	{
		_impl->owner = this;
		set_process(true);
	}

	VoxelNativeGenerator::~VoxelNativeGenerator()
	{
		if (_impl)
		{
			_impl->stop_worker_threads();
		}
	}

	void VoxelNativeGenerator::_ready()
	{
		set_process(true);
		if (_impl->worker_threads > 1 && _impl->workers.empty())
		{
			_impl->start_worker_threads(_impl->worker_threads);
		}
	}

	void VoxelNativeGenerator::_exit_tree()
	{
		detach();
		if (_impl)
		{
			_impl->stop_worker_threads();
		}
	}

	void VoxelNativeGenerator::set_seed(int p_seed)
	{
		_impl->seed = p_seed;
	}

	int VoxelNativeGenerator::get_seed() const
	{
		return _impl->seed;
	}

	void VoxelNativeGenerator::set_chunk_size(int p_size)
	{
		_impl->chunk_size = std::clamp(p_size, 8, 32);
	}

	int VoxelNativeGenerator::get_chunk_size() const
	{
		return _impl->chunk_size;
	}

	void VoxelNativeGenerator::set_worker_threads(int p_threads)
	{
		const int clamped = std::clamp(p_threads, 1, 16);
		if (_impl->worker_threads == clamped)
		{
			return;
		}
		_impl->wait_jobs_idle();
		_impl->worker_threads = clamped;
		_impl->start_worker_threads(clamped);
	}

	int VoxelNativeGenerator::get_worker_threads() const
	{
		return _impl->worker_threads;
	}

	void VoxelNativeGenerator::set_column_cache_limit(int limit)
	{
		_impl->column_cache_limit = std::max(1, limit);
	}

	int VoxelNativeGenerator::get_column_cache_limit() const
	{
		return _impl->column_cache_limit;
	}

	void VoxelNativeGenerator::register_prefab(const godot::String &id, const godot::Dictionary &data)
	{
		Impl::PrefabDef prefab;
		prefab.id = std::string(id.utf8().get_data());
		const godot::Array blocks = sub_array(data, "blocks");
		for (int64_t i = 0; i < blocks.size(); ++i)
		{
			if (blocks[i].get_type() != godot::Variant::DICTIONARY)
			{
				continue;
			}
			const godot::Dictionary block = godot::Dictionary(blocks[i]);
			const godot::Vector3i pos = read_vec3i(block.has("pos") ? block["pos"] : (block.has("cell") ? block["cell"] : godot::Variant(godot::Vector3i())));
			Impl::PrefabBlock parsed;
			parsed.x = pos.x;
			parsed.y = pos.y;
			parsed.z = pos.z;
			parsed.id = read_dict_int(block, "id", 0);
			parsed.turns = read_dict_int(block, "turns", 0);
			parsed.flip = read_dict_bool(block, "flip", false);
			prefab.blocks.push_back(parsed);
		}
		const godot::Array markers = sub_array(data, "markers");
		for (int64_t i = 0; i < markers.size(); ++i)
		{
			if (markers[i].get_type() != godot::Variant::DICTIONARY)
			{
				continue;
			}
			const godot::Dictionary marker = godot::Dictionary(markers[i]);
			Impl::PrefabMarker parsed;
			parsed.id = read_dict_int(marker, "id", static_cast<int>(i) + 1);
			parsed.tag = read_dict_string(marker, "tag", "marker");
			parsed.text = read_dict_string(marker, "text", "");
			parsed.position = read_vec3(marker.get("position", godot::Variant(godot::Vector3())));
			prefab.markers.push_back(parsed);
		}
		_impl->prefabs[prefab.id] = std::move(prefab);
	}

	void VoxelNativeGenerator::add_empty_pass(const godot::String &pass_name)
	{
		Impl::PassRef pass;
		pass.kind = Impl::PassKind::Empty;
		pass.name = std::string(pass_name.utf8().get_data());
		_impl->passes.push_back(pass);
		_impl->clear_columns();
	}

	void VoxelNativeGenerator::add_data_pass(const godot::Dictionary &data, const godot::Dictionary &voxel_map, const godot::String &pass_name)
	{
		Impl::DataPass parsed;
		parsed.name = std::string(pass_name.utf8().get_data());
		const godot::Dictionary fields = sub_dict(data, "fields");
		const godot::Array field_names = fields.keys();
		for (int64_t i = 0; i < field_names.size(); ++i)
		{
			const std::string field_name = read_string_variant(field_names[i]);
			if (fields[field_name.c_str()].get_type() != godot::Variant::DICTIONARY)
			{
				continue;
			}
			const godot::Dictionary spec = godot::Dictionary(fields[field_name.c_str()]);
			Impl::NoiseField field;
			field.name = field_name;
			const std::string type = read_dict_string(spec, "type", "noise2d");
			field.constant = type == "constant";
			field.value = read_dict_double(spec, "value", 0.0);
			field.noise = read_dict_string(spec, "noise", "perlin");
			field.frequency = read_dict_double(spec, "frequency", 0.01);
			field.octaves = std::max(1, read_dict_int(spec, "octaves", 1));
			field.gain = read_dict_double(spec, "gain", 0.5);
			field.lacunarity = read_dict_double(spec, "lacunarity", 2.0);
			field.seed_salt = read_dict_int(spec, "seed_salt", 0);
			field.base = read_dict_double(spec, "base", 0.0);
			field.amplitude = read_dict_double(spec, "amplitude", 1.0);
			parsed.field_indices[field.name] = static_cast<int>(parsed.fields.size());
			parsed.fields.push_back(field);
		}
		const std::string height_field = read_dict_string(data, "height_field", "height");
		const auto hf_it = parsed.field_indices.find(height_field);
		parsed.height_field = hf_it != parsed.field_indices.end() ? hf_it->second : -1;
		parsed.min_height = read_dict_int(data, "min_height", 0);
		parsed.max_height = read_dict_int(data, "max_height", 255);
		parsed.min_y = read_dict_int(data, "min_y", 0);
		const godot::Array flat_regions = sub_array(data, "flat_regions");
		for (int64_t i = 0; i < flat_regions.size(); ++i)
		{
			if (flat_regions[i].get_type() != godot::Variant::DICTIONARY)
			{
				continue;
			}
			const godot::Dictionary region = godot::Dictionary(flat_regions[i]);
			if (!region.has("top"))
			{
				continue;
			}
			Impl::FlatRegion parsed_region;
			const int x0 = read_dict_int(region, "min_x", 0);
			const int x1 = read_dict_int(region, "max_x", 0);
			const int z0 = read_dict_int(region, "min_z", 0);
			const int z1 = read_dict_int(region, "max_z", 0);
			parsed_region.min_x = std::min(x0, x1);
			parsed_region.max_x = std::max(x0, x1);
			parsed_region.min_z = std::min(z0, z1);
			parsed_region.max_z = std::max(z0, z1);
			parsed_region.top = read_dict_int(region, "top", 0);
			parsed_region.blend = std::max(0, read_dict_int(region, "blend", 0));
			parsed.flat_regions.push_back(parsed_region);
		}
		auto resolve_voxel = [&voxel_map](const godot::Variant &value) -> int {
			if (value.get_type() == godot::Variant::INT || value.get_type() == godot::Variant::FLOAT)
			{
				return static_cast<int>(read_int_variant(value, 0));
			}
			if (value.get_type() == godot::Variant::STRING || value.get_type() == godot::Variant::STRING_NAME)
			{
				const godot::String key = godot::String(value);
				if (voxel_map.has(key))
				{
					return static_cast<int>(read_int_variant(voxel_map[key], 0));
				}
				const std::string key_str = std::string(key.utf8().get_data());
				if (!key_str.empty() && voxel_map.has(godot::String(key_str.c_str())))
				{
					return static_cast<int>(read_int_variant(voxel_map[godot::String(key_str.c_str())], 0));
				}
			}
			return 0;
		};
		auto parse_rule = [&](const godot::Dictionary &rule_dict) -> Impl::DataRule {
			Impl::DataRule rule;
			rule.id = read_dict_string(rule_dict, "id", "default");
			rule.surface_id = resolve_voxel(rule_dict.get("surface", rule_dict.get("surface_id", godot::Variant(0))));
			rule.subsurface_id = resolve_voxel(rule_dict.get("subsurface", rule_dict.get("subsurface_id", godot::Variant(0))));
			rule.fill_id = resolve_voxel(rule_dict.get("fill", rule_dict.get("fill_id", godot::Variant(0))));
			rule.subsurface_depth = read_dict_int(rule_dict, "subsurface_depth", 2);
			const godot::Dictionary when = sub_dict(rule_dict, "when");
			const godot::Array keys = when.keys();
			for (int64_t i = 0; i < keys.size(); ++i)
			{
				std::string key = read_string_variant(keys[i]);
				int mode = 0;
				double a = 0.0;
				double b = 0.0;
				std::string field_name = key;
				if (!parsed.field_indices.count(field_name))
				{
					if (key.size() > 4 && key.substr(key.size() - 4) == "_min")
					{
						field_name = key.substr(0, key.size() - 4);
						mode = 1;
					}
					else if (key.size() > 4 && key.substr(key.size() - 4) == "_max")
					{
						field_name = key.substr(0, key.size() - 4);
						mode = 2;
					}
				}
				const auto field_it = parsed.field_indices.find(field_name);
				if (field_it == parsed.field_indices.end())
				{
					continue;
				}
				const godot::Variant condition_value = when[key.c_str()];
				if (mode == 1 || mode == 2)
				{
					a = read_double_variant(condition_value, 0.0);
				}
				else if (condition_value.get_type() == godot::Variant::ARRAY)
				{
					const godot::Array arr = godot::Array(condition_value);
					mode = 0;
					a = arr.size() > 0 ? read_double_variant(arr[0], 0.0) : 0.0;
					b = arr.size() > 1 ? read_double_variant(arr[1], 0.0) : a;
				}
				else if (condition_value.get_type() == godot::Variant::DICTIONARY)
				{
					const godot::Dictionary cond = godot::Dictionary(condition_value);
					mode = 0;
					a = cond.has("min") ? read_double_variant(cond["min"], 0.0) : -std::numeric_limits<double>::infinity();
					b = cond.has("max") ? read_double_variant(cond["max"], 0.0) : std::numeric_limits<double>::infinity();
				}
				else
				{
					mode = 3;
					a = read_double_variant(condition_value, 0.0);
				}
				Impl::RuleCondition condition;
				condition.field_index = field_it->second;
				condition.mode = mode;
				condition.a = a;
				condition.b = b;
				rule.conditions.push_back(condition);
			}
			return rule;
		};
		const godot::Array rules = sub_array(data, "rules");
		for (int64_t i = 0; i < rules.size(); ++i)
		{
			if (rules[i].get_type() == godot::Variant::DICTIONARY)
			{
				parsed.rules.push_back(parse_rule(godot::Dictionary(rules[i])));
			}
		}
		if (data.has("default_rule") && data["default_rule"].get_type() == godot::Variant::DICTIONARY)
		{
			parsed.default_rule = parse_rule(godot::Dictionary(data["default_rule"]));
			parsed.has_default_rule = true;
		}
		const int index = static_cast<int>(_impl->data_passes.size());
		_impl->data_passes.push_back(std::move(parsed));
		Impl::PassRef pass;
		pass.kind = Impl::PassKind::Data;
		pass.index = index;
		pass.name = _impl->data_passes[static_cast<std::size_t>(index)].name;
		_impl->passes.push_back(pass);
		_impl->clear_columns();
	}

	void VoxelNativeGenerator::add_caves(const godot::Dictionary &config)
	{
		Impl::CavesPass pass;
		pass.name = read_dict_string(config, "name", "caves");
		pass.threshold = read_dict_double(config, "threshold", 0.64);
		pass.frequency = read_dict_double(config, "frequency", 0.07);
		pass.min_y = read_dict_int(config, "min_y", 2);
		pass.max_y = read_dict_int(config, "max_y", 30);
		pass.surface_margin = read_dict_int(config, "surface_margin", 4);
		pass.octaves = read_dict_int(config, "octaves", 2);
		pass.gain = read_dict_double(config, "gain", 0.5);
		pass.seed_salt = read_dict_int(config, "seed_salt", 911);
		const godot::Array carve_ids = sub_array(config, "carve_ids");
		for (int64_t i = 0; i < carve_ids.size(); ++i)
		{
			pass.carve_ids.push_back(static_cast<int>(read_int_variant(carve_ids[i], 0)));
		}
		const int index = static_cast<int>(_impl->caves_passes.size());
		_impl->caves_passes.push_back(pass);
		Impl::PassRef ref;
		ref.kind = Impl::PassKind::Caves;
		ref.index = index;
		ref.name = pass.name;
		_impl->passes.push_back(ref);
	}

	void VoxelNativeGenerator::add_ore_veins(const godot::Dictionary &config)
	{
		Impl::OrePass pass;
		pass.name = read_dict_string(config, "name", "ore_veins");
		pass.threshold = read_dict_double(config, "threshold", 0.68);
		pass.frequency = read_dict_double(config, "frequency", 0.16);
		pass.min_y = read_dict_int(config, "min_y", 1);
		pass.max_y = read_dict_int(config, "max_y", 32);
		pass.octaves = read_dict_int(config, "octaves", 2);
		pass.seed_salt = read_dict_int(config, "seed_salt", 733);
		pass.with_id = read_dict_int(config, "with_id", 10);
		const godot::Array replace_ids = sub_array(config, "replace_ids");
		for (int64_t i = 0; i < replace_ids.size(); ++i)
		{
			pass.replace_ids.push_back(static_cast<int>(read_int_variant(replace_ids[i], 0)));
		}
		const int index = static_cast<int>(_impl->ore_passes.size());
		_impl->ore_passes.push_back(pass);
		Impl::PassRef ref;
		ref.kind = Impl::PassKind::Ore;
		ref.index = index;
		ref.name = pass.name;
		_impl->passes.push_back(ref);
	}

	void VoxelNativeGenerator::add_replace(const godot::Dictionary &config)
	{
		Impl::ReplacePass pass;
		pass.name = read_dict_string(config, "name", "replace");
		const godot::Array from_ids = sub_array(config, "from_ids");
		for (int64_t i = 0; i < from_ids.size(); ++i)
		{
			pass.from_ids.push_back(static_cast<int>(read_int_variant(from_ids[i], 0)));
		}
		pass.to_id = read_dict_int(config, "to_id", 0);
		pass.min_y = read_dict_int(config, "min_y", -100000);
		pass.max_y = read_dict_int(config, "max_y", 100000);
		pass.chance = read_dict_double(config, "chance", 1.0);
		pass.seed_salt = read_dict_int(config, "seed_salt", 31337);
		pass.output_turns = read_dict_int(config, "output_turns", 0);
		pass.output_flip = read_dict_bool(config, "output_flip", false);
		const int index = static_cast<int>(_impl->replace_passes.size());
		_impl->replace_passes.push_back(pass);
		Impl::PassRef ref;
		ref.kind = Impl::PassKind::Replace;
		ref.index = index;
		ref.name = pass.name;
		_impl->passes.push_back(ref);
	}

	void VoxelNativeGenerator::add_placement(const godot::Dictionary &config)
	{
		Impl::PlacementPass pass;
		pass.name = read_dict_string(config, "name", "prefab_placement");
		const godot::Array items = sub_array(config, "placements");
		for (int64_t i = 0; i < items.size(); ++i)
		{
			if (items[i].get_type() != godot::Variant::DICTIONARY)
			{
				continue;
			}
			const godot::Dictionary item = godot::Dictionary(items[i]);
			Impl::PlacementItem placement;
			placement.prefab_id = read_dict_string(item, "prefab_id", "");
			if (placement.prefab_id.empty())
			{
				placement.prefab_id = read_dict_string(item, "id", "");
			}
			if (placement.prefab_id.empty())
			{
				continue;
			}
			placement.origin = read_vec3i(item.get("origin", godot::Variant(godot::Vector3i())));
			placement.turns = read_dict_int(item, "turns", 0);
			placement.snap_to_surface = read_dict_bool(item, "snap_to_surface", false);
			placement.surface_offset = read_dict_int(item, "surface_offset", 0);
			placement.skip_existing = read_dict_bool(item, "skip_existing", false);
			pass.items.push_back(placement);
		}
		const int index = static_cast<int>(_impl->placement_passes.size());
		_impl->placement_passes.push_back(pass);
		Impl::PassRef ref;
		ref.kind = Impl::PassKind::Placement;
		ref.index = index;
		ref.name = pass.name;
		_impl->passes.push_back(ref);
	}

	void VoxelNativeGenerator::add_scatter(const godot::Dictionary &config)
	{
		Impl::ScatterPass pass;
		pass.name = read_dict_string(config, "name", "prefab_scatter");
		const std::string single_id = read_dict_string(config, "prefab_id", "");
		if (!single_id.empty())
		{
			Impl::ScatterVariant variant;
			variant.prefab_id = single_id;
			variant.weight = 1.0;
			pass.variants.push_back(variant);
		}
		const godot::Array variants = sub_array(config, "prefab_variants");
		for (int64_t i = 0; i < variants.size(); ++i)
		{
			if (variants[i].get_type() != godot::Variant::DICTIONARY)
			{
				continue;
			}
			const godot::Dictionary item = godot::Dictionary(variants[i]);
			const std::string prefab_id = read_dict_string(item, "prefab_id", "");
			if (prefab_id.empty())
			{
				continue;
			}
			Impl::ScatterVariant variant;
			variant.prefab_id = prefab_id;
			variant.weight = std::max(0.0001, read_dict_double(item, "weight", 1.0));
			pass.variants.push_back(variant);
		}
		pass.spacing = read_dict_int(config, "spacing", 10);
		pass.chance = read_dict_double(config, "chance", 0.5);
		const auto read_region = [&config](const char *key, int fallback_x, int fallback_z) -> std::pair<int, int> {
			if (!config.has(key))
			{
				return {fallback_x, fallback_z};
			}
			const godot::Variant value = config[key];
			if (value.get_type() == godot::Variant::VECTOR2I)
			{
				const godot::Vector2i v = godot::Vector2i(value);
				return {v.x, v.y};
			}
			if (value.get_type() == godot::Variant::ARRAY)
			{
				const godot::Array arr = godot::Array(value);
				if (arr.size() >= 2)
				{
					return {static_cast<int>(read_int_variant(arr[0], fallback_x)), static_cast<int>(read_int_variant(arr[1], fallback_z))};
				}
			}
			return {fallback_x, fallback_z};
		};
		const auto region_min = read_region("region_min", -1000000, -1000000);
		const auto region_max = read_region("region_max", 1000000, 1000000);
		pass.region_min_x = region_min.first;
		pass.region_min_z = region_min.second;
		pass.region_max_x = region_max.first;
		pass.region_max_z = region_max.second;
		const godot::Array exclusions = sub_array(config, "exclusion_regions");
		for (int64_t i = 0; i < exclusions.size(); ++i)
		{
			Impl::RectZone zone;
			if (exclusions[i].get_type() == godot::Variant::RECT2I)
			{
				const godot::Rect2i rect = godot::Rect2i(exclusions[i]);
				zone.min_x = rect.position.x;
				zone.max_x = rect.position.x + rect.size.x - 1;
				zone.min_z = rect.position.y;
				zone.max_z = rect.position.y + rect.size.y - 1;
			}
			else if (exclusions[i].get_type() == godot::Variant::DICTIONARY)
			{
				const godot::Dictionary region = godot::Dictionary(exclusions[i]);
				const int x0 = read_dict_int(region, "min_x", 0);
				const int x1 = read_dict_int(region, "max_x", 0);
				const int z0 = read_dict_int(region, "min_z", 0);
				const int z1 = read_dict_int(region, "max_z", 0);
				zone.min_x = std::min(x0, x1);
				zone.max_x = std::max(x0, x1);
				zone.min_z = std::min(z0, z1);
				zone.max_z = std::max(z0, z1);
			}
			else
			{
				continue;
			}
			pass.exclusion_regions.push_back(zone);
		}
		const godot::Array biomes = sub_array(config, "biome_ids");
		for (int64_t i = 0; i < biomes.size(); ++i)
		{
			pass.biome_ids.push_back(read_string_variant(biomes[i]));
		}
		const godot::Array surfaces = sub_array(config, "surface_ids");
		for (int64_t i = 0; i < surfaces.size(); ++i)
		{
			pass.surface_ids.push_back(static_cast<int>(read_int_variant(surfaces[i], 0)));
		}
		pass.min_height = read_dict_int(config, "min_height", std::numeric_limits<int>::min() / 2);
		pass.max_height = read_dict_int(config, "max_height", std::numeric_limits<int>::max() / 2);
		pass.max_slope = read_dict_double(config, "max_slope", -1.0);
		pass.jitter = std::max(0, read_dict_int(config, "jitter", 0));
		pass.fixed_y = read_dict_int(config, "fixed_y", -1);
		pass.surface_offset = read_dict_int(config, "surface_offset", 0);
		pass.base_turns = read_dict_int(config, "base_turns", 0);
		pass.random_turns = read_dict_bool(config, "random_turns", true);
		pass.skip_existing = read_dict_bool(config, "skip_existing", false);
		pass.seed_salt = read_dict_int(config, "seed_salt", 4242);
		const int index = static_cast<int>(_impl->scatter_passes.size());
		_impl->scatter_passes.push_back(pass);
		Impl::PassRef ref;
		ref.kind = Impl::PassKind::Scatter;
		ref.index = index;
		ref.name = pass.name;
		_impl->passes.push_back(ref);
	}

	void VoxelNativeGenerator::clear_configuration()
	{
		_impl->wait_jobs_idle();
		_impl->passes.clear();
		_impl->data_passes.clear();
		_impl->caves_passes.clear();
		_impl->ore_passes.clear();
		_impl->replace_passes.clear();
		_impl->placement_passes.clear();
		_impl->scatter_passes.clear();
		_impl->prefabs.clear();
		_impl->clear_columns();
		clear_prefab_buffer();
		clear_generated_markers();
	}

	godot::Array VoxelNativeGenerator::get_pass_names() const
	{
		godot::Array result;
		for (const Impl::PassRef &pass : _impl->passes)
		{
			result.append(godot::String(pass.name.c_str()));
		}
		return result;
	}

	godot::Dictionary VoxelNativeGenerator::describe() const
	{
		godot::Dictionary result;
		result["engine"] = "native_cpp";
		result["worker_threads"] = _impl->worker_threads;
		result["attached"] = _impl->attached;
		result["generated_chunks"] = _impl->generated_chunks;
		result["passes"] = get_pass_names();
		result["prefab_buffer"] = prefab_buffer_stats();
		result["columns"] = column_stats();
		result["generated_markers"] = static_cast<int>(_impl->generated_markers.size());
		return result;
	}

	godot::Array VoxelNativeGenerator::get_generated_markers(const godot::String &tag) const
	{
		godot::Array result;
		const std::string filter = std::string(tag.utf8().get_data());
		const std::lock_guard<std::mutex> lock(_impl->prefab_mutex);
		for (const Impl::MarkerWorld &marker : _impl->generated_markers)
		{
			if (!filter.empty() && marker.tag != filter)
			{
				continue;
			}
			godot::Dictionary entry;
			entry["id"] = marker.id;
			entry["tag"] = godot::String(marker.tag.c_str());
			entry["text"] = godot::String(marker.text.c_str());
			entry["position"] = marker.position;
			entry["cell"] = godot::Vector3i(static_cast<int>(std::floor(marker.position.x)), static_cast<int>(std::floor(marker.position.y)), static_cast<int>(std::floor(marker.position.z)));
			entry["placement_key"] = godot::String(marker.placement_key.c_str());
			result.append(entry);
		}
		return result;
	}

	void VoxelNativeGenerator::clear_generated_markers()
	{
		const std::lock_guard<std::mutex> lock(_impl->prefab_mutex);
		_impl->generated_markers.clear();
		_impl->marker_keys.clear();
		_impl->pending_marker_batches.clear();
	}

	godot::Dictionary VoxelNativeGenerator::prefab_buffer_stats() const
	{
		godot::Dictionary result;
		const std::lock_guard<std::mutex> lock(_impl->prefab_mutex);
		int multi_chunk = 0;
		int overflow_chunks = 0;
		int spilled = 0;
		for (const auto &[key, placement] : _impl->buffer_placements)
		{
			(void)key;
			if (placement.spilled)
			{
				++spilled;
			}
			if (placement.chunks.size() > 1)
			{
				++multi_chunk;
				overflow_chunks += static_cast<int>(placement.chunks.size()) - 1;
			}
		}
		result["placements"] = static_cast<int>(_impl->buffer_placements.size());
		result["cached_buckets"] = static_cast<int>(_impl->buckets.size());
		result["cached_cells"] = _impl->cached_cells;
		result["multi_chunk_placements"] = multi_chunk;
		result["overflow_chunks"] = overflow_chunks;
		result["spilled_placements"] = spilled;
		result["registered_placements"] = _impl->registered_placements;
		result["bucket_hits"] = _impl->bucket_hits;
		result["bucket_misses"] = _impl->bucket_misses;
		result["lazy_bucket_builds"] = _impl->lazy_bucket_builds;
		result["cache_evictions"] = _impl->cache_evictions;
		result["placement_evictions"] = _impl->placement_evictions;
		result["cells_written"] = _impl->cells_written;
		return result;
	}

	void VoxelNativeGenerator::clear_prefab_buffer()
	{
		const std::lock_guard<std::mutex> lock(_impl->prefab_mutex);
		_impl->buffer_placements.clear();
		_impl->buffer_placement_order.clear();
		_impl->buckets.clear();
		_impl->bucket_order.clear();
		_impl->bucket_owner.clear();
		_impl->cached_cells = 0;
	}

	godot::Dictionary VoxelNativeGenerator::column_stats() const
	{
		godot::Dictionary result;
		const std::lock_guard<std::mutex> lock(_impl->columns_mutex);
		result["cached_columns"] = static_cast<int>(_impl->columns.size());
		result["column_cache_hits"] = _impl->column_hits;
		result["column_cache_misses"] = _impl->column_misses;
		result["column_cache_limit"] = _impl->column_cache_limit;
		return result;
	}

	void VoxelNativeGenerator::clear_column_cache()
	{
		_impl->clear_columns();
		_impl->prepared_seed = std::numeric_limits<int>::min();
	}

	int VoxelNativeGenerator::sample_height(int world_x, int world_z)
	{
		const int p_seed = (_impl->world != nullptr) ? _impl->world->get_seed() : _impl->seed;
		return _impl->get_column(world_x, world_z, p_seed)->height;
	}

	godot::Dictionary VoxelNativeGenerator::get_column_info(int world_x, int world_z)
	{
		const int p_seed = (_impl->world != nullptr) ? _impl->world->get_seed() : _impl->seed;
		const auto column = _impl->get_column(world_x, world_z, p_seed);
		godot::Dictionary result;
		result["x"] = column->x;
		result["z"] = column->z;
		result["height"] = column->height;
		result["has_height"] = column->has_height;
		result["biome_id"] = godot::String(column->biome_id.c_str());
		result["surface_id"] = column->surface_id;
		result["subsurface_id"] = column->subsurface_id;
		result["fill_id"] = column->fill_id;
		result["subsurface_depth"] = column->subsurface_depth;
		godot::Dictionary fields;
		for (const auto &[name, value] : column->fields)
		{
			fields[godot::String(name.c_str())] = value;
		}
		result["fields"] = fields;
		return result;
	}

	godot::Dictionary VoxelNativeGenerator::generate_chunk(const godot::Vector3i &coord)
	{
		const int p_size = (_impl->world != nullptr) ? _impl->world->get_chunk_size() : _impl->chunk_size;
		const int p_seed = (_impl->world != nullptr) ? _impl->world->get_seed() : _impl->seed;
		_impl->prepare_batch(p_size, p_seed);
		std::vector<std::pair<std::string, double>> timings;
		int executed = 0;
		double elapsed = 0.0;
		Volume volume = _impl->generate_volume(coord, std::max(8, p_size), p_seed, timings, executed, elapsed);
		_impl->total_generation_ms += elapsed;
		// Flush marker signal batches on the calling (main) thread.
		godot::Array marker_batches;
		_impl->flush_marker_batches_to_signal(marker_batches);
		for (int64_t i = 0; i < marker_batches.size(); ++i)
		{
			emit_signal("prefab_markers_generated", godot::Array(marker_batches[i]));
		}
		godot::PackedInt32Array ids;
		ids.resize(static_cast<int64_t>(volume.ids.size()));
		for (std::size_t i = 0; i < volume.ids.size(); ++i)
		{
			ids[static_cast<int64_t>(i)] = volume.ids[i];
		}
		godot::PackedByteArray orientations;
		orientations.resize(static_cast<int64_t>(volume.orientations.size()));
		for (std::size_t i = 0; i < volume.orientations.size(); ++i)
		{
			orientations[static_cast<int64_t>(i)] = volume.orientations[i];
		}
		godot::Dictionary result;
		result["coord"] = coord;
		result["size"] = godot::Vector3i(p_size, p_size, p_size);
		result["seed"] = p_seed;
		result["ids"] = ids;
		result["orientations"] = orientations;
		result["hash"] = godot::String(hex_hash(volume_hash(volume)).c_str());
		result["voxel_count"] = volume.voxel_count();
		result["pass_count"] = executed;
		godot::Array timing_array;
		for (const auto &[name, ms] : timings)
		{
			godot::Dictionary timing;
			timing["name"] = godot::String(name.c_str());
			timing["ms"] = ms;
			timing_array.append(timing);
		}
		result["pass_timings"] = timing_array;
		result["generation_ms"] = elapsed;
		_impl->last_stats = result;
		return result;
	}

	godot::Dictionary VoxelNativeGenerator::get_stats() const
	{
		godot::Dictionary result;
		result["generated_chunks"] = _impl->generated_chunks;
		result["total_generation_ms"] = _impl->total_generation_ms;
		result["worker_threads"] = _impl->worker_threads;
		result["attached"] = _impl->attached;
		result["queued_requests"] = static_cast<int>(_impl->pending_requests.size());
		result["inflight_requests"] = static_cast<int>(_impl->inflight_requests.size());
		return result;
	}

	int VoxelNativeGenerator::get_generated_chunks() const
	{
		return _impl->generated_chunks;
	}

	double VoxelNativeGenerator::get_total_generation_ms() const
	{
		return _impl->total_generation_ms;
	}

	godot::Dictionary VoxelNativeGenerator::get_last_stats() const
	{
		return _impl->last_stats;
	}

	void VoxelNativeGenerator::attach(godot::Node *p_world)
	{
		VoxelWorld *typed_world = godot::Object::cast_to<VoxelWorld>(p_world);
		if (typed_world == nullptr)
		{
			return;
		}
		if (_impl->attached && _impl->world == typed_world)
		{
			return;
		}
		if (_impl->attached)
		{
			detach();
		}
		_impl->world = typed_world;
		typed_world->set_remote_source(true);
		if (get_parent() == nullptr)
		{
			typed_world->add_child(this);
		}
		if (_impl->worker_threads > 1 && _impl->workers.empty())
		{
			_impl->start_worker_threads(_impl->worker_threads);
		}
		const godot::Callable callback(this, "_on_chunk_requested");
		if (!typed_world->is_connected("chunk_requested", callback))
		{
			typed_world->connect("chunk_requested", callback);
		}
		set_process(true);
		_impl->attached = true;
		++_impl->epoch;
		_impl->prepared_size = -1;
		_impl->prepared_seed = std::numeric_limits<int>::min();
		_impl->queued_requests.clear();
		_impl->inflight_requests.clear();
		_impl->pending_requests.clear();
		_impl->clear_columns();
		clear_generated_markers();
	}

	void VoxelNativeGenerator::detach()
	{
		if (_impl->world != nullptr)
		{
			const godot::Callable callback(this, "_on_chunk_requested");
			if (_impl->world->is_connected("chunk_requested", callback))
			{
				_impl->world->disconnect("chunk_requested", callback);
			}
		}
		_impl->attached = false;
		++_impl->epoch;
		_impl->wait_jobs_idle();
		_impl->pending_requests.clear();
		_impl->queued_requests.clear();
		_impl->inflight_requests.clear();
		_impl->world = nullptr;
	}

	bool VoxelNativeGenerator::is_attached() const
	{
		return _impl->attached && _impl->world != nullptr;
	}

	void VoxelNativeGenerator::_on_chunk_requested(const godot::Vector3i &coord)
	{
		if (!_impl->attached || _impl->world == nullptr)
		{
			return;
		}
		const int p_size = _impl->world->get_chunk_size();
		const int p_seed = _impl->world->get_seed();
		if (_impl->worker_threads <= 1)
		{
			_impl->prepare_batch(p_size, p_seed);
			std::vector<std::pair<std::string, double>> timings;
			int executed = 0;
			double elapsed = 0.0;
			const Volume volume = _impl->generate_volume(coord, std::max(8, p_size), p_seed, timings, executed, elapsed);
			_impl->total_generation_ms += elapsed;
			godot::Array marker_batches;
			_impl->flush_marker_batches_to_signal(marker_batches);
			for (int64_t i = 0; i < marker_batches.size(); ++i)
			{
				emit_signal("prefab_markers_generated", godot::Array(marker_batches[i]));
			}
			godot::PackedInt32Array ids;
			ids.resize(static_cast<int64_t>(volume.ids.size()));
			for (std::size_t i = 0; i < volume.ids.size(); ++i)
			{
				ids[static_cast<int64_t>(i)] = volume.ids[i];
			}
			godot::PackedByteArray orientations;
			orientations.resize(static_cast<int64_t>(volume.orientations.size()));
			for (std::size_t i = 0; i < volume.orientations.size(); ++i)
			{
				orientations[static_cast<int64_t>(i)] = volume.orientations[i];
			}
			if (_impl->world->supply_chunk_volume(coord, ids, orientations))
			{
				++_impl->generated_chunks;
				emit_signal("chunk_generated", coord);
			}
			return;
		}
		const Impl::CoordKey key{coord.x, coord.y, coord.z};
		if (_impl->queued_requests.count(key) || _impl->inflight_requests.count(key))
		{
			return;
		}
		_impl->queued_requests.insert(key);
		_impl->pending_requests.push_back(coord);
		// Drain queue.
		if (_impl->workers.empty())
		{
			_impl->start_worker_threads(_impl->worker_threads);
		}
		_impl->prepare_batch(p_size, p_seed);
		while (static_cast<int>(_impl->inflight_requests.size()) < _impl->worker_threads && !_impl->pending_requests.empty())
		{
			const godot::Vector3i next = _impl->pending_requests.front();
			_impl->pending_requests.pop_front();
			const Impl::CoordKey next_key{next.x, next.y, next.z};
			_impl->queued_requests.erase(next_key);
			if (_impl->inflight_requests.count(next_key))
			{
				continue;
			}
			auto job = std::make_shared<Impl::GenJob>();
			job->coord = next;
			job->size = std::max(8, p_size);
			job->seed = p_seed;
			job->epoch = _impl->epoch;
			{
				const std::lock_guard<std::mutex> lock(_impl->job_mutex);
				_impl->job_queue.push_back(job);
			}
			_impl->inflight_requests.insert(next_key);
			_impl->job_cv.notify_one();
		}
	}

	void VoxelNativeGenerator::_process(double delta)
	{
		(void)delta;
		if (!_impl->attached)
		{
			return;
		}
		std::deque<std::shared_ptr<Impl::GenJob>> done;
		{
			const std::lock_guard<std::mutex> lock(_impl->job_mutex);
			done.swap(_impl->completed_jobs);
		}
		for (const auto &job : done)
		{
			const Impl::CoordKey key{job->coord.x, job->coord.y, job->coord.z};
			_impl->inflight_requests.erase(key);
			if (job->epoch != _impl->epoch)
			{
				continue;
			}
			_impl->total_generation_ms += job->elapsed_ms;
			_impl->last_stats = godot::Dictionary();
			godot::Array marker_batches;
			_impl->flush_marker_batches_to_signal(marker_batches);
			for (int64_t i = 0; i < marker_batches.size(); ++i)
			{
				emit_signal("prefab_markers_generated", godot::Array(marker_batches[i]));
			}
			if (_impl->world == nullptr)
			{
				continue;
			}
			godot::PackedInt32Array ids;
			ids.resize(static_cast<int64_t>(job->volume.ids.size()));
			for (std::size_t i = 0; i < job->volume.ids.size(); ++i)
			{
				ids[static_cast<int64_t>(i)] = job->volume.ids[i];
			}
			godot::PackedByteArray orientations;
			orientations.resize(static_cast<int64_t>(job->volume.orientations.size()));
			for (std::size_t i = 0; i < job->volume.orientations.size(); ++i)
			{
				orientations[static_cast<int64_t>(i)] = job->volume.orientations[i];
			}
			if (_impl->world->supply_chunk_volume(job->coord, ids, orientations))
			{
				++_impl->generated_chunks;
				emit_signal("chunk_generated", job->coord);
			}
		}
		if (_impl->world == nullptr)
		{
			return;
		}
		// Schedule more queued requests.
		const int p_size = _impl->world->get_chunk_size();
		const int p_seed = _impl->world->get_seed();
		if (_impl->prepared_size != p_size || _impl->prepared_seed != p_seed)
		{
			_impl->prepare_batch(p_size, p_seed);
		}
		while (static_cast<int>(_impl->inflight_requests.size()) < _impl->worker_threads && !_impl->pending_requests.empty())
		{
			const godot::Vector3i next = _impl->pending_requests.front();
			_impl->pending_requests.pop_front();
			const Impl::CoordKey next_key{next.x, next.y, next.z};
			_impl->queued_requests.erase(next_key);
			if (_impl->inflight_requests.count(next_key))
			{
				continue;
			}
			auto job = std::make_shared<Impl::GenJob>();
			job->coord = next;
			job->size = std::max(8, p_size);
			job->seed = p_seed;
			job->epoch = _impl->epoch;
			{
				const std::lock_guard<std::mutex> lock(_impl->job_mutex);
				_impl->job_queue.push_back(job);
			}
			_impl->inflight_requests.insert(next_key);
			_impl->job_cv.notify_one();
		}
		// Ensure all marker batches emitted even when no jobs completed.
		godot::Array marker_batches;
		_impl->flush_marker_batches_to_signal(marker_batches);
		for (int64_t i = 0; i < marker_batches.size(); ++i)
		{
			emit_signal("prefab_markers_generated", godot::Array(marker_batches[i]));
		}
	}
}
