#include "voxel_mesh.hpp"

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <limits>

namespace vx
{
	namespace
	{
			struct DirectionInfo
			{
				int dx;
				int dy;
				int dz;
				Vector3 normal;
				Vector3 corners[4];
			};

			const DirectionInfo Directions[6] = {
				// +X : v0=(1,0,1), v1=(1,0,0), v2=(1,1,0), v3=(1,1,1)
				{1, 0, 0, {1, 0, 0}, {{1, 0, 1}, {1, 0, 0}, {1, 1, 0}, {1, 1, 1}}},
				// -X : v0=(0,0,0), v1=(0,0,1), v2=(0,1,1), v3=(0,1,0)
				{-1, 0, 0, {-1, 0, 0}, {{0, 0, 0}, {0, 0, 1}, {0, 1, 1}, {0, 1, 0}}},
				// +Y : v0=(0,1,1), v1=(1,1,1), v2=(1,1,0), v3=(0,1,0)
				{0, 1, 0, {0, 1, 0}, {{0, 1, 1}, {1, 1, 1}, {1, 1, 0}, {0, 1, 0}}},
				// -Y : v0=(0,0,0), v1=(1,0,0), v2=(1,0,1), v3=(0,0,1)
				{0, -1, 0, {0, -1, 0}, {{0, 0, 0}, {1, 0, 0}, {1, 0, 1}, {0, 0, 1}}},
				// +Z : v0=(0,0,1), v1=(1,0,1), v2=(1,1,1), v3=(0,1,1)
				{0, 0, 1, {0, 0, 1}, {{0, 0, 1}, {1, 0, 1}, {1, 1, 1}, {0, 1, 1}}},
				// -Z : v0=(1,0,0), v1=(0,0,0), v2=(0,1,0), v3=(1,1,0)
				{0, 0, -1, {0, 0, -1}, {{1, 0, 0}, {0, 0, 0}, {0, 1, 0}, {1, 1, 0}}},
			};

			const Vector2 QuadUvs[4] = {{0, 1}, {1, 1}, {1, 0}, {0, 0}};
		}

	Vector3 polygon_normal(const std::vector<Vector3> &polygon)
	{
		if (polygon.size() < 3)
		{
			return {0, 1, 0};
		}
		Vector3 normal{};
		const std::size_t count = polygon.size();
		for (std::size_t i = 0; i < count; ++i)
		{
			const Vector3 &a = polygon[i];
			const Vector3 &b = polygon[(i + 1) % count];
			normal.x += (a.y - b.y) * (a.z + b.z);
			normal.y += (a.z - b.z) * (a.x + b.x);
			normal.z += (a.x - b.x) * (a.y + b.y);
		}
		const float length = normal.length();
		if (length <= 1.0e-9f)
		{
			return {0, 1, 0};
		}
		return normal / length;
	}

	bool point_in_convex_polygon(const std::vector<Vector3> &polygon, const Vector3 &point, float epsilon)
	{
		if (polygon.size() < 3)
		{
			return false;
		}
		const Vector3 normal = polygon_normal(polygon);
		const std::size_t count = polygon.size();
		for (std::size_t i = 0; i < count; ++i)
		{
			const Vector3 &a = polygon[i];
			const Vector3 &b = polygon[(i + 1) % count];
			const Vector3 cross = (b - a).cross(point - a);
			if (cross.dot(normal) < -epsilon)
			{
				return false;
			}
		}
		return true;
	}

	MeshArrays build_volume_mesh(const Volume &volume, const MeshSpec &spec, bool cutaway)
	{
		MeshArrays arrays;
		const auto is_visible_solid = [&](int x, int y, int z) -> bool {
			if (!volume.in_bounds(x, y, z))
			{
				return false;
			}
			if (cutaway && y == volume.size.y - 1)
			{
				return false;
			}
			return volume.at(x, y, z) != 0;
		};
		const auto is_full_cube_neighbor = [&](int x, int y, int z) -> bool {
			if (!is_visible_solid(x, y, z))
			{
				return false;
			}
			return spec.is_full_cube(volume.at(x, y, z));
		};
		const int cols = std::max(1, spec.atlas_grid.x);
		const int rows = std::max(1, spec.atlas_grid.y);
		for (int z = 0; z < volume.size.z; ++z)
		{
			for (int y = 0; y < volume.size.y; ++y)
			{
				for (int x = 0; x < volume.size.x; ++x)
				{
					const int32_t id = volume.at(x, y, z);
					if (id == 0)
					{
						continue;
					}
					if (cutaway && y == volume.size.y - 1)
					{
						continue;
					}
					const auto customIt = spec.custom_shapes.find(id);
					if (customIt != spec.custom_shapes.end())
					{
						// Shape-based voxel: emit its actual convex polygons (outer and inner
						// shells). Boundary polygons are culled only when the adjacent cell is
						// a full cube that completely covers that side.
						const Vector3 cell_origin{static_cast<float>(x), static_cast<float>(y), static_cast<float>(z)};
						const std::size_t oriented_index = static_cast<std::size_t>(volume.orientation_at(x, y, z) & 7u);
						for (const ShapeFace &face : customIt->second[oriented_index].faces)
						{
							if (face.positions.size() < 3)
							{
								continue;
							}
							if (face.on_boundary)
							{
								Vector3i offset{0, 0, 0};
								if (face.boundary_axis == 0)
								{
									offset.x = face.boundary_sign;
								}
								else if (face.boundary_axis == 1)
								{
									offset.y = face.boundary_sign;
								}
								else
								{
									offset.z = face.boundary_sign;
								}
								if (is_full_cube_neighbor(x + offset.x, y + offset.y, z + offset.z))
								{
									continue;
								}
							}
							const int sprite = std::max(0, face.sprite);
							const int col = sprite % cols;
							const int row = std::clamp(sprite / cols, 0, rows - 1);
							const int32_t base = static_cast<int32_t>(arrays.vertices.size());
							for (std::size_t i = 0; i < face.positions.size(); ++i)
							{
								const Vector3 &local = face.positions[i];
								arrays.vertices.push_back(cell_origin + local);
								arrays.normals.push_back(face.normal);
								if (spec.use_atlas)
								{
									const Vector2 &uv = face.uvs.size() == face.positions.size() ? face.uvs[i] : Vector2(0, 0);
									arrays.uvs.push_back({
										(static_cast<float>(col) + uv.x) / static_cast<float>(cols),
										(static_cast<float>(row) + uv.y) / static_cast<float>(rows)});
									arrays.colors.push_back(Color(1, 1, 1, 1));
								}
								else
								{
									arrays.uvs.push_back({0, 0});
									arrays.colors.push_back(face.color);
								}
							}
							for (std::size_t i = 1; i + 1 < face.positions.size(); ++i)
							{
								// Clockwise winding for Godot front faces.
								arrays.indices.push_back(base);
								arrays.indices.push_back(base + static_cast<int32_t>(i + 1));
								arrays.indices.push_back(base + static_cast<int32_t>(i));
							}
						}
						continue;
					}
					const auto styleIt = spec.styles.find(id);
					VoxelStyle style{};
					if (styleIt != spec.styles.end())
					{
						style = styleIt->second;
					}
					else
					{
						for (auto &face : style.faces)
						{
							face.sprite = 0;
							face.color = Color(0.78f, 0.82f, 0.9f, 1.0f);
						}
					}
					for (int dir = 0; dir < 6; ++dir)
					{
						const DirectionInfo &info = Directions[dir];
						if (is_full_cube_neighbor(x + info.dx, y + info.dy, z + info.dz))
						{
							continue;
						}
						const DirectionStyle &ds = style.faces[static_cast<std::size_t>(dir)];
						const int sprite = std::max(0, ds.sprite);
						const int col = sprite % cols;
						const int row = std::clamp(sprite / cols, 0, rows - 1);
						const Vector3 origin{static_cast<float>(x), static_cast<float>(y), static_cast<float>(z)};
						const int32_t base = static_cast<int32_t>(arrays.vertices.size());
						for (int corner = 0; corner < 4; ++corner)
						{
							arrays.vertices.push_back(origin + info.corners[corner]);
							arrays.normals.push_back(info.normal);
							if (spec.use_atlas)
							{
								const float u = (static_cast<float>(col) + QuadUvs[corner].x) / static_cast<float>(cols);
								const float v = (static_cast<float>(row) + QuadUvs[corner].y) / static_cast<float>(rows);
								arrays.uvs.push_back({u, v});
								arrays.colors.push_back(Color(1, 1, 1, 1));
							}
							else
							{
								arrays.uvs.push_back({0, 0});
								arrays.colors.push_back(ds.color);
							}
						}
						// Godot treats clockwise winding as front-facing, so emit
						// (0, 2, 1) and (0, 3, 2) for an outward-facing quad.
						arrays.indices.push_back(base + 0);
						arrays.indices.push_back(base + 2);
						arrays.indices.push_back(base + 1);
						arrays.indices.push_back(base + 0);
						arrays.indices.push_back(base + 3);
						arrays.indices.push_back(base + 2);
					}
				}
			}
		}
		return arrays;
	}

	MeshArrays build_convex_polygons_mesh(const std::vector<std::vector<Vector3>> &polygons)
	{
		MeshArrays arrays;
		for (const auto &polygon : polygons)
		{
			if (polygon.size() < 3)
			{
				continue;
			}
			const Vector3 normal = polygon_normal(polygon);
			const int32_t base = static_cast<int32_t>(arrays.vertices.size());
			for (const Vector3 &point : polygon)
			{
				arrays.vertices.push_back(point);
				arrays.normals.push_back(normal);
				arrays.colors.push_back(Color(1, 1, 1, 1));
			}
			for (std::size_t i = 1; i + 1 < polygon.size(); ++i)
			{
				// Clockwise winding (Godot front faces).
				arrays.indices.push_back(base);
				arrays.indices.push_back(base + static_cast<int32_t>(i + 1));
				arrays.indices.push_back(base + static_cast<int32_t>(i));
			}
		}
		return arrays;
	}

	std::uint64_t volume_hash(const Volume &volume)
	{
		std::uint64_t hash = 1469598103934665603ull;
		const auto mix = [&hash](std::uint64_t value) {
			for (int byte = 0; byte < 8; ++byte)
			{
				hash ^= (value >> (byte * 8)) & 0xffu;
				hash *= 1099511628211ull;
			}
		};
		mix(static_cast<std::uint64_t>(static_cast<std::uint32_t>(volume.size.x)));
		mix(static_cast<std::uint64_t>(static_cast<std::uint32_t>(volume.size.y)));
		mix(static_cast<std::uint64_t>(static_cast<std::uint32_t>(volume.size.z)));
		for (std::size_t i = 0; i < volume.ids.size(); ++i)
		{
			const std::uint64_t orientation = i < volume.orientations.size() ? static_cast<std::uint64_t>(volume.orientations[i] & 7u) : 0u;
			mix(static_cast<std::uint64_t>(static_cast<std::uint32_t>(volume.ids[i])) | (orientation << 32));
		}
		return hash;
	}

	std::string hex_hash(std::uint64_t value)
	{
		char buffer[32]{};
		std::snprintf(buffer, sizeof(buffer), "%016llx", static_cast<unsigned long long>(value));
		return std::string(buffer);
	}
}
