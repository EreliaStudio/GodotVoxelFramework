#pragma once

#include <array>
#include <cstdint>
#include <map>
#include <string>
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

	// Direction order: +X, -X, +Y, -Y, +Z, -Z
	inline constexpr int DirPx = 0;
	inline constexpr int DirNx = 1;
	inline constexpr int DirPy = 2;
	inline constexpr int DirNy = 3;
	inline constexpr int DirPz = 4;
	inline constexpr int DirNz = 5;

	struct DirectionStyle
	{
		int sprite = 0;
		Color color{0.7f, 0.76f, 0.86f, 1.0f};
	};

	struct VoxelStyle
	{
		std::array<DirectionStyle, 6> faces{};
	};

	struct ShapeFace
	{
		std::vector<Vector3> positions;
		std::vector<Vector2> uvs;
		Vector3 normal{0, 1, 0};
		int sprite = 0;
		Color color{0.72f, 0.78f, 0.88f, 1.0f};
		bool on_boundary = false;
		int boundary_axis = -1;
		int boundary_sign = 0;
	};

	struct ShapeMeshSpec
	{
		std::vector<ShapeFace> faces;
		std::vector<Vector3> polygon_normals;
		bool has_inner_shells = false;
	};

	struct MeshSpec
	{
		std::map<int32_t, VoxelStyle> styles;
		// Custom shapes store eight oriented variants indexed by (vertical_flip * 4 + horizontal_turns).
		std::map<int32_t, std::array<ShapeMeshSpec, 8>> custom_shapes;
		Vector2i atlas_grid{4, 4};
		bool use_atlas = false;

		[[nodiscard]] bool is_full_cube(int32_t id) const noexcept
		{
			return custom_shapes.find(id) == custom_shapes.end();
		}
	};

	struct MeshArrays
	{
		std::vector<Vector3> vertices;
		std::vector<Vector3> normals;
		std::vector<Vector2> uvs;
		std::vector<Color> colors;
		std::vector<int32_t> indices;

		[[nodiscard]] int triangle_count() const noexcept
		{
			return static_cast<int>(indices.size() / 3);
		}
	};

	[[nodiscard]] MeshArrays build_volume_mesh(const Volume &volume, const MeshSpec &spec, bool cutaway = false);
	[[nodiscard]] MeshArrays build_convex_polygons_mesh(const std::vector<std::vector<Vector3>> &polygons);

	[[nodiscard]] bool point_in_convex_polygon(const std::vector<Vector3> &polygon, const Vector3 &point, float epsilon = 1.0e-4f);
	[[nodiscard]] Vector3 polygon_normal(const std::vector<Vector3> &polygon);

	[[nodiscard]] std::uint64_t volume_hash(const Volume &volume);
	[[nodiscard]] std::string hex_hash(std::uint64_t value);
}
