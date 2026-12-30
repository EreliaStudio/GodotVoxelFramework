#pragma once

#include <algorithm>
#include <array>
#include <cstdint>
#include <memory>
#include <string>
#include <unordered_map>
#include <vector>

#include <godot_cpp/variant/color.hpp>
#include <godot_cpp/variant/vector2.hpp>
#include <godot_cpp/variant/vector2i.hpp>
#include <godot_cpp/variant/vector3.hpp>
#include <godot_cpp/variant/vector3i.hpp>

namespace vx
{
	using godot::Color;
	using godot::Vector2;
	using godot::Vector2i;
	using godot::Vector3;
	using godot::Vector3i;

	// Direction order: +X, -X, +Y, -Y, +Z, -Z. `direction ^ 1` is the opposite face.
	inline constexpr int DirPx = 0;
	inline constexpr int DirNx = 1;
	inline constexpr int DirPy = 2;
	inline constexpr int DirNy = 3;
	inline constexpr int DirPz = 4;
	inline constexpr int DirNz = 5;
	inline constexpr int kDirectionCount = 6;

	[[nodiscard]] constexpr int opposite_dir(int direction) noexcept
	{
		return direction ^ 1;
	}

	struct DirectionInfo
	{
		int dx;
		int dy;
		int dz;
		Vector3 normal;
		Vector3 corners[4];
	};

	[[nodiscard]] const DirectionInfo &direction_info(int direction) noexcept;
	[[nodiscard]] const std::array<Vector2, 4> &quad_uvs() noexcept;

	struct Volume
	{
		Vector3i size{0, 0, 0};
		std::vector<int32_t> ids;
		// Per-cell orientation: bits 0-1 = horizontal turns (0..3), bit 2 = vertical flip.
		std::vector<std::uint8_t> orientations;

		[[nodiscard]] bool in_bounds(int x, int y, int z) const noexcept
		{
			return x >= 0 && y >= 0 && z >= 0 && x < size.x && y < size.y && z < size.z;
		}
		[[nodiscard]] int index(int x, int y, int z) const noexcept
		{
			return x + y * size.x + z * size.x * size.y;
		}
		[[nodiscard]] int32_t at(int x, int y, int z) const noexcept
		{
			return in_bounds(x, y, z) ? ids[static_cast<std::size_t>(index(x, y, z))] : 0;
		}
		[[nodiscard]] std::uint8_t orientation_at(int x, int y, int z) const noexcept
		{
			if (!in_bounds(x, y, z) || orientations.empty())
			{
				return 0;
			}
			return orientations[static_cast<std::size_t>(index(x, y, z))] & 7u;
		}
		void set(int x, int y, int z, int32_t id)
		{
			set_oriented(x, y, z, id, 0);
		}
		void set_oriented(int x, int y, int z, int32_t id, std::uint8_t orientation)
		{
			if (in_bounds(x, y, z))
			{
				const std::size_t cell = static_cast<std::size_t>(index(x, y, z));
				ids[cell] = id;
				if (orientations.size() == ids.size())
				{
					orientations[cell] = id == 0 ? 0 : (orientation & 7u);
				}
			}
		}
		void allocate(const Vector3i &new_size)
		{
			size = new_size;
			const std::size_t count = static_cast<std::size_t>(std::max(0, new_size.x) * std::max(0, new_size.y) * std::max(0, new_size.z));
			ids.assign(count, 0);
			orientations.assign(count, 0);
		}
		[[nodiscard]] int voxel_count() const noexcept
		{
			int count = 0;
			for (const int32_t id : ids)
			{
				count += id != 0 ? 1 : 0;
			}
			return count;
		}
	};

	using VolumePtr = std::shared_ptr<const Volume>;

	struct DirectionStyle
	{
		int sprite = 0;
		Color color{0.7f, 0.76f, 0.86f, 1.0f};
	};

	struct VoxelStyle
	{
		std::array<DirectionStyle, 6> faces{};
	};

	// Interleaved, ready-to-copy mesh vertex. UVs and colours are baked at MeshSpec build
	// (atlas mapping or fallback vertex colour) so templates never resolve slots at runtime.
	struct MeshVertex
	{
		Vector3 position{};
		Vector3 normal{0.0f, 1.0f, 0.0f};
		Vector2 uv{};
		Color color{1.0f, 1.0f, 1.0f, 1.0f};
	};

	// Convex polygon in cell-local space. `boundary` is -1 for inner-shell polygons, or
	// 0..5 when all vertices lie on the corresponding unit-cube boundary plane (Sparkle rule).
	struct ShapePolygon
	{
		std::vector<MeshVertex> vertices;
		Vector3 normal{0.0f, 1.0f, 0.0f};
		int boundary = -1;
	};

	struct OrientedShape
	{
		std::array<std::vector<ShapePolygon>, kDirectionCount> outer;
		std::vector<ShapePolygon> inner;
		std::array<bool, kDirectionCount> has_outer{};
		bool has_inner = false;
		bool is_full_cube = false;
	};

	struct ShapeDefinition
	{
		int32_t id = 0;
		std::uint32_t index = 0;
		// Translucent voxels are meshed into the translucent surface and do not occlude
		// opaque neighbour faces (glass/water).
		bool translucent = false;
		// Indexed by (vertical_flip ? 4 : 0) | horizontal_turns (Sparkle convention).
		std::array<OrientedShape, 8> orientations;
	};

	// Immutable after finalize(); shared between worker threads and persistent meshers.
	struct MeshSpec
	{
		std::vector<ShapeDefinition> shapes;
		std::unordered_map<int32_t, std::uint32_t> shape_index;
		std::vector<const ShapeDefinition *> fast_lookup;
		Vector2i atlas_grid{4, 4};
		bool use_atlas = false;

		// Sorts definitions, assigns dense indices and appends the fallback cube last.
		void finalize(ShapeDefinition fallback);
		[[nodiscard]] const ShapeDefinition *find_shape(int32_t id) const noexcept;
		[[nodiscard]] const ShapeDefinition &fallback_shape() const noexcept { return shapes.back(); }
		[[nodiscard]] bool has_shape(int32_t id) const noexcept { return find_shape(id) != nullptr; }
		[[nodiscard]] bool is_full_cube(int32_t id) const noexcept;
	};

	using MeshSpecPtr = std::shared_ptr<const MeshSpec>;

	// Sequential triangle list (three vertices per triangle, no index buffer).
	struct MeshArrays
	{
		// Opaque surface (default) and translucent surface (glass/water/...).
		std::vector<MeshVertex> vertices;
		std::vector<MeshVertex> translucent_vertices;

		[[nodiscard]] int triangle_count() const noexcept
		{
			return static_cast<int>(vertices.size() / 3);
		}
		[[nodiscard]] int translucent_triangle_count() const noexcept
		{
			return static_cast<int>(translucent_vertices.size() / 3);
		}
		[[nodiscard]] int total_triangle_count() const noexcept
		{
			return triangle_count() + translucent_triangle_count();
		}
		[[nodiscard]] bool empty() const noexcept
		{
			return vertices.empty() && translucent_vertices.empty();
		}
	};

	[[nodiscard]] MeshArrays build_convex_polygons_mesh(const std::vector<std::vector<Vector3>> &polygons);

	[[nodiscard]] bool point_in_convex_polygon(const std::vector<Vector3> &polygon, const Vector3 &point, float epsilon = 1.0e-4f);
	[[nodiscard]] Vector3 polygon_normal(const std::vector<Vector3> &polygon);

	[[nodiscard]] std::uint64_t volume_hash(const Volume &volume);
	[[nodiscard]] std::string hex_hash(std::uint64_t value);
}
