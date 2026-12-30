#include "voxel_content.hpp"

#include <algorithm>
#include <array>
#include <chrono>
#include <cmath>
#include <limits>
#include <memory>
#include <string>

#include <godot_cpp/classes/base_material3d.hpp>
#include <godot_cpp/classes/material.hpp>
#include <godot_cpp/classes/mesh.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/utility_functions.hpp>

#include "voxel_mesher.hpp"

namespace vx
{
	namespace
	{
		Vector3 orient_rotate_y(Vector3 value, int turns, bool position)
		{
			for (int i = 0; i < turns; ++i)
			{
				const float x = value.x;
				value.x = value.z;
				value.z = position ? 1.0f - x : -x;
			}
			return value;
		}

		// Matches Sparkle's voxel shape orientation: turns around Y (0..3, clockwise)
		// followed by an optional vertical flip (y -> 1 - y), UVs preserved.
		std::vector<CsgPolygon> orient_shape_polygons(const std::vector<CsgPolygon> &polygons, int turns, bool flipped)
		{
			turns = ((turns % 4) + 4) % 4;
			std::vector<CsgPolygon> result;
			result.reserve(polygons.size());
			for (const CsgPolygon &source : polygons)
			{
				CsgPolygon polygon = source;
				for (CsgVertex &vertex : polygon.vertices)
				{
					Vector3 p = orient_rotate_y(vertex.position, turns, true);
					if (flipped)
					{
						p.y = 1.0f - p.y;
					}
					vertex.position = p;
				}
				if (flipped)
				{
					std::reverse(polygon.vertices.begin(), polygon.vertices.end());
				}
				polygon.plane.normal = csg_polygon_normal(polygon.vertices);
				polygon.plane.w = polygon.vertices.empty() ? 0.0f : polygon.plane.normal.dot(polygon.vertices[0].position);
				result.push_back(std::move(polygon));
			}
			return result;
		}

		constexpr float kBoundaryTolerance = 1.0e-5f;

		// Sparkle's rule: a polygon is a boundary (outer) polygon when every vertex lies
		// on one of the six unit-cube planes. The face index follows the plane, not the
		// normal; occlusion filters facing normals separately.
		int boundary_direction_of(const std::vector<CsgVertex> &vertices)
		{
			static constexpr int positive_directions[3] = {DirPx, DirPy, DirPz};
			static constexpr int negative_directions[3] = {DirNx, DirNy, DirNz};
			for (int axis = 0; axis < 3; ++axis)
			{
				bool on_zero = true;
				bool on_one = true;
				for (const CsgVertex &vertex : vertices)
				{
					const float coordinate = axis == 0 ? vertex.position.x : (axis == 1 ? vertex.position.y : vertex.position.z);
					if (std::abs(coordinate) > kBoundaryTolerance)
					{
						on_zero = false;
					}
					if (std::abs(coordinate - 1.0f) > kBoundaryTolerance)
					{
						on_one = false;
					}
				}
				if (on_zero)
				{
					return negative_directions[axis];
				}
				if (on_one)
				{
					return positive_directions[axis];
				}
			}
			return -1;
		}

		struct BakedVertexColors
		{
			Vector2 uv{};
			Color color{1.0f, 1.0f, 1.0f, 1.0f};
		};

		BakedVertexColors bake_vertex_uv(const Vector2 &local_uv, int sprite, const MeshSpec &spec, const Color &fallback)
		{
			BakedVertexColors result;
			if (spec.use_atlas)
			{
				const int cols = std::max(1, spec.atlas_grid.x);
				const int rows = std::max(1, spec.atlas_grid.y);
				const int clamped = std::max(0, sprite);
				const int col = clamped % cols;
				const int row = std::clamp(clamped / cols, 0, rows - 1);
				result.uv = {
					(static_cast<float>(col) + local_uv.x) / static_cast<float>(cols),
					(static_cast<float>(row) + local_uv.y) / static_cast<float>(rows)};
				result.color = Color(1, 1, 1, 1);
			}
			else
			{
				result.uv = {0, 0};
				result.color = fallback;
			}
			return result;
		}

		OrientedShape make_cube_oriented_shape(const VoxelStyle &style, const MeshSpec &spec)
		{
			OrientedShape shape;
			shape.is_full_cube = true;
			for (int direction = 0; direction < kDirectionCount; ++direction)
			{
				const DirectionInfo &info = direction_info(direction);
				const DirectionStyle &direction_style = style.faces[static_cast<std::size_t>(direction)];
				ShapePolygon polygon;
				polygon.normal = info.normal;
				polygon.boundary = direction;
				polygon.vertices.reserve(4);
				for (int corner = 0; corner < 4; ++corner)
				{
					MeshVertex vertex;
					vertex.position = info.corners[static_cast<std::size_t>(corner)];
					vertex.normal = info.normal;
					const BakedVertexColors baked = bake_vertex_uv(
						quad_uvs()[static_cast<std::size_t>(corner)],
						direction_style.sprite,
						spec,
						direction_style.color);
					vertex.uv = baked.uv;
					vertex.color = baked.color;
					polygon.vertices.push_back(vertex);
				}
				shape.outer[static_cast<std::size_t>(direction)].push_back(std::move(polygon));
				shape.has_outer[static_cast<std::size_t>(direction)] = true;
			}
			return shape;
		}

		ShapeDefinition make_fallback_cube_shape(const MeshSpec &spec)
		{
			VoxelStyle style{};
			for (DirectionStyle &face : style.faces)
			{
				face.sprite = 0;
				face.color = Color(0.78f, 0.82f, 0.9f, 1.0f);
			}
			ShapeDefinition fallback;
			fallback.id = 0;
			const OrientedShape cube = make_cube_oriented_shape(style, spec);
			fallback.orientations.fill(cube);
			return fallback;
		}

		bool parse_volume_dict(const godot::Dictionary &data, Volume &volume)
		{
			if (!data.has("size") || !data.has("ids"))
			{
				return false;
			}
			const Vector3i size = data["size"];
			if (size.x < 0 || size.y < 0 || size.z < 0)
			{
				return false;
			}
			const std::size_t count = static_cast<std::size_t>(size.x) * static_cast<std::size_t>(size.y) * static_cast<std::size_t>(size.z);
			volume.allocate(size);
			const godot::Variant ids_value = data["ids"];
			if (ids_value.get_type() == godot::Variant::PACKED_INT32_ARRAY)
			{
				const godot::PackedInt32Array ids = ids_value;
				if (static_cast<std::size_t>(ids.size()) != count)
				{
					return false;
				}
				for (std::size_t i = 0; i < count; ++i)
				{
					volume.ids[i] = ids[static_cast<int64_t>(i)];
				}
			}
			else if (ids_value.get_type() == godot::Variant::ARRAY)
			{
				const godot::Array ids = ids_value;
				if (static_cast<std::size_t>(ids.size()) != count)
				{
					return false;
				}
				for (std::size_t i = 0; i < count; ++i)
				{
					volume.ids[i] = static_cast<int32_t>(static_cast<int64_t>(ids[static_cast<int64_t>(i)]));
				}
			}
			else
			{
				return false;
			}
			if (data.has("orientations"))
			{
				const godot::Variant orientations_value = data["orientations"];
				if (orientations_value.get_type() == godot::Variant::PACKED_BYTE_ARRAY)
				{
					const godot::PackedByteArray orientations = orientations_value;
					if (static_cast<std::size_t>(orientations.size()) == count)
					{
						for (std::size_t i = 0; i < count; ++i)
						{
							volume.orientations[i] = static_cast<std::uint8_t>(orientations[static_cast<int64_t>(i)] & 7u);
						}
					}
				}
				else if (orientations_value.get_type() == godot::Variant::PACKED_INT32_ARRAY)
				{
					const godot::PackedInt32Array orientations = orientations_value;
					if (static_cast<std::size_t>(orientations.size()) == count)
					{
						for (std::size_t i = 0; i < count; ++i)
						{
							volume.orientations[i] = static_cast<std::uint8_t>(orientations[static_cast<int64_t>(i)] & 7);
						}
					}
				}
				else if (orientations_value.get_type() == godot::Variant::ARRAY)
				{
					const godot::Array orientations = orientations_value;
					if (static_cast<std::size_t>(orientations.size()) == count)
					{
						for (std::size_t i = 0; i < count; ++i)
						{
							volume.orientations[i] = static_cast<std::uint8_t>(static_cast<int64_t>(orientations[static_cast<int64_t>(i)]) & 7);
						}
					}
				}
			}
			return true;
		}
	}

	namespace
	{
		godot::PackedVector3Array to_packed(const std::vector<Vector3> &values)
		{
			godot::PackedVector3Array result;
			result.resize(static_cast<int64_t>(values.size()));
			for (std::size_t i = 0; i < values.size(); ++i)
			{
				result[static_cast<int64_t>(i)] = values[i];
			}
			return result;
		}

		godot::PackedVector2Array to_packed2(const std::vector<Vector2> &values)
		{
			godot::PackedVector2Array result;
			result.resize(static_cast<int64_t>(values.size()));
			for (std::size_t i = 0; i < values.size(); ++i)
			{
				result[static_cast<int64_t>(i)] = values[i];
			}
			return result;
		}

		godot::PackedInt32Array to_packed_i32(const std::vector<int32_t> &values)
		{
			godot::PackedInt32Array result;
			result.resize(static_cast<int64_t>(values.size()));
			for (std::size_t i = 0; i < values.size(); ++i)
			{
				result[static_cast<int64_t>(i)] = values[i];
			}
			return result;
		}

		std::vector<Vector3> from_packed(const godot::PackedVector3Array &values)
		{
			std::vector<Vector3> result;
			result.reserve(static_cast<std::size_t>(values.size()));
			for (int64_t i = 0; i < values.size(); ++i)
			{
				result.push_back(values[i]);
			}
			return result;
		}


		godot::Dictionary make_polygon_dict(const godot::String &slot, const std::vector<Vector3> &positions, const std::vector<Vector2> &uvs)
		{
			godot::Dictionary dict;
			dict["slot"] = slot;
			dict["positions"] = to_packed(positions);
			dict["uvs"] = to_packed2(uvs);
			return dict;
		}

		bool extract_positions(const godot::Variant &entry, std::vector<Vector3> &positions)
		{
			if (entry.get_type() != godot::Variant::DICTIONARY)
			{
				return false;
			}
			const godot::Dictionary dict = entry;
			if (!dict.has("positions"))
			{
				return false;
			}
			const godot::Variant values = dict["positions"];
			if (values.get_type() == godot::Variant::PACKED_VECTOR3_ARRAY)
			{
				positions = from_packed(godot::PackedVector3Array(values));
				return true;
			}
			if (values.get_type() == godot::Variant::ARRAY)
			{
				const godot::Array array = values;
				positions.clear();
				for (int64_t i = 0; i < array.size(); ++i)
				{
					positions.push_back(Vector3(array[i]));
				}
				return true;
			}
			return false;
		}

		godot::String extract_slot(const godot::Variant &entry)
		{
			if (entry.get_type() != godot::Variant::DICTIONARY)
			{
				return {};
			}
			const godot::Dictionary dict = entry;
			if (!dict.has("slot"))
			{
				return {};
			}
			return godot::String(dict["slot"]);
		}

		bool extract_uvs(const godot::Variant &entry, std::vector<Vector2> &uvs)
		{
			if (entry.get_type() != godot::Variant::DICTIONARY)
			{
				return false;
			}
			const godot::Dictionary dict = entry;
			if (!dict.has("uvs"))
			{
				return false;
			}
			const godot::Variant values = dict["uvs"];
			if (values.get_type() == godot::Variant::PACKED_VECTOR2_ARRAY)
			{
				const godot::PackedVector2Array array = values;
				uvs.clear();
				for (int64_t i = 0; i < array.size(); ++i)
				{
					uvs.push_back(array[i]);
				}
				return true;
			}
			if (values.get_type() == godot::Variant::ARRAY)
			{
				const godot::Array array = values;
				uvs.clear();
				for (int64_t i = 0; i < array.size(); ++i)
				{
					uvs.push_back(Vector2(array[i]));
				}
				return true;
			}
			return false;
		}

		bool array_contains(const godot::PackedStringArray &array, const godot::String &value)
		{
			for (int64_t i = 0; i < array.size(); ++i)
			{
				if (array[i] == value)
				{
					return true;
				}
			}
			return false;
		}

	}

	// ==================================================================
	// VoxelShape
	// ==================================================================

	void VoxelShape::_bind_methods()
	{
		godot::ClassDB::bind_method(godot::D_METHOD("set_slots", "slots"), &VoxelShape::set_slots);
		godot::ClassDB::bind_method(godot::D_METHOD("get_slots"), &VoxelShape::get_slots);
		ADD_PROPERTY(godot::PropertyInfo(godot::Variant::PACKED_STRING_ARRAY, "slots"), "set_slots", "get_slots");

		godot::ClassDB::bind_method(godot::D_METHOD("set_polygons", "polygons"), &VoxelShape::set_polygons);
		godot::ClassDB::bind_method(godot::D_METHOD("get_polygons"), &VoxelShape::get_polygons);
		ADD_PROPERTY(godot::PropertyInfo(godot::Variant::ARRAY, "polygons"), "set_polygons", "get_polygons");

		godot::ClassDB::bind_method(godot::D_METHOD("clear"), &VoxelShape::clear);
		godot::ClassDB::bind_method(godot::D_METHOD("make_box", "size"), &VoxelShape::make_box, DEFVAL(1.0f));
		godot::ClassDB::bind_method(godot::D_METHOD("polygon_count"), &VoxelShape::polygon_count);
		godot::ClassDB::bind_method(godot::D_METHOD("get_polygon", "index"), &VoxelShape::get_polygon);
		godot::ClassDB::bind_method(godot::D_METHOD("get_shape_data"), &VoxelShape::get_shape_data);
		godot::ClassDB::bind_method(godot::D_METHOD("set_shape_data", "data"), &VoxelShape::set_shape_data);
		godot::ClassDB::bind_method(godot::D_METHOD("validate"), &VoxelShape::validate);
		godot::ClassDB::bind_method(godot::D_METHOD("build_preview_mesh"), &VoxelShape::build_preview_mesh);
		godot::ClassDB::bind_method(godot::D_METHOD("face_centroid", "index"), &VoxelShape::face_centroid);
		godot::ClassDB::bind_method(godot::D_METHOD("face_normal", "index"), &VoxelShape::face_normal);
		godot::ClassDB::bind_method(godot::D_METHOD("extrude_face", "index", "depth"), &VoxelShape::extrude_face);
		godot::ClassDB::bind_method(godot::D_METHOD("extrude_profile", "face_index", "profile", "depth"), &VoxelShape::extrude_profile);
		godot::ClassDB::bind_method(godot::D_METHOD("add_box", "minimum", "maximum"), &VoxelShape::add_box);
		godot::ClassDB::bind_method(godot::D_METHOD("subtract_box", "minimum", "maximum"), &VoxelShape::subtract_box);
		godot::ClassDB::bind_method(godot::D_METHOD("is_full_cube"), &VoxelShape::is_full_cube);
		godot::ClassDB::bind_method(godot::D_METHOD("point_inside", "point"), &VoxelShape::point_inside);
		godot::ClassDB::bind_method(godot::D_METHOD("get_shells"), &VoxelShape::get_shells);
		godot::ClassDB::bind_method(godot::D_METHOD("get_mesh_info"), &VoxelShape::get_mesh_info);
	}

	void VoxelShape::set_slots(const godot::PackedStringArray &slots)
	{
		_slots = slots;
		emit_changed();
	}

	godot::PackedStringArray VoxelShape::get_slots() const
	{
		return _slots;
	}

	void VoxelShape::set_polygons(const godot::Array &polygons)
	{
		_polygons = polygons;
		emit_changed();
	}

	godot::Array VoxelShape::get_polygons() const
	{
		return _polygons;
	}

	void VoxelShape::clear()
	{
		_slots.clear();
		_polygons.clear();
		emit_changed();
	}

	std::vector<CsgPolygon> VoxelShape::_csg_polygons() const
	{
		std::vector<CsgPolygon> result;
		result.reserve(static_cast<std::size_t>(_polygons.size()));
		for (int64_t i = 0; i < _polygons.size(); ++i)
		{
			std::vector<Vector3> positions;
			if (!extract_positions(_polygons[i], positions) || positions.size() < 3)
			{
				continue;
			}
			std::vector<Vector2> uvs;
			if (!extract_uvs(_polygons[i], uvs) || uvs.size() != positions.size())
			{
				uvs.assign(positions.size(), Vector2(0, 0));
			}
			CsgPolygon polygon;
			polygon.slot = std::string(extract_slot(_polygons[i]).utf8().get_data());
			polygon.vertices.reserve(positions.size());
			for (std::size_t k = 0; k < positions.size(); ++k)
			{
				polygon.vertices.push_back({positions[k], uvs[k]});
			}
			polygon.plane.normal = csg_polygon_normal(polygon.vertices);
			polygon.plane.w = polygon.plane.normal.dot(polygon.vertices[0].position);
			result.push_back(std::move(polygon));
		}
		return result;
	}

	void VoxelShape::_register_slots(const std::vector<CsgPolygon> &polygons)
	{
		for (const CsgPolygon &polygon : polygons)
		{
			const godot::String slot(polygon.slot.c_str());
			if (!array_contains(_slots, slot))
			{
				_slots.push_back(slot);
			}
		}
	}

	void VoxelShape::_set_csg_polygons(const std::vector<CsgPolygon> &polygons)
	{
		_polygons.clear();
		for (const CsgPolygon &polygon : polygons)
		{
			godot::Dictionary dict;
			dict["slot"] = godot::String(polygon.slot.c_str());
			godot::PackedVector3Array positions;
			godot::PackedVector2Array uvs;
			positions.resize(static_cast<int64_t>(polygon.vertices.size()));
			uvs.resize(static_cast<int64_t>(polygon.vertices.size()));
			for (std::size_t i = 0; i < polygon.vertices.size(); ++i)
			{
				positions[static_cast<int64_t>(i)] = polygon.vertices[i].position;
				uvs[static_cast<int64_t>(i)] = polygon.vertices[i].uv;
			}
			dict["positions"] = positions;
			dict["uvs"] = uvs;
			_polygons.push_back(dict);
		}
	}

	void VoxelShape::make_box(float size)
	{
		const float extent = std::max(0.05f, size);
		_slots = godot::PackedStringArray();
		_slots.push_back("bottom");
		_slots.push_back("side");
		_slots.push_back("top");
		_set_csg_polygons(csg_make_box({0.0f, 0.0f, 0.0f}, {extent, extent, extent}, "side", "top", "bottom"));
		emit_changed();
	}

	int VoxelShape::polygon_count() const
	{
		return static_cast<int>(_polygons.size());
	}

	std::vector<Vector3> VoxelShape::polygon_positions(int index) const
	{
		std::vector<Vector3> positions;
		if (index < 0 || index >= _polygons.size())
		{
			return positions;
		}
		extract_positions(_polygons[index], positions);
		return positions;
	}

	godot::String VoxelShape::polygon_slot(int index) const
	{
		if (index < 0 || index >= _polygons.size())
		{
			return {};
		}
		return extract_slot(_polygons[index]);
	}

	std::vector<CsgPolygon> VoxelShape::csg_polygons() const
	{
		return _csg_polygons();
	}

	godot::Dictionary VoxelShape::get_polygon(int index) const
	{
		if (index < 0 || index >= _polygons.size())
		{
			return {};
		}
		std::vector<Vector3> positions;
		std::vector<Vector2> uvs;
		if (!extract_positions(_polygons[index], positions))
		{
			return {};
		}
		extract_uvs(_polygons[index], uvs);
		if (uvs.size() != positions.size())
		{
			uvs.assign(positions.size(), Vector2(0, 0));
		}
		return make_polygon_dict(extract_slot(_polygons[index]), positions, uvs);
	}

	godot::Dictionary VoxelShape::get_shape_data() const
	{
		godot::Dictionary data;
		data["slots"] = _slots;
		data["polygons"] = _polygons.duplicate(true);
		return data;
	}

	void VoxelShape::set_shape_data(const godot::Dictionary &data)
	{
		if (data.has("slots"))
		{
			_slots = godot::PackedStringArray(data["slots"]);
		}
		if (data.has("polygons"))
		{
			const godot::Array incoming = data["polygons"];
			_polygons = incoming.duplicate(true);
		}
		emit_changed();
	}

	godot::Array VoxelShape::validate() const
	{
		godot::Array errors;
		if (_slots.is_empty())
		{
			errors.push_back(godot::String("La forme ne déclare aucun slot."));
		}
		if (_polygons.is_empty())
		{
			errors.push_back(godot::String("La forme ne contient aucune face."));
			return errors;
		}
		for (int64_t i = 0; i < _polygons.size(); ++i)
		{
			const godot::String prefix = "Face " + godot::String::num_int64(i + 1) + godot::String(" : ");
			std::vector<Vector3> positions;
			if (!extract_positions(_polygons[i], positions))
			{
				errors.push_back(prefix + godot::String("positions manquantes ou invalides."));
				continue;
			}
			if (positions.size() < 3 || positions.size() > 32)
			{
				errors.push_back(prefix + godot::String("il faut entre 3 et 32 sommets."));
				continue;
			}
			const godot::String slot = extract_slot(_polygons[i]);
			if (slot.is_empty() || !array_contains(_slots, slot))
			{
				errors.push_back(prefix + godot::String("slot inconnu (« ") + slot + godot::String(" »)."));
			}
			std::vector<Vector2> uvs;
			if (!extract_uvs(_polygons[i], uvs) || uvs.size() != positions.size())
			{
				errors.push_back(prefix + godot::String("le nombre d'UV doit correspondre au nombre de sommets."));
			}
			bool finite = true;
			for (const Vector3 &p : positions)
			{
				finite = finite && std::isfinite(p.x) && std::isfinite(p.y) && std::isfinite(p.z);
			}
			if (!finite)
			{
				errors.push_back(prefix + godot::String("sommets non finis."));
				continue;
			}
			const Vector3 normal = polygon_normal(positions);
			double area = 0.0;
			for (std::size_t k = 1; k + 1 < positions.size(); ++k)
			{
				area += static_cast<double>((positions[k] - positions[0]).cross(positions[k + 1] - positions[0]).length()) * 0.5;
			}
			if (area < 1.0e-7)
			{
				errors.push_back(prefix + godot::String("face dégénérée."));
				continue;
			}
			bool convex = true;
			bool coplanar = true;
			const std::size_t count = positions.size();
			for (std::size_t k = 0; k < count; ++k)
			{
				const Vector3 &a = positions[k];
				const Vector3 &b = positions[(k + 1) % count];
				const Vector3 &c = positions[(k + 2) % count];
				if ((b - a).cross(c - b).dot(normal) < -1.0e-5f)
				{
					convex = false;
				}
				if (std::abs((a - positions[0]).dot(normal)) > 2.0e-3f)
				{
					coplanar = false;
				}
			}
			if (!convex)
			{
				errors.push_back(prefix + godot::String("polygone non convexe."));
			}
			if (!coplanar)
			{
				errors.push_back(prefix + godot::String("sommets non coplanaires."));
			}
		}
		return errors;
	}

	godot::Ref<godot::ArrayMesh> VoxelShape::build_preview_mesh() const
	{
		godot::Ref<godot::ArrayMesh> mesh;
		mesh.instantiate();
		const std::vector<CsgPolygon> polygons = _csg_polygons();
		if (polygons.empty())
		{
			return mesh;
		}
		std::vector<Vector3> vertices;
		std::vector<Vector3> normals;
		std::vector<int32_t> indices;
		for (const CsgPolygon &polygon : polygons)
		{
			if (polygon.vertices.size() < 3)
			{
				continue;
			}
			const int32_t base = static_cast<int32_t>(vertices.size());
			for (const CsgVertex &vertex : polygon.vertices)
			{
				vertices.push_back(vertex.position);
				normals.push_back(polygon.plane.normal);
			}
			for (std::size_t i = 1; i + 1 < polygon.vertices.size(); ++i)
			{
				// Godot front faces use clockwise winding: reverse the fan triangle.
				indices.push_back(base);
				indices.push_back(base + static_cast<int32_t>(i + 1));
				indices.push_back(base + static_cast<int32_t>(i));
			}
		}
		if (vertices.empty())
		{
			return mesh;
		}
		godot::Array surface;
		surface.resize(godot::Mesh::ARRAY_MAX);
		surface[godot::Mesh::ARRAY_VERTEX] = to_packed(vertices);
		surface[godot::Mesh::ARRAY_NORMAL] = to_packed(normals);
		surface[godot::Mesh::ARRAY_INDEX] = to_packed_i32(indices);
		mesh->add_surface_from_arrays(godot::Mesh::PRIMITIVE_TRIANGLES, surface);
		mesh->surface_set_material(0, default_shape_material());
		return mesh;
	}

	godot::Vector3 VoxelShape::face_centroid(int index) const
	{
		const std::vector<Vector3> positions = polygon_positions(index);
		if (positions.empty())
		{
			return {};
		}
		Vector3 centroid{};
		for (const Vector3 &p : positions)
		{
			centroid += p;
		}
		return centroid / static_cast<float>(positions.size());
	}

	godot::Vector3 VoxelShape::face_normal(int index) const
	{
		const std::vector<Vector3> positions = polygon_positions(index);
		return polygon_normal(positions);
	}

	godot::String VoxelShape::extrude_face(int index, float depth)
	{
		if (index < 0 || index >= _polygons.size())
		{
			return godot::String("Face invalide.");
		}
		if (std::abs(depth) < 1.0e-4f)
		{
			return godot::String("Profondeur trop faible.");
		}
		const std::vector<CsgPolygon> current = _csg_polygons();
		const std::vector<Vector3> positions = polygon_positions(index);
		const Vector3 normal = face_normal(index);
		const std::string slot = std::string(polygon_slot(index).utf8().get_data());
		const std::vector<CsgPolygon> cutter = csg_make_prism(positions, normal, depth, slot);
		const std::vector<CsgPolygon> result = depth > 0.0f ? csg_union(current, cutter) : csg_subtract(current, cutter);
		if (result.empty())
		{
			return godot::String("L'opération supprimerait toute la matière de la forme.");
		}
		_register_slots(result);
		_set_csg_polygons(result);
		emit_changed();
		return {};
	}

	godot::String VoxelShape::extrude_profile(int face_index, const godot::PackedVector3Array &profile, float depth)
	{
		if (face_index < 0 || face_index >= _polygons.size())
		{
			return godot::String("Face invalide.");
		}
		const std::vector<Vector3> face_positions = polygon_positions(face_index);
		if (face_positions.size() < 3)
		{
			return godot::String("Face invalide.");
		}
		if (std::abs(depth) < 0.02f)
		{
			return godot::String("Profondeur trop faible (minimum 0.02).");
		}
		if (profile.size() < 3)
		{
			return godot::String("Un polygone exige au moins 3 points.");
		}
		if (profile.size() > 32)
		{
			return godot::String("Un polygone ne peut pas dépasser 32 points.");
		}
		const Vector3 normal = polygon_normal(face_positions);
		const Vector3 origin = face_positions[0];
		std::vector<Vector3> projected;
		projected.reserve(static_cast<std::size_t>(profile.size()));
		for (int64_t i = 0; i < profile.size(); ++i)
		{
			const Vector3 point = profile[i];
			if (!std::isfinite(point.x) || !std::isfinite(point.y) || !std::isfinite(point.z))
			{
				return godot::String("Point non fini.");
			}
			const Vector3 on_plane = point - normal * (point - origin).dot(normal);
			if (!point_in_convex_polygon(face_positions, on_plane, 2.0e-3f))
			{
				return godot::String("Le polygone doit rester dans la face sélectionnée.");
			}
			for (const Vector3 &existing : projected)
			{
				if ((existing - on_plane).length() < 2.0e-3f)
				{
					return godot::String("Le polygone contient des sommets en double.");
				}
			}
			projected.push_back(on_plane);
		}
		double signed_area = 0.0;
		for (std::size_t i = 0; i < projected.size(); ++i)
		{
			const Vector3 &a = projected[i];
			const Vector3 &b = projected[(i + 1) % projected.size()];
			signed_area += static_cast<double>((a - origin).cross(b - origin).dot(normal));
		}
		if (std::abs(signed_area) < 1.0e-7)
		{
			return godot::String("Le polygone est dégénéré.");
		}
		if (signed_area < 0.0)
		{
			std::reverse(projected.begin(), projected.end());
		}
		const std::size_t count = projected.size();
		for (std::size_t i = 0; i < count; ++i)
		{
			const Vector3 &a = projected[i];
			const Vector3 &b = projected[(i + 1) % count];
			const Vector3 &c = projected[(i + 2) % count];
			if ((b - a).cross(c - b).dot(normal) <= 1.0e-6f)
			{
				return godot::String("Le polygone doit être strictement convexe.");
			}
		}
		const std::string slot = std::string(polygon_slot(face_index).utf8().get_data());
		const std::vector<CsgPolygon> current = _csg_polygons();
		const std::vector<CsgPolygon> cutter = csg_make_prism(projected, normal, depth, slot);
		const std::vector<CsgPolygon> result = depth > 0.0f ? csg_union(current, cutter) : csg_subtract(current, cutter);
		if (result.empty())
		{
			return godot::String("L'opération supprimerait toute la matière de la forme.");
		}
		_register_slots(result);
		_set_csg_polygons(result);
		emit_changed();
		return {};
	}

	godot::String VoxelShape::add_box(const godot::Vector3 &minimum, const godot::Vector3 &maximum)
	{
		if (maximum.x - minimum.x <= 1.0e-4f || maximum.y - minimum.y <= 1.0e-4f || maximum.z - minimum.z <= 1.0e-4f)
		{
			return godot::String("Boîte invalide : les bornes maximales doivent dépasser les bornes minimales.");
		}
		const std::vector<CsgPolygon> current = _csg_polygons();
		const std::vector<CsgPolygon> box = csg_make_box(minimum, maximum, "side", "top", "bottom");
		const std::vector<CsgPolygon> result = csg_union(current, box);
		_register_slots(result);
		_set_csg_polygons(result);
		emit_changed();
		return {};
	}

	godot::String VoxelShape::subtract_box(const godot::Vector3 &minimum, const godot::Vector3 &maximum)
	{
		if (maximum.x - minimum.x <= 1.0e-4f || maximum.y - minimum.y <= 1.0e-4f || maximum.z - minimum.z <= 1.0e-4f)
		{
			return godot::String("Boîte invalide : les bornes maximales doivent dépasser les bornes minimales.");
		}
		const std::vector<CsgPolygon> current = _csg_polygons();
		if (current.empty())
		{
			return godot::String("La forme est vide.");
		}
		const std::vector<CsgPolygon> box = csg_make_box(minimum, maximum, "side", "top", "bottom");
		const std::vector<CsgPolygon> result = csg_subtract(current, box);
		if (result.empty())
		{
			return godot::String("La soustraction supprimerait toute la matière de la forme.");
		}
		_register_slots(result);
		_set_csg_polygons(result);
		emit_changed();
		return {};
	}

	bool VoxelShape::is_full_cube() const
	{
		return csg_is_full_unit_cube(_csg_polygons());
	}

	bool VoxelShape::point_inside(const godot::Vector3 &point) const
	{
		return csg_point_inside(_csg_polygons(), point);
	}

	godot::Array VoxelShape::get_shells() const
	{
		const CsgShapeAnalysis analysis = csg_analyze_shape(_csg_polygons());
		godot::Array shells;
		for (const CsgShell &shell : analysis.shells)
		{
			godot::Dictionary entry;
			entry["outer"] = shell.outer;
			entry["signed_volume"] = shell.signed_volume;
			entry["volume"] = std::abs(shell.signed_volume);
			entry["area"] = shell.area;
			entry["polygons"] = shell.polygon_count;
			shells.push_back(entry);
		}
		return shells;
	}

	godot::Dictionary VoxelShape::get_mesh_info() const
	{
		const std::vector<CsgPolygon> polygons = _csg_polygons();
		const CsgShapeAnalysis analysis = csg_analyze_shape(polygons);
		godot::Dictionary info;
		info["polygons"] = analysis.polygon_count;
		info["triangles"] = analysis.triangle_count;
		info["shells"] = static_cast<int>(analysis.shells.size());
		info["outer_shells"] = analysis.outer_shells;
		info["inner_shells"] = analysis.inner_shells;
		info["material_volume"] = analysis.material_volume;
		info["closed"] = analysis.closed;
		info["is_full_cube"] = csg_is_full_unit_cube(polygons);
		return info;
	}

	// ==================================================================
	// VoxelDefinition
	// ==================================================================

	void VoxelDefinition::_bind_methods()
	{
		godot::ClassDB::bind_method(godot::D_METHOD("set_registry_id", "id"), &VoxelDefinition::set_registry_id);
		godot::ClassDB::bind_method(godot::D_METHOD("get_registry_id"), &VoxelDefinition::get_registry_id);
		ADD_PROPERTY(godot::PropertyInfo(godot::Variant::INT, "registry_id"), "set_registry_id", "get_registry_id");

		godot::ClassDB::bind_method(godot::D_METHOD("set_display_name", "name"), &VoxelDefinition::set_display_name);
		godot::ClassDB::bind_method(godot::D_METHOD("get_display_name"), &VoxelDefinition::get_display_name);
		ADD_PROPERTY(godot::PropertyInfo(godot::Variant::STRING, "display_name"), "set_display_name", "get_display_name");

		godot::ClassDB::bind_method(godot::D_METHOD("set_shape", "shape"), &VoxelDefinition::set_shape);
		godot::ClassDB::bind_method(godot::D_METHOD("get_shape"), &VoxelDefinition::get_shape);
		ADD_PROPERTY(godot::PropertyInfo(godot::Variant::OBJECT, "shape", godot::PROPERTY_HINT_RESOURCE_TYPE, "VoxelShape"), "set_shape", "get_shape");

		godot::ClassDB::bind_method(godot::D_METHOD("set_slot_sprites", "sprites"), &VoxelDefinition::set_slot_sprites);
		godot::ClassDB::bind_method(godot::D_METHOD("get_slot_sprites"), &VoxelDefinition::get_slot_sprites);
		ADD_PROPERTY(godot::PropertyInfo(godot::Variant::DICTIONARY, "slot_sprites"), "set_slot_sprites", "get_slot_sprites");

		godot::ClassDB::bind_method(godot::D_METHOD("set_fallback_color", "color"), &VoxelDefinition::set_fallback_color);
		godot::ClassDB::bind_method(godot::D_METHOD("get_fallback_color"), &VoxelDefinition::get_fallback_color);
		ADD_PROPERTY(godot::PropertyInfo(godot::Variant::COLOR, "fallback_color"), "set_fallback_color", "get_fallback_color");
		godot::ClassDB::bind_method(godot::D_METHOD("set_translucent", "translucent"), &VoxelDefinition::set_translucent);
		godot::ClassDB::bind_method(godot::D_METHOD("get_translucent"), &VoxelDefinition::get_translucent);
		ADD_PROPERTY(godot::PropertyInfo(godot::Variant::BOOL, "translucent"), "set_translucent", "get_translucent");
	}

	void VoxelDefinition::set_registry_id(int id)
	{
		_registry_id = id;
		emit_changed();
	}

	int VoxelDefinition::get_registry_id() const
	{
		return _registry_id;
	}

	void VoxelDefinition::set_display_name(const godot::String &name)
	{
		_display_name = name;
		emit_changed();
	}

	godot::String VoxelDefinition::get_display_name() const
	{
		return _display_name;
	}

	void VoxelDefinition::set_shape(const godot::Ref<VoxelShape> &shape)
	{
		_shape = shape;
		emit_changed();
	}

	godot::Ref<VoxelShape> VoxelDefinition::get_shape() const
	{
		return _shape;
	}

	void VoxelDefinition::set_slot_sprites(const godot::Dictionary &sprites)
	{
		_slot_sprites = sprites;
		emit_changed();
	}

	godot::Dictionary VoxelDefinition::get_slot_sprites() const
	{
		return _slot_sprites;
	}

	void VoxelDefinition::set_fallback_color(const godot::Color &color)
	{
		_fallback_color = color;
		emit_changed();
	}

	godot::Color VoxelDefinition::get_fallback_color() const
	{
		return _fallback_color;
	}

	void VoxelDefinition::set_translucent(bool translucent)
	{
		_translucent = translucent;
		emit_changed();
	}

	bool VoxelDefinition::get_translucent() const
	{
		return _translucent;
	}

	// ==================================================================
	// VoxelRegistry
	// ==================================================================

	void VoxelRegistry::_bind_methods()
	{
		godot::ClassDB::bind_method(godot::D_METHOD("set_definitions", "definitions"), &VoxelRegistry::set_definitions);
		godot::ClassDB::bind_method(godot::D_METHOD("get_definitions"), &VoxelRegistry::get_definitions);
		ADD_PROPERTY(godot::PropertyInfo(godot::Variant::ARRAY, "definitions", godot::PROPERTY_HINT_ARRAY_TYPE, "VoxelDefinition"), "set_definitions", "get_definitions");

		godot::ClassDB::bind_method(godot::D_METHOD("set_atlas_texture", "texture"), &VoxelRegistry::set_atlas_texture);
		godot::ClassDB::bind_method(godot::D_METHOD("get_atlas_texture"), &VoxelRegistry::get_atlas_texture);
		ADD_PROPERTY(godot::PropertyInfo(godot::Variant::OBJECT, "atlas_texture", godot::PROPERTY_HINT_RESOURCE_TYPE, "Texture2D"), "set_atlas_texture", "get_atlas_texture");

		godot::ClassDB::bind_method(godot::D_METHOD("set_atlas_grid", "grid"), &VoxelRegistry::set_atlas_grid);
		godot::ClassDB::bind_method(godot::D_METHOD("get_atlas_grid"), &VoxelRegistry::get_atlas_grid);
		ADD_PROPERTY(godot::PropertyInfo(godot::Variant::VECTOR2I, "atlas_grid"), "set_atlas_grid", "get_atlas_grid");

		godot::ClassDB::bind_method(godot::D_METHOD("add_definition", "definition"), &VoxelRegistry::add_definition);
		godot::ClassDB::bind_method(godot::D_METHOD("get_definition", "registry_id"), &VoxelRegistry::get_definition);
		godot::ClassDB::bind_method(godot::D_METHOD("get_definition_ids"), &VoxelRegistry::get_definition_ids);
		godot::ClassDB::bind_method(godot::D_METHOD("validate"), &VoxelRegistry::validate);
		godot::ClassDB::bind_method(godot::D_METHOD("build_definition_mesh", "definition", "orientation"), &VoxelRegistry::build_definition_mesh, DEFVAL(0));
		godot::ClassDB::bind_method(godot::D_METHOD("debug_mesh_volume", "volume_data", "neighbour_volumes"), &VoxelRegistry::debug_mesh_volume, DEFVAL(godot::Dictionary()));
	}

	void VoxelRegistry::set_definitions(const godot::Array &definitions)
	{
		_definitions = definitions;
		emit_changed();
	}

	godot::Array VoxelRegistry::get_definitions() const
	{
		return _definitions;
	}

	void VoxelRegistry::set_atlas_texture(const godot::Ref<godot::Texture2D> &texture)
	{
		_atlas_texture = texture;
		emit_changed();
	}

	godot::Ref<godot::Texture2D> VoxelRegistry::get_atlas_texture() const
	{
		return _atlas_texture;
	}

	void VoxelRegistry::set_atlas_grid(const godot::Vector2i &grid)
	{
		_atlas_grid = grid;
		emit_changed();
	}

	godot::Vector2i VoxelRegistry::get_atlas_grid() const
	{
		return _atlas_grid;
	}

	void VoxelRegistry::add_definition(const godot::Ref<VoxelDefinition> &definition)
	{
		if (definition.is_valid())
		{
			_definitions.push_back(definition);
			emit_changed();
		}
	}

	godot::Ref<VoxelDefinition> VoxelRegistry::get_definition(int registry_id) const
	{
		for (int64_t i = 0; i < _definitions.size(); ++i)
		{
			const godot::Ref<VoxelDefinition> definition = _definitions[i];
			if (definition.is_valid() && definition->get_registry_id() == registry_id)
			{
				return definition;
			}
		}
		return {};
	}

	godot::PackedInt32Array VoxelRegistry::get_definition_ids() const
	{
		godot::PackedInt32Array ids;
		for (int64_t i = 0; i < _definitions.size(); ++i)
		{
			const godot::Ref<VoxelDefinition> definition = _definitions[i];
			if (definition.is_valid())
			{
				ids.push_back(definition->get_registry_id());
			}
		}
		return ids;
	}

	godot::Array VoxelRegistry::validate() const
	{
		godot::Array errors;
		std::vector<int> seen;
		for (int64_t i = 0; i < _definitions.size(); ++i)
		{
			const godot::Ref<VoxelDefinition> definition = _definitions[i];
			if (definition.is_null())
			{
				errors.push_back("Définition vide dans le registre.");
				continue;
			}
			const int id = definition->get_registry_id();
			if (id <= 0)
			{
				errors.push_back("Un voxel doit avoir un registry_id strictement positif.");
			}
			if (std::find(seen.begin(), seen.end(), id) != seen.end())
			{
				errors.push_back("registry_id dupliqué : " + godot::String::num_int64(id) + ".");
			}
			seen.push_back(id);
			const godot::Ref<VoxelShape> shape = definition->get_shape();
			if (shape.is_null())
			{
				errors.push_back("Le voxel " + godot::String::num_int64(id) + " n'a pas de forme.");
				continue;
			}
			const godot::Array shapeErrors = shape->validate();
			for (int64_t k = 0; k < shapeErrors.size(); ++k)
			{
				errors.push_back("Voxel " + godot::String::num_int64(id) + " : " + godot::String(shapeErrors[k]));
			}
		}
		if (_atlas_texture.is_valid() && (_atlas_grid.x <= 0 || _atlas_grid.y <= 0))
		{
			errors.push_back("La grille d'atlas doit être strictement positive.");
		}
		return errors;
	}

	MeshSpec VoxelRegistry::make_mesh_spec() const
	{
		MeshSpec spec;
		spec.atlas_grid = {std::max(1, _atlas_grid.x), std::max(1, _atlas_grid.y)};
		spec.use_atlas = _atlas_texture.is_valid();
		const Vector3 directions[6] = {{1, 0, 0}, {-1, 0, 0}, {0, 1, 0}, {0, -1, 0}, {0, 0, 1}, {0, 0, -1}};
		for (int64_t i = 0; i < _definitions.size(); ++i)
		{
			const godot::Ref<VoxelDefinition> definition = _definitions[i];
			if (definition.is_null())
			{
				continue;
			}
			VoxelStyle style{};
			const godot::Color fallback = definition->get_fallback_color();
			const godot::Dictionary sprites = definition->get_slot_sprites();
			const godot::Ref<VoxelShape> shape = definition->get_shape();
			for (int dir = 0; dir < 6; ++dir)
			{
				int sprite = 0;
				godot::String slot = "side";
				if (shape.is_valid())
				{
					const int count = shape->polygon_count();
					float best_dot = 0.9f;
					for (int polygon = 0; polygon < count; ++polygon)
					{
						const float dot = shape->face_normal(polygon).dot(directions[dir]);
						if (dot > best_dot)
						{
							best_dot = dot;
							slot = shape->polygon_slot(polygon);
						}
					}
				}
				if (sprites.has(slot))
				{
					sprite = static_cast<int>(sprites[slot]);
				}
				style.faces[static_cast<std::size_t>(dir)].sprite = sprite;
				style.faces[static_cast<std::size_t>(dir)].color = fallback;
			}

			ShapeDefinition definition_spec;
			definition_spec.id = definition->get_registry_id();
			definition_spec.translucent = definition->get_translucent();
			if (shape.is_valid() && !shape->is_full_cube())
			{
				const std::vector<CsgPolygon> base = shape->csg_polygons();
				for (int orientation = 0; orientation < 8; ++orientation)
				{
					const std::vector<CsgPolygon> oriented = orient_shape_polygons(base, orientation & 3, (orientation & 4) != 0);
					OrientedShape oriented_shape;
					for (const CsgPolygon &polygon : oriented)
					{
						if (polygon.vertices.size() < 3)
						{
							continue;
						}
						ShapePolygon baked_polygon;
						baked_polygon.normal = polygon.plane.normal;
						baked_polygon.boundary = boundary_direction_of(polygon.vertices);
						const godot::String slot(polygon.slot.c_str());
						const int sprite = sprites.has(slot) ? static_cast<int>(sprites[slot]) : 0;
						baked_polygon.vertices.reserve(polygon.vertices.size());
						for (const CsgVertex &vertex : polygon.vertices)
						{
							MeshVertex baked_vertex;
							baked_vertex.position = vertex.position;
							baked_vertex.normal = polygon.plane.normal;
							const BakedVertexColors colors = bake_vertex_uv(vertex.uv, sprite, spec, fallback);
							baked_vertex.uv = colors.uv;
							baked_vertex.color = colors.color;
							baked_polygon.vertices.push_back(baked_vertex);
						}
						if (baked_polygon.boundary >= 0)
						{
							oriented_shape.has_outer[static_cast<std::size_t>(baked_polygon.boundary)] = true;
							oriented_shape.outer[static_cast<std::size_t>(baked_polygon.boundary)].push_back(std::move(baked_polygon));
						}
						else
						{
							oriented_shape.inner.push_back(std::move(baked_polygon));
						}
					}
					oriented_shape.has_inner = !oriented_shape.inner.empty();
					oriented_shape.is_full_cube = false;
					definition_spec.orientations[static_cast<std::size_t>(orientation)] = std::move(oriented_shape);
				}
			}
			else
			{
				const OrientedShape cube = make_cube_oriented_shape(style, spec);
				definition_spec.orientations.fill(cube);
			}
			spec.shapes.push_back(std::move(definition_spec));
		}
		spec.finalize(make_fallback_cube_shape(spec));
		return spec;
	}

	godot::Ref<godot::StandardMaterial3D> VoxelRegistry::make_material(bool translucent) const
	{
		godot::Ref<godot::StandardMaterial3D> material;
		material.instantiate();
		material->set_roughness(0.95f);
		material->set_metallic(0.0f);
		if (_atlas_texture.is_valid())
		{
			material->set_texture(godot::BaseMaterial3D::TEXTURE_ALBEDO, _atlas_texture);
			material->set_texture_filter(godot::BaseMaterial3D::TEXTURE_FILTER_NEAREST);
			material->set_flag(godot::BaseMaterial3D::FLAG_ALBEDO_FROM_VERTEX_COLOR, false);
		}
		else
		{
			material->set_flag(godot::BaseMaterial3D::FLAG_ALBEDO_FROM_VERTEX_COLOR, true);
		}
		if (translucent)
		{
			material->set_transparency(godot::BaseMaterial3D::TRANSPARENCY_ALPHA);
			material->set_cull_mode(godot::BaseMaterial3D::CULL_DISABLED);
		}
		return material;
	}

	godot::Dictionary VoxelRegistry::debug_mesh_volume(const godot::Dictionary &volume_data, const godot::Dictionary &neighbour_volumes) const
	{
		godot::Dictionary result;
		Volume volume;
		if (!parse_volume_dict(volume_data, volume))
		{
			return result;
		}
		auto spec = std::make_shared<MeshSpec>(make_mesh_spec());
		Mesher mesher(spec);
		NeighbourVolumes neighbours;
		std::array<std::shared_ptr<Volume>, kDirectionCount> storage;
		static constexpr const char *keys[kDirectionCount] = {"px", "nx", "py", "ny", "pz", "nz"};
		for (int direction = 0; direction < kDirectionCount; ++direction)
		{
			if (!neighbour_volumes.has(keys[direction]))
			{
				continue;
			}
			const godot::Variant value = neighbour_volumes[keys[direction]];
			if (value.get_type() != godot::Variant::DICTIONARY)
			{
				continue;
			}
			auto neighbour = std::make_shared<Volume>();
			if (parse_volume_dict(godot::Dictionary(value), *neighbour))
			{
				storage[static_cast<std::size_t>(direction)] = neighbour;
				neighbours.volumes[static_cast<std::size_t>(direction)] = std::move(neighbour);
			}
		}
		MeshStats stats;
		const MeshArrays arrays = mesher.build(volume, neighbours, false, &stats);
		const int64_t count = static_cast<int64_t>(arrays.vertices.size());
		godot::PackedVector3Array vertices;
		godot::PackedVector3Array normals;
		godot::PackedVector2Array uvs;
		godot::PackedColorArray colors;
		vertices.resize(count);
		normals.resize(count);
		uvs.resize(count);
		colors.resize(count);
		for (int64_t i = 0; i < count; ++i)
		{
			const MeshVertex &vertex = arrays.vertices[static_cast<std::size_t>(i)];
			vertices[i] = vertex.position;
			normals[i] = vertex.normal;
			uvs[i] = vertex.uv;
			colors[i] = vertex.color;
		}
		result["vertices"] = vertices;
		result["normals"] = normals;
		result["uvs"] = uvs;
		result["colors"] = colors;
		result["triangles"] = arrays.triangle_count();
		const int64_t tcount = static_cast<int64_t>(arrays.translucent_vertices.size());
		godot::PackedVector3Array tvertices;
		godot::PackedVector3Array tnormals;
		godot::PackedVector2Array tuvs;
		godot::PackedColorArray tcolors;
		tvertices.resize(tcount);
		tnormals.resize(tcount);
		tuvs.resize(tcount);
		tcolors.resize(tcount);
		for (int64_t i = 0; i < tcount; ++i)
		{
			const MeshVertex &vertex = arrays.translucent_vertices[static_cast<std::size_t>(i)];
			tvertices[i] = vertex.position;
			tnormals[i] = vertex.normal;
			tuvs[i] = vertex.uv;
			tcolors[i] = vertex.color;
		}
		result["translucent_vertices"] = tvertices;
		result["translucent_normals"] = tnormals;
		result["translucent_uvs"] = tuvs;
		result["translucent_colors"] = tcolors;
		result["translucent_triangles"] = arrays.translucent_triangle_count();
		result["stats"] = mesh_stats_to_dict(stats);
		return result;
	}

	godot::Ref<godot::ConcavePolygonShape3D> collision_from_arrays(const MeshArrays &arrays)
	{
		godot::Ref<godot::ConcavePolygonShape3D> shape;
		shape.instantiate();
		godot::PackedVector3Array faces;
		const int64_t opaque_count = static_cast<int64_t>(arrays.vertices.size());
		const int64_t translucent_count = static_cast<int64_t>(arrays.translucent_vertices.size());
		const int64_t count = opaque_count + translucent_count;
		faces.resize(count);
		for (int64_t i = 0; i < opaque_count; ++i)
		{
			faces[i] = arrays.vertices[static_cast<std::size_t>(i)].position;
		}
		for (int64_t i = 0; i < translucent_count; ++i)
		{
			faces[opaque_count + i] = arrays.translucent_vertices[static_cast<std::size_t>(i)].position;
		}
		shape->set_faces(faces);
		return shape;
	}

	godot::Ref<godot::ArrayMesh> VoxelRegistry::build_definition_mesh(const godot::Ref<VoxelDefinition> &definition, int orientation) const
	{
		godot::Ref<godot::ArrayMesh> empty;
		empty.instantiate();
		if (definition.is_null())
		{
			return empty;
		}
		godot::Ref<VoxelRegistry> single;
		single.instantiate();
		godot::Array defs;
		defs.push_back(definition);
		single->set_definitions(defs);
		single->set_atlas_texture(_atlas_texture);
		single->set_atlas_grid(_atlas_grid);
		const MeshSpec spec = single->make_mesh_spec();
		const godot::Ref<godot::StandardMaterial3D> material = single->make_material(definition.is_valid() && definition->get_translucent());
		Volume volume;
		volume.allocate(Vector3i(1, 1, 1));
		volume.set_oriented(0, 0, 0, definition->get_registry_id(), static_cast<std::uint8_t>(orientation & 7));
		const MeshArrays arrays = build_volume_mesh(volume, spec, false);
		if (arrays.vertices.empty())
		{
			return empty;
		}
		return mesh_from_arrays(arrays, material);
	}

	godot::Ref<godot::ArrayMesh> mesh_from_arrays(const MeshArrays &arrays, const godot::Ref<godot::Material> &material, bool translucent)
	{
		godot::Ref<godot::ArrayMesh> mesh;
		mesh.instantiate();
		const std::vector<MeshVertex> &source = translucent ? arrays.translucent_vertices : arrays.vertices;
		if (source.empty())
		{
			return mesh;
		}
		const int64_t count = static_cast<int64_t>(source.size());
		godot::PackedVector3Array vertices;
		godot::PackedVector3Array normals;
		godot::PackedVector2Array uvs;
		godot::PackedColorArray colors;
		vertices.resize(count);
		normals.resize(count);
		uvs.resize(count);
		colors.resize(count);
		for (int64_t i = 0; i < count; ++i)
		{
			const MeshVertex &vertex = source[static_cast<std::size_t>(i)];
			vertices[i] = vertex.position;
			normals[i] = vertex.normal;
			uvs[i] = vertex.uv;
			colors[i] = vertex.color;
		}
		godot::Array surface;
		surface.resize(godot::Mesh::ARRAY_MAX);
		surface[godot::Mesh::ARRAY_VERTEX] = vertices;
		surface[godot::Mesh::ARRAY_NORMAL] = normals;
		surface[godot::Mesh::ARRAY_TEX_UV] = uvs;
		surface[godot::Mesh::ARRAY_COLOR] = colors;
		mesh->add_surface_from_arrays(godot::Mesh::PRIMITIVE_TRIANGLES, surface);
		if (material.is_valid())
		{
			mesh->surface_set_material(0, material);
		}
		return mesh;
	}

	godot::Ref<godot::StandardMaterial3D> default_shape_material()
	{
		godot::Ref<godot::StandardMaterial3D> material;
		material.instantiate();
		material->set_albedo(godot::Color(0.57f, 0.64f, 0.77f, 1.0f));
		material->set_roughness(0.88f);
		material->set_metallic(0.0f);
		material->set_cull_mode(godot::BaseMaterial3D::CULL_BACK);
		return material;
	}

	MeshSpec make_default_mesh_spec()
	{
		MeshSpec spec;
		spec.finalize(make_fallback_cube_shape(spec));
		return spec;
	}
}
