#include "voxel_content.hpp"

#include <algorithm>
#include <array>
#include <chrono>
#include <cmath>
#include <limits>

#include <godot_cpp/classes/base_material3d.hpp>
#include <godot_cpp/classes/material.hpp>
#include <godot_cpp/classes/mesh.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/utility_functions.hpp>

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
			if (shape.is_valid() && !shape->is_full_cube())
			{
				const auto make_spec = [&](const std::vector<CsgPolygon> &polygons) {
					ShapeMeshSpec custom;
					custom.has_inner_shells = csg_analyze_shape(polygons).inner_shells > 0;
					for (const CsgPolygon &polygon : polygons)
					{
						if (polygon.vertices.size() < 3)
						{
							continue;
						}
						ShapeFace face;
						face.normal = polygon.plane.normal;
						face.color = fallback;
						const godot::String slot(polygon.slot.c_str());
						face.sprite = sprites.has(slot) ? static_cast<int>(sprites[slot]) : 0;
						face.positions.reserve(polygon.vertices.size());
						face.uvs.reserve(polygon.vertices.size());
						for (const CsgVertex &vertex : polygon.vertices)
						{
							face.positions.push_back(vertex.position);
							face.uvs.push_back(vertex.uv);
						}
						const Vector3 &normal = face.normal;
						const float ax = std::abs(normal.x);
						const float ay = std::abs(normal.y);
						const float az = std::abs(normal.z);
						int axis = 0;
						if (ay >= ax && ay >= az)
						{
							axis = 1;
						}
						else if (az >= ax && az >= ay)
						{
							axis = 2;
						}
						const float component = axis == 0 ? normal.x : (axis == 1 ? normal.y : normal.z);
						if (std::abs(component) > 0.999f)
						{
							const int sign = component > 0.0f ? 1 : -1;
							const float plane_coordinate = sign > 0 ? 1.0f : 0.0f;
							bool on_boundary = true;
							for (const Vector3 &p : face.positions)
							{
								const float coordinate = axis == 0 ? p.x : (axis == 1 ? p.y : p.z);
								if (std::abs(coordinate - plane_coordinate) > 1.0e-3f)
								{
									on_boundary = false;
									break;
								}
							}
							face.on_boundary = on_boundary;
							face.boundary_axis = axis;
							face.boundary_sign = sign;
						}
						custom.faces.push_back(std::move(face));
					}
					return custom;
				};
				const std::vector<CsgPolygon> base = shape->csg_polygons();
				std::array<ShapeMeshSpec, 8> variants;
				for (int orientation = 0; orientation < 8; ++orientation)
				{
					variants[static_cast<std::size_t>(orientation)] = make_spec(orient_shape_polygons(base, orientation & 3, (orientation & 4) != 0));
				}
				spec.custom_shapes[definition->get_registry_id()] = std::move(variants);
			}
			for (int dir = 0; dir < 6; ++dir)
			{
				int sprite = 0;
				godot::String slot = "side";
				if (shape.is_valid())
				{
					const int count = shape->polygon_count();
					float bestDot = 0.9f;
					for (int p = 0; p < count; ++p)
					{
						const float dot = shape->face_normal(p).dot(directions[dir]);
						if (dot > bestDot)
						{
							bestDot = dot;
							slot = shape->polygon_slot(p);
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
			spec.styles[definition->get_registry_id()] = style;
		}
		return spec;
	}

	godot::Ref<godot::StandardMaterial3D> VoxelRegistry::make_material() const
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
		return material;
	}

	godot::Ref<godot::ConcavePolygonShape3D> collision_from_arrays(const MeshArrays &arrays)
	{
		godot::Ref<godot::ConcavePolygonShape3D> shape;
		shape.instantiate();
		godot::PackedVector3Array faces;
		faces.resize(static_cast<int64_t>(arrays.indices.size()));
		int64_t cursor = 0;
		for (const int32_t index : arrays.indices)
		{
			faces[cursor++] = arrays.vertices[static_cast<std::size_t>(index)];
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
		const godot::Ref<godot::StandardMaterial3D> material = single->make_material();
		Volume volume;
		volume.allocate(Vector3i(1, 1, 1));
		volume.set_oriented(0, 0, 0, definition->get_registry_id(), static_cast<std::uint8_t>(orientation & 7));
		const MeshArrays arrays = build_volume_mesh(volume, spec, false);
		if (arrays.indices.empty())
		{
			return empty;
		}
		return mesh_from_arrays(arrays, material);
	}

	godot::Ref<godot::ArrayMesh> mesh_from_arrays(const MeshArrays &arrays, const godot::Ref<godot::Material> &material)
	{
		godot::Ref<godot::ArrayMesh> mesh;
		mesh.instantiate();
		if (arrays.vertices.empty())
		{
			return mesh;
		}
		godot::Array surface;
		surface.resize(godot::Mesh::ARRAY_MAX);
		surface[godot::Mesh::ARRAY_VERTEX] = to_packed(arrays.vertices);
		surface[godot::Mesh::ARRAY_NORMAL] = to_packed(arrays.normals);
		surface[godot::Mesh::ARRAY_TEX_UV] = to_packed2(arrays.uvs);
		godot::PackedColorArray colors;
		colors.resize(static_cast<int64_t>(arrays.colors.size()));
		for (std::size_t i = 0; i < arrays.colors.size(); ++i)
		{
			colors[static_cast<int64_t>(i)] = arrays.colors[i];
		}
		surface[godot::Mesh::ARRAY_COLOR] = colors;
		surface[godot::Mesh::ARRAY_INDEX] = to_packed_i32(arrays.indices);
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
}
