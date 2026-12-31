#include "voxel_model.hpp"

#include <algorithm>
#include <array>
#include <cmath>
#include <limits>
#include <set>
#include <string>
#include <vector>

#include <godot_cpp/classes/mesh.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/basis.hpp>
#include <godot_cpp/variant/packed_color_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>

namespace vx
{
	namespace
	{
		constexpr float kPi = 3.14159265358979323846f;

		bool finite_vec(const Vector3 &v)
		{
			return std::isfinite(v.x) && std::isfinite(v.y) && std::isfinite(v.z);
		}

		Vector3 read_vec(const godot::Dictionary &dict, const char *key, const Vector3 &fallback = Vector3(0, 0, 0))
		{
			if (dict.has(key))
			{
				const godot::Variant value = dict[key];
				if (value.get_type() == godot::Variant::VECTOR3)
				{
					return value;
				}
			}
			return fallback;
		}

		std::string read_string(const godot::Dictionary &dict, const char *key, const char *fallback = "")
		{
			if (dict.has(key))
			{
				return std::string(godot::String(dict[key]).utf8().get_data());
			}
			return fallback;
		}

		float read_float(const godot::Dictionary &dict, const char *key, float fallback)
		{
			if (dict.has(key))
			{
				const godot::Variant value = dict[key];
				if (value.get_type() == godot::Variant::FLOAT || value.get_type() == godot::Variant::INT)
				{
					return static_cast<float>(value);
				}
			}
			return fallback;
		}

		void transform_polygons(std::vector<CsgPolygon> &polygons, const Vector3 &position, const Vector3 &rotation_degrees)
		{
			const godot::Basis basis = godot::Basis::from_euler(rotation_degrees * (kPi / 180.0f));
			for (CsgPolygon &polygon : polygons)
			{
				for (CsgVertex &vertex : polygon.vertices)
				{
					vertex.position = basis.xform(vertex.position) + position;
				}
				polygon.plane.normal = csg_polygon_normal(polygon.vertices);
				polygon.plane.w = polygon.vertices.empty() ? 0.0f : polygon.plane.normal.dot(polygon.vertices[0].position);
			}
		}

		struct Profile2D
		{
			float x = 0.0f;
			float y = 0.0f;
		};

		float cross2(const Profile2D &a, const Profile2D &b, const Profile2D &c)
		{
			return (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x);
		}

		float polygon_area2(const std::vector<Profile2D> &points)
		{
			float area = 0.0f;
			for (std::size_t i = 0; i < points.size(); ++i)
			{
				const Profile2D &a = points[i];
				const Profile2D &b = points[(i + 1) % points.size()];
				area += a.x * b.y - b.x * a.y;
			}
			return area * 0.5f;
		}

		bool point_in_triangle2(const Profile2D &a, const Profile2D &b, const Profile2D &c, const Profile2D &p)
		{
			const float d1 = cross2(a, b, p);
			const float d2 = cross2(b, c, p);
			const float d3 = cross2(c, a, p);
			const float eps = 1.0e-6f;
			const bool has_neg = d1 < -eps || d2 < -eps || d3 < -eps;
			const bool has_pos = d1 > eps || d2 > eps || d3 > eps;
			return !(has_neg && has_pos);
		}

		bool segments_intersect2(const Profile2D &a, const Profile2D &b, const Profile2D &c, const Profile2D &d)
		{
			const float eps = 1.0e-6f;
			const float d1 = cross2(a, b, c);
			const float d2 = cross2(a, b, d);
			const float d3 = cross2(c, d, a);
			const float d4 = cross2(c, d, b);
			if (((d1 > eps && d2 < -eps) || (d1 < -eps && d2 > eps)) && ((d3 > eps && d4 < -eps) || (d3 < -eps && d4 > eps)))
			{
				return true;
			}
			const auto on_segment = [&](const Profile2D &p, const Profile2D &q, const Profile2D &r) {
				return std::abs(cross2(p, q, r)) <= eps &&
					   r.x >= std::min(p.x, q.x) - eps && r.x <= std::max(p.x, q.x) + eps &&
					   r.y >= std::min(p.y, q.y) - eps && r.y <= std::max(p.y, q.y) + eps;
			};
			return on_segment(a, b, c) || on_segment(a, b, d) || on_segment(c, d, a) || on_segment(c, d, b);
		}

		bool profile_is_simple2(const std::vector<Profile2D> &points)
		{
			const std::size_t count = points.size();
			if (count < 3)
			{
				return false;
			}
			for (std::size_t i = 0; i < count; ++i)
			{
				const Profile2D &a = points[i];
				const Profile2D &b = points[(i + 1) % count];
				for (std::size_t j = i + 1; j < count; ++j)
				{
					const std::size_t j_next = (j + 1) % count;
					if (j == i || j_next == i || j == (i + 1) % count)
					{
						continue;
					}
					if (segments_intersect2(a, b, points[j], points[j_next]))
					{
						return false;
					}
				}
			}
			return true;
		}

		bool ear_clip(const std::vector<Profile2D> &points, std::vector<std::array<int, 3>> &triangles)
		{
			triangles.clear();
			const int count = static_cast<int>(points.size());
			if (count < 3)
			{
				return false;
			}
			std::vector<int> remaining;
			remaining.reserve(static_cast<std::size_t>(count));
			for (int i = 0; i < count; ++i)
			{
				remaining.push_back(i);
			}
			int guard = 0;
			while (remaining.size() > 3 && guard < count * count)
			{
				++guard;
				bool clipped = false;
				const int n = static_cast<int>(remaining.size());
				for (int i = 0; i < n; ++i)
				{
					const int prev = remaining[(i + n - 1) % n];
					const int curr = remaining[i];
					const int next = remaining[(i + 1) % n];
					if (cross2(points[prev], points[curr], points[next]) <= 1.0e-6f)
					{
						continue;
					}
					bool contains_other = false;
					for (int j = 0; j < n; ++j)
					{
						const int other = remaining[j];
						if (other == prev || other == curr || other == next)
						{
							continue;
						}
						if (point_in_triangle2(points[prev], points[curr], points[next], points[other]))
						{
							contains_other = true;
							break;
						}
					}
					if (contains_other)
					{
						continue;
					}
					triangles.push_back({prev, curr, next});
					remaining.erase(remaining.begin() + i);
					clipped = true;
					break;
				}
				if (!clipped)
				{
					return false;
				}
			}
			if (remaining.size() == 3)
			{
				const Profile2D &a = points[remaining[0]];
				const Profile2D &b = points[remaining[1]];
				const Profile2D &c = points[remaining[2]];
				if (std::abs(cross2(a, b, c)) > 1.0e-7f)
				{
					triangles.push_back({remaining[0], remaining[1], remaining[2]});
				}
			}
			return !triangles.empty();
		}

		bool read_profile_points(const godot::Dictionary &form, std::vector<Vector3> &out)
		{
			out.clear();
			if (!form.has("profile"))
			{
				return false;
			}
			const godot::Variant value = form["profile"];
			if (value.get_type() == godot::Variant::PACKED_VECTOR3_ARRAY)
			{
				const godot::PackedVector3Array packed = value;
				for (int64_t i = 0; i < packed.size(); ++i)
				{
					out.push_back(packed[i]);
				}
				return !out.empty();
			}
			if (value.get_type() == godot::Variant::ARRAY)
			{
				const godot::Array array = value;
				for (int64_t i = 0; i < array.size(); ++i)
				{
					const godot::Variant entry = array[i];
					if (entry.get_type() == godot::Variant::VECTOR3)
					{
						out.push_back(entry);
					}
					else if (entry.get_type() == godot::Variant::ARRAY)
					{
						const godot::Array coords = entry;
						if (coords.size() >= 3)
						{
							out.push_back(Vector3(static_cast<float>(coords[0]), static_cast<float>(coords[1]), static_cast<float>(coords[2])));
						}
					}
				}
				return !out.empty();
			}
			return false;
		}

		/// Projects a drawn 3D profile onto its support plane, removes duplicate/collinear
		/// vertices and checks that it is a simple (possibly concave) polygon.
		bool prepare_profile(
			const std::vector<Vector3> &raw,
			const Vector3 &normal,
			std::vector<Vector3> &clean3d,
			std::vector<Profile2D> &clean2d,
			Vector3 &origin_out,
			Vector3 &u_out,
			Vector3 &v_out)
		{
			clean3d.clear();
			clean2d.clear();
			if (raw.size() < 3 || raw.size() > 64 || normal.length_squared() < 1.0e-8f)
			{
				return false;
			}
			const Vector3 n = normal.normalized();
			const Vector3 origin = raw[0];
			std::vector<Vector3> projected;
			projected.reserve(raw.size());
			for (const Vector3 &p : raw)
			{
				if (!finite_vec(p))
				{
					return false;
				}
				const Vector3 on_plane = p - n * (p - origin).dot(n);
				if (!projected.empty() && (on_plane - projected.back()).length() < 1.0e-4f)
				{
					continue;
				}
				projected.push_back(on_plane);
			}
			if (projected.size() > 1 && (projected.front() - projected.back()).length() < 1.0e-4f)
			{
				projected.pop_back();
			}
			if (projected.size() < 3)
			{
				return false;
			}
			// Right-handed 2D basis (u x v = n).
			const Vector3 helper = std::abs(n.y) < 0.9f ? Vector3(0, 1, 0) : Vector3(1, 0, 0);
			const Vector3 u = helper.cross(n).normalized();
			const Vector3 v = n.cross(u);
			std::vector<Profile2D> flat;
			flat.reserve(projected.size());
			for (const Vector3 &p : projected)
			{
				flat.push_back({(p - origin).dot(u), (p - origin).dot(v)});
			}
			if (polygon_area2(flat) < 0.0f)
			{
				std::reverse(projected.begin(), projected.end());
				std::reverse(flat.begin(), flat.end());
			}
			// Remove collinear middle vertices so convexity/ear-clipping stay robust.
			bool removed = true;
			while (removed && flat.size() > 3)
			{
				removed = false;
				for (std::size_t i = 0; i < flat.size(); ++i)
				{
					const std::size_t prev = (i + flat.size() - 1) % flat.size();
					const std::size_t next = (i + 1) % flat.size();
					if (std::abs(cross2(flat[prev], flat[i], flat[next])) <= 1.0e-6f)
					{
						flat.erase(flat.begin() + static_cast<std::ptrdiff_t>(i));
						projected.erase(projected.begin() + static_cast<std::ptrdiff_t>(i));
						removed = true;
						break;
					}
				}
			}
			if (flat.size() < 3 || std::abs(polygon_area2(flat)) < 1.0e-7f || !profile_is_simple2(flat))
			{
				return false;
			}
			clean3d = projected;
			clean2d = flat;
			origin_out = origin;
			u_out = u;
			v_out = v;
			return true;
		}

		bool profile_is_convex2(const std::vector<Profile2D> &points)
		{
			for (std::size_t i = 0; i < points.size(); ++i)
			{
				const Profile2D &a = points[i];
				const Profile2D &b = points[(i + 1) % points.size()];
				const Profile2D &c = points[(i + 2) % points.size()];
				if (cross2(a, b, c) <= 1.0e-6f)
				{
					return false;
				}
			}
			return true;
		}

		std::vector<CsgPolygon> profile_polygons(const godot::Dictionary &form, const Vector3 &normal_in, float depth)
		{
			std::vector<Vector3> raw;
			if (!read_profile_points(form, raw))
			{
				return {};
			}
			Vector3 normal = normal_in;
			if (normal.length_squared() < 1.0e-8f)
			{
				return {};
			}
			normal = normal.normalized();
			std::vector<Vector3> clean3d;
			std::vector<Profile2D> clean2d;
			Vector3 origin;
			Vector3 u;
			Vector3 v;
			if (!prepare_profile(raw, normal, clean3d, clean2d, origin, u, v))
			{
				return {};
			}
			const std::string op = read_string(form, "op", "add");
			const float signed_depth = op == "subtract" ? -std::abs(depth) : std::abs(depth);
			if (std::abs(signed_depth) < 1.0e-4f)
			{
				return {};
			}
			if (profile_is_convex2(clean2d))
			{
				return csg_make_prism(clean3d, normal, signed_depth, "surface");
			}
			std::vector<std::array<int, 3>> triangles;
			if (!ear_clip(clean2d, triangles))
			{
				return {};
			}
			std::vector<CsgPolygon> result;
			for (const std::array<int, 3> &tri : triangles)
			{
				const std::vector<Vector3> tri_points = {clean3d[static_cast<std::size_t>(tri[0])], clean3d[static_cast<std::size_t>(tri[1])], clean3d[static_cast<std::size_t>(tri[2])]};
				std::vector<CsgPolygon> prism = csg_make_prism(tri_points, normal, signed_depth, "surface");
				result = result.empty() ? std::move(prism) : csg_cleanup(csg_union(result, prism));
			}
			return result;
		}

		std::vector<CsgPolygon> form_polygons(const godot::Dictionary &form)
		{
			const std::string kind = read_string(form, "kind", "box");
			std::vector<CsgPolygon> polygons;
			if (kind == "profile")
			{
				const Vector3 normal = read_vec(form, "normal", Vector3(0, 1, 0));
				const float depth = read_float(form, "depth", 0.4f);
				polygons = profile_polygons(form, normal, depth);
			}
			else if (kind == "prism")
			{
				Vector3 size = read_vec(form, "size", Vector3(1, 1, 1));
				size.x = std::max(0.02f, std::abs(size.x));
				size.y = std::max(0.02f, std::abs(size.y));
				size.z = std::max(0.02f, std::abs(size.z));
				const int sides = std::clamp(static_cast<int>(read_float(form, "sides", 6.0f)), 3, 12);
				std::vector<Vector3> profile;
				profile.reserve(static_cast<std::size_t>(sides));
				for (int i = 0; i < sides; ++i)
				{
					const float angle = static_cast<float>(i) * (2.0f * kPi / static_cast<float>(sides));
					profile.push_back({std::cos(angle) * size.x * 0.5f, 0.0f, std::sin(angle) * size.z * 0.5f});
				}
				polygons = csg_make_prism(profile, Vector3(0, 1, 0), size.y, "surface");
				transform_polygons(polygons, Vector3(0, -size.y * 0.5f, 0), Vector3(0, 0, 0));
			}
			else
			{
				Vector3 size = read_vec(form, "size", Vector3(1, 1, 1));
				size.x = std::max(0.02f, std::abs(size.x));
				size.y = std::max(0.02f, std::abs(size.y));
				size.z = std::max(0.02f, std::abs(size.z));
				polygons = csg_make_box(-size * 0.5f, size * 0.5f, "surface", "surface", "surface");
			}
			transform_polygons(polygons, read_vec(form, "position"), read_vec(form, "rotation"));
			return polygons;
		}

		struct AtlasLayout
		{
			int cols = 1;
			int rows = 1;
		};

		AtlasLayout atlas_layout_for(int polygon_count)
		{
			AtlasLayout layout;
			if (polygon_count <= 0)
			{
				return layout;
			}
			layout.cols = std::max(1, static_cast<int>(std::ceil(std::sqrt(static_cast<float>(polygon_count)))));
			layout.rows = (polygon_count + layout.cols - 1) / layout.cols;
			return layout;
		}

		Vector2 remap_uv(const Vector2 &uv, const Vector2 &min_uv, const Vector2 &span, int col, int row, const AtlasLayout &layout, float pad)
		{
			const float u = std::clamp((uv.x - min_uv.x) / std::max(1.0e-5f, span.x), 0.0f, 1.0f);
			const float v = std::clamp((uv.y - min_uv.y) / std::max(1.0e-5f, span.y), 0.0f, 1.0f);
			const float inner = 1.0f - 2.0f * pad;
			return {
				(static_cast<float>(col) + pad + u * inner) / static_cast<float>(layout.cols),
				(static_cast<float>(row) + pad + v * inner) / static_cast<float>(layout.rows)};
		}

		float face_shade(const Vector3 &normal)
		{
			const float top = std::clamp(normal.y, -1.0f, 1.0f) * 0.5f + 0.5f;
			const float side = std::abs(normal.x) * 0.5f + std::abs(normal.z) * 0.5f;
			return 0.80f + top * 0.22f - side * 0.04f;
		}
	}

	// ==================================================================
	// VoxelModelPart
	// ==================================================================

	void VoxelModelPart::_bind_methods()
	{
		godot::ClassDB::bind_method(godot::D_METHOD("set_part_id", "id"), &VoxelModelPart::set_part_id);
		godot::ClassDB::bind_method(godot::D_METHOD("get_part_id"), &VoxelModelPart::get_part_id);
		ADD_PROPERTY(godot::PropertyInfo(godot::Variant::STRING, "part_id"), "set_part_id", "get_part_id");

		godot::ClassDB::bind_method(godot::D_METHOD("set_part_name", "name"), &VoxelModelPart::set_part_name);
		godot::ClassDB::bind_method(godot::D_METHOD("get_part_name"), &VoxelModelPart::get_part_name);
		ADD_PROPERTY(godot::PropertyInfo(godot::Variant::STRING, "part_name"), "set_part_name", "get_part_name");

		godot::ClassDB::bind_method(godot::D_METHOD("set_forms", "forms"), &VoxelModelPart::set_forms);
		godot::ClassDB::bind_method(godot::D_METHOD("get_forms"), &VoxelModelPart::get_forms);
		ADD_PROPERTY(godot::PropertyInfo(godot::Variant::ARRAY, "forms"), "set_forms", "get_forms");

		godot::ClassDB::bind_method(godot::D_METHOD("set_slots", "slots"), &VoxelModelPart::set_slots);
		godot::ClassDB::bind_method(godot::D_METHOD("get_slots"), &VoxelModelPart::get_slots);
		ADD_PROPERTY(godot::PropertyInfo(godot::Variant::ARRAY, "slots"), "set_slots", "get_slots");

		godot::ClassDB::bind_method(godot::D_METHOD("set_texture", "texture"), &VoxelModelPart::set_texture);
		godot::ClassDB::bind_method(godot::D_METHOD("get_texture"), &VoxelModelPart::get_texture);
		ADD_PROPERTY(godot::PropertyInfo(godot::Variant::OBJECT, "texture", godot::PROPERTY_HINT_RESOURCE_TYPE, "Texture2D"), "set_texture", "get_texture");

		godot::ClassDB::bind_method(godot::D_METHOD("set_base_color", "color"), &VoxelModelPart::set_base_color);
		godot::ClassDB::bind_method(godot::D_METHOD("get_base_color"), &VoxelModelPart::get_base_color);
		ADD_PROPERTY(godot::PropertyInfo(godot::Variant::COLOR, "base_color"), "set_base_color", "get_base_color");

		godot::ClassDB::bind_method(godot::D_METHOD("validate"), &VoxelModelPart::validate);
		godot::ClassDB::bind_method(godot::D_METHOD("build_mesh"), &VoxelModelPart::build_mesh);
		godot::ClassDB::bind_method(godot::D_METHOD("generate_texture", "size"), &VoxelModelPart::generate_texture, DEFVAL(512));
		godot::ClassDB::bind_method(godot::D_METHOD("get_bake_info"), &VoxelModelPart::get_bake_info);
		godot::ClassDB::bind_method(godot::D_METHOD("get_baked_faces"), &VoxelModelPart::get_baked_faces);
		godot::ClassDB::bind_method(godot::D_METHOD("get_slot_position", "slot_name"), &VoxelModelPart::get_slot_position);
		godot::ClassDB::bind_method(godot::D_METHOD("get_slot_rotation", "slot_name"), &VoxelModelPart::get_slot_rotation);
	}

	void VoxelModelPart::set_part_id(const godot::String &id) { _part_id = id; }
	godot::String VoxelModelPart::get_part_id() const { return _part_id; }
	void VoxelModelPart::set_part_name(const godot::String &name) { _part_name = name; }
	godot::String VoxelModelPart::get_part_name() const { return _part_name; }
	void VoxelModelPart::set_forms(const godot::Array &forms) { _forms = forms.duplicate(true); }
	godot::Array VoxelModelPart::get_forms() const { return _forms.duplicate(true); }
	void VoxelModelPart::set_slots(const godot::Array &slots) { _slots = slots.duplicate(true); }
	godot::Array VoxelModelPart::get_slots() const { return _slots.duplicate(true); }
	void VoxelModelPart::set_texture(const godot::Ref<godot::Texture2D> &texture) { _texture = texture; }
	godot::Ref<godot::Texture2D> VoxelModelPart::get_texture() const { return _texture; }
	void VoxelModelPart::set_base_color(const godot::Color &color) { _base_color = color; }
	godot::Color VoxelModelPart::get_base_color() const { return _base_color; }

	std::vector<CsgPolygon> VoxelModelPart::_bake_polygons() const
	{
		std::vector<CsgPolygon> current;
		const int64_t count = std::min<int64_t>(_forms.size(), 64);
		for (int64_t i = 0; i < count; ++i)
		{
			if (_forms[i].get_type() != godot::Variant::DICTIONARY)
			{
				continue;
			}
			const godot::Dictionary form = _forms[i];
			const std::string op = read_string(form, "op", "add");
			std::vector<CsgPolygon> polygons = form_polygons(form);
			if (polygons.empty())
			{
				continue;
			}
			if (op == "subtract")
			{
				if (!current.empty())
				{
					current = csg_subtract(current, polygons);
				}
			}
			else
			{
				current = current.empty() ? std::move(polygons) : csg_union(current, polygons);
			}
			current = csg_cleanup(current);
		}
		return current;
	}

	int VoxelModelPart::_sheet_columns(int polygon_count) const
	{
		return atlas_layout_for(polygon_count).cols;
	}

	godot::Array VoxelModelPart::validate() const
	{
		godot::Array errors;
		if (_forms.is_empty())
		{
			errors.push_back("La partie ne contient aucune forme.");
			return errors;
		}
		if (_forms.size() > 64)
		{
			errors.push_back("La partie dépasse la limite de 64 formes.");
		}
		int add_count = 0;
		for (int64_t i = 0; i < _forms.size(); ++i)
		{
			if (_forms[i].get_type() != godot::Variant::DICTIONARY)
			{
				errors.push_back("Forme " + godot::String::num_int64(i + 1) + " : dictionnaire attendu.");
				continue;
			}
			const godot::Dictionary form = _forms[i];
			const std::string op = read_string(form, "op", "add");
			const std::string kind = read_string(form, "kind", "box");
			if (op != "add" && op != "subtract")
			{
				errors.push_back("Forme " + godot::String::num_int64(i + 1) + " : opération inconnue.");
			}
			if (op == "add")
			{
				++add_count;
			}
			if (kind != "box" && kind != "prism" && kind != "profile")
			{
				errors.push_back("Forme " + godot::String::num_int64(i + 1) + " : type inconnu.");
			}
			if (kind == "profile")
			{
				const Vector3 normal = read_vec(form, "normal", Vector3(0, 1, 0));
				const float depth = read_float(form, "depth", 0.4f);
				if (!finite_vec(normal) || normal.length_squared() < 1.0e-8f)
				{
					errors.push_back("Forme " + godot::String::num_int64(i + 1) + " : normale de profil invalide.");
				}
				if (!std::isfinite(depth) || depth < 0.01f || depth > 8.0f)
				{
					errors.push_back("Forme " + godot::String::num_int64(i + 1) + " : profondeur de profil invalide.");
				}
				std::vector<Vector3> raw;
				if (!read_profile_points(form, raw))
				{
					errors.push_back("Forme " + godot::String::num_int64(i + 1) + " : profil dessiné manquant.");
				}
				else if (raw.size() < 3 || raw.size() > 64)
				{
					errors.push_back("Forme " + godot::String::num_int64(i + 1) + " : un profil exige entre 3 et 64 points.");
				}
				else
				{
					const Vector3 origin = raw[0];
					const Vector3 unit_normal = normal.length_squared() > 1.0e-8f ? normal.normalized() : Vector3(0, 1, 0);
					bool coplanar = true;
					for (const Vector3 &p : raw)
					{
						if (!finite_vec(p) || std::abs((p - origin).dot(unit_normal)) > 2.0e-3f)
						{
							coplanar = false;
							break;
						}
					}
					if (!coplanar)
					{
						errors.push_back("Forme " + godot::String::num_int64(i + 1) + " : le profil doit être coplanaire.");
					}
					else
					{
						std::vector<Vector3> clean3d;
						std::vector<Profile2D> clean2d;
						Vector3 prepared_origin;
						Vector3 u;
						Vector3 v;
						if (!prepare_profile(raw, unit_normal, clean3d, clean2d, prepared_origin, u, v))
						{
							errors.push_back("Forme " + godot::String::num_int64(i + 1) + " : profil invalide (polygone simple non dégénéré attendu).");
						}
					}
				}
			}
			else
			{
				const Vector3 size = read_vec(form, "size", Vector3(1, 1, 1));
				if (!finite_vec(size) || size.x <= 0.0f || size.y <= 0.0f || size.z <= 0.0f)
				{
					errors.push_back("Forme " + godot::String::num_int64(i + 1) + " : taille invalide.");
				}
			}
			if (!finite_vec(read_vec(form, "position")) || !finite_vec(read_vec(form, "rotation")))
			{
				errors.push_back("Forme " + godot::String::num_int64(i + 1) + " : transformation invalide.");
			}
		}
		if (add_count == 0)
		{
			errors.push_back("La partie doit contenir au moins une forme ajoutée.");
		}
		std::set<std::string> names;
		for (int64_t i = 0; i < _slots.size(); ++i)
		{
			if (_slots[i].get_type() != godot::Variant::DICTIONARY)
			{
				errors.push_back("Slot " + godot::String::num_int64(i + 1) + " : dictionnaire attendu.");
				continue;
			}
			const godot::Dictionary slot = _slots[i];
			const std::string name = read_string(slot, "name");
			if (name.empty())
			{
				errors.push_back("Slot " + godot::String::num_int64(i + 1) + " : nom manquant.");
			}
			else if (!names.insert(name).second)
			{
				errors.push_back("Slot « " + godot::String(name.c_str()) + " » : nom dupliqué.");
			}
			if (!finite_vec(read_vec(slot, "position")) || !finite_vec(read_vec(slot, "rotation")))
			{
				errors.push_back("Slot " + godot::String::num_int64(i + 1) + " : transformation invalide.");
			}
		}
		return errors;
	}

	godot::Ref<godot::ArrayMesh> VoxelModelPart::build_mesh() const
	{
		godot::Ref<godot::ArrayMesh> mesh;
		mesh.instantiate();
		const std::vector<CsgPolygon> polygons = _bake_polygons();
		if (polygons.empty())
		{
			return mesh;
		}
		const AtlasLayout layout = atlas_layout_for(static_cast<int>(polygons.size()));
		const float pad = 0.08f;
		std::vector<Vector3> vertices;
		std::vector<Vector3> normals;
		std::vector<Vector2> uvs;
		std::vector<int32_t> indices;
		for (std::size_t p = 0; p < polygons.size(); ++p)
		{
			const CsgPolygon &polygon = polygons[p];
			if (polygon.vertices.size() < 3)
			{
				continue;
			}
			Vector2 min_uv(1.0e9f, 1.0e9f);
			Vector2 max_uv(-1.0e9f, -1.0e9f);
			for (const CsgVertex &vertex : polygon.vertices)
			{
				min_uv.x = std::min(min_uv.x, vertex.uv.x);
				min_uv.y = std::min(min_uv.y, vertex.uv.y);
				max_uv.x = std::max(max_uv.x, vertex.uv.x);
				max_uv.y = std::max(max_uv.y, vertex.uv.y);
			}
			const Vector2 span = max_uv - min_uv;
			const int col = static_cast<int>(p) % layout.cols;
			const int row = static_cast<int>(p) / layout.cols;
			const int32_t base = static_cast<int32_t>(vertices.size());
			for (const CsgVertex &vertex : polygon.vertices)
			{
				vertices.push_back(vertex.position);
				normals.push_back(polygon.plane.normal);
				uvs.push_back(remap_uv(vertex.uv, min_uv, span, col, row, layout, pad));
			}
			for (std::size_t i = 1; i + 1 < polygon.vertices.size(); ++i)
			{
				indices.push_back(base);
				indices.push_back(base + static_cast<int32_t>(i + 1));
				indices.push_back(base + static_cast<int32_t>(i));
			}
		}
		if (vertices.empty())
		{
			return mesh;
		}
		godot::PackedVector3Array packed_vertices;
		godot::PackedVector3Array packed_normals;
		godot::PackedVector2Array packed_uvs;
		godot::PackedColorArray packed_colors;
		godot::PackedInt32Array packed_indices;
		packed_vertices.resize(static_cast<int64_t>(vertices.size()));
		packed_normals.resize(static_cast<int64_t>(normals.size()));
		packed_uvs.resize(static_cast<int64_t>(uvs.size()));
		packed_colors.resize(static_cast<int64_t>(vertices.size()));
		packed_indices.resize(static_cast<int64_t>(indices.size()));
		for (std::size_t i = 0; i < vertices.size(); ++i)
		{
			packed_vertices[static_cast<int64_t>(i)] = vertices[i];
			packed_normals[static_cast<int64_t>(i)] = normals[i];
			packed_uvs[static_cast<int64_t>(i)] = uvs[i];
			packed_colors[static_cast<int64_t>(i)] = _base_color;
		}
		for (std::size_t i = 0; i < indices.size(); ++i)
		{
			packed_indices[static_cast<int64_t>(i)] = indices[i];
		}
		godot::Array surface;
		surface.resize(godot::Mesh::ARRAY_MAX);
		surface[godot::Mesh::ARRAY_VERTEX] = packed_vertices;
		surface[godot::Mesh::ARRAY_NORMAL] = packed_normals;
		surface[godot::Mesh::ARRAY_TEX_UV] = packed_uvs;
		surface[godot::Mesh::ARRAY_COLOR] = packed_colors;
		surface[godot::Mesh::ARRAY_INDEX] = packed_indices;
		mesh->add_surface_from_arrays(godot::Mesh::PRIMITIVE_TRIANGLES, surface);
		return mesh;
	}

	godot::Ref<godot::Image> VoxelModelPart::generate_texture(int size) const
	{
		const int texture_size = std::clamp(size, 64, 2048);
		godot::Ref<godot::Image> image = godot::Image::create(texture_size, texture_size, false, godot::Image::FORMAT_RGBA8);
		const godot::Color background(0.035f, 0.055f, 0.09f, 1.0f);
		image->fill(background);
		const std::vector<CsgPolygon> polygons = _bake_polygons();
		if (polygons.empty())
		{
			return image;
		}
		const AtlasLayout layout = atlas_layout_for(static_cast<int>(polygons.size()));
		for (std::size_t p = 0; p < polygons.size(); ++p)
		{
			const int col = static_cast<int>(p) % layout.cols;
			const int row = static_cast<int>(p) / layout.cols;
			const int x0 = col * texture_size / layout.cols;
			const int x1 = (col + 1) * texture_size / layout.cols;
			const int y0 = row * texture_size / layout.rows;
			const int y1 = (row + 1) * texture_size / layout.rows;
			const float shade = face_shade(polygons[p].plane.normal);
			godot::Color fill(
				std::clamp(_base_color.r * shade, 0.0f, 1.0f),
				std::clamp(_base_color.g * shade, 0.0f, 1.0f),
				std::clamp(_base_color.b * shade, 0.0f, 1.0f),
				1.0f);
			const godot::Color border(
				std::clamp(fill.r * 0.55f, 0.0f, 1.0f),
				std::clamp(fill.g * 0.55f, 0.0f, 1.0f),
				std::clamp(fill.b * 0.55f, 0.0f, 1.0f),
				1.0f);
			for (int y = y0; y < y1; ++y)
			{
				for (int x = x0; x < x1; ++x)
				{
					const bool edge = (x - x0 < 3) || (x1 - 1 - x < 3) || (y - y0 < 3) || (y1 - 1 - y < 3);
					godot::Color pixel = edge ? border : fill;
					if (!edge && ((x - x0) / 16 + (y - y0) / 16) % 2 == 1)
					{
						pixel = pixel * 0.94f;
						pixel.a = 1.0f;
					}
					image->set_pixel(x, y, pixel);
				}
			}
		}
		return image;
	}

	godot::Dictionary VoxelModelPart::get_bake_info() const
	{
		const std::vector<CsgPolygon> polygons = _bake_polygons();
		const AtlasLayout layout = atlas_layout_for(static_cast<int>(polygons.size()));
		int triangles = 0;
		Vector3 min_point(1.0e9f, 1.0e9f, 1.0e9f);
		Vector3 max_point(-1.0e9f, -1.0e9f, -1.0e9f);
		for (const CsgPolygon &polygon : polygons)
		{
			if (polygon.vertices.size() >= 3)
			{
				triangles += static_cast<int>(polygon.vertices.size()) - 2;
			}
			for (const CsgVertex &vertex : polygon.vertices)
			{
				min_point.x = std::min(min_point.x, vertex.position.x);
				min_point.y = std::min(min_point.y, vertex.position.y);
				min_point.z = std::min(min_point.z, vertex.position.z);
				max_point.x = std::max(max_point.x, vertex.position.x);
				max_point.y = std::max(max_point.y, vertex.position.y);
				max_point.z = std::max(max_point.z, vertex.position.z);
			}
		}
		godot::Dictionary info;
		info["polygons"] = static_cast<int>(polygons.size());
		info["triangles"] = triangles;
		info["sheet_cols"] = layout.cols;
		info["sheet_rows"] = layout.rows;
		info["slots"] = _slots.size();
		if (!polygons.empty())
		{
			info["bounds_size"] = max_point - min_point;
			info["bounds_min"] = min_point;
			info["bounds_max"] = max_point;
		}
		return info;
	}

	godot::Array VoxelModelPart::get_baked_faces() const
	{
		godot::Array faces;
		const std::vector<CsgPolygon> polygons = _bake_polygons();
		for (const CsgPolygon &polygon : polygons)
		{
			if (polygon.vertices.size() < 3)
			{
				continue;
			}
			godot::PackedVector3Array positions;
			positions.resize(static_cast<int64_t>(polygon.vertices.size()));
			Vector3 centroid{};
			for (std::size_t i = 0; i < polygon.vertices.size(); ++i)
			{
				positions[static_cast<int64_t>(i)] = polygon.vertices[i].position;
				centroid += polygon.vertices[i].position;
			}
			centroid /= static_cast<float>(polygon.vertices.size());
			godot::Dictionary face;
			face["positions"] = positions;
			face["normal"] = polygon.plane.normal;
			face["centroid"] = centroid;
			face["slot"] = godot::String::utf8(polygon.slot.c_str());
			faces.push_back(face);
		}
		return faces;
	}

	godot::Vector3 VoxelModelPart::get_slot_position(const godot::String &slot_name) const
	{
		for (int64_t i = 0; i < _slots.size(); ++i)
		{
			if (_slots[i].get_type() != godot::Variant::DICTIONARY)
			{
				continue;
			}
			const godot::Dictionary slot = _slots[i];
			if (read_string(slot, "name") == std::string(slot_name.utf8().get_data()))
			{
				return read_vec(slot, "position");
			}
		}
		return {};
	}

	godot::Vector3 VoxelModelPart::get_slot_rotation(const godot::String &slot_name) const
	{
		for (int64_t i = 0; i < _slots.size(); ++i)
		{
			if (_slots[i].get_type() != godot::Variant::DICTIONARY)
			{
				continue;
			}
			const godot::Dictionary slot = _slots[i];
			if (read_string(slot, "name") == std::string(slot_name.utf8().get_data()))
			{
				return read_vec(slot, "rotation");
			}
		}
		return {};
	}

	// ==================================================================
	// VoxelModel
	// ==================================================================

	void VoxelModel::_bind_methods()
	{
		godot::ClassDB::bind_method(godot::D_METHOD("set_model_id", "id"), &VoxelModel::set_model_id);
		godot::ClassDB::bind_method(godot::D_METHOD("get_model_id"), &VoxelModel::get_model_id);
		ADD_PROPERTY(godot::PropertyInfo(godot::Variant::STRING, "model_id"), "set_model_id", "get_model_id");

		godot::ClassDB::bind_method(godot::D_METHOD("set_model_name", "name"), &VoxelModel::set_model_name);
		godot::ClassDB::bind_method(godot::D_METHOD("get_model_name"), &VoxelModel::get_model_name);
		ADD_PROPERTY(godot::PropertyInfo(godot::Variant::STRING, "model_name"), "set_model_name", "get_model_name");

		godot::ClassDB::bind_method(godot::D_METHOD("set_nodes", "nodes"), &VoxelModel::set_nodes);
		godot::ClassDB::bind_method(godot::D_METHOD("get_nodes"), &VoxelModel::get_nodes);
		ADD_PROPERTY(godot::PropertyInfo(godot::Variant::ARRAY, "nodes"), "set_nodes", "get_nodes");

		godot::ClassDB::bind_method(godot::D_METHOD("validate"), &VoxelModel::validate);
	}

	void VoxelModel::set_model_id(const godot::String &id) { _model_id = id; }
	godot::String VoxelModel::get_model_id() const { return _model_id; }
	void VoxelModel::set_model_name(const godot::String &name) { _model_name = name; }
	godot::String VoxelModel::get_model_name() const { return _model_name; }
	void VoxelModel::set_nodes(const godot::Array &nodes) { _nodes = nodes.duplicate(true); }
	godot::Array VoxelModel::get_nodes() const { return _nodes.duplicate(true); }

	godot::Array VoxelModel::validate() const
	{
		godot::Array errors;
		if (_nodes.is_empty())
		{
			errors.push_back("Le modèle ne contient aucun nœud.");
			return errors;
		}
		std::set<std::string> names;
		int roots = 0;
		for (int64_t i = 0; i < _nodes.size(); ++i)
		{
			if (_nodes[i].get_type() != godot::Variant::DICTIONARY)
			{
				errors.push_back("Nœud " + godot::String::num_int64(i + 1) + " : dictionnaire attendu.");
				continue;
			}
			const godot::Dictionary node = _nodes[i];
			const std::string name = read_string(node, "name");
			if (name.empty())
			{
				errors.push_back("Nœud " + godot::String::num_int64(i + 1) + " : nom manquant.");
			}
			else if (!names.insert(name).second)
			{
				errors.push_back("Nœud « " + godot::String(name.c_str()) + " » : nom dupliqué.");
			}
			if (read_string(node, "part_id").empty())
			{
				errors.push_back("Nœud " + godot::String::num_int64(i + 1) + " : partie manquante.");
			}
			const int parent = static_cast<int>(read_float(node, "parent", -1.0f));
			if (parent < 0)
			{
				++roots;
			}
			else
			{
				if (parent >= _nodes.size() || parent == i)
				{
					errors.push_back("Nœud " + godot::String::num_int64(i + 1) + " : parent invalide.");
				}
				if (read_string(node, "slot").empty())
				{
					errors.push_back("Nœud " + godot::String::num_int64(i + 1) + " : slot d'articulation manquant.");
				}
			}
			const Vector3 scale = read_vec(node, "scale", Vector3(1, 1, 1));
			if (!finite_vec(read_vec(node, "position")) || !finite_vec(read_vec(node, "rotation")) || !finite_vec(scale) || scale.x <= 0.0f || scale.y <= 0.0f || scale.z <= 0.0f)
			{
				errors.push_back("Nœud " + godot::String::num_int64(i + 1) + " : transformation invalide.");
			}
		}
		if (roots != 1)
		{
			errors.push_back("Le modèle doit avoir exactement un nœud racine.");
		}
		for (int64_t i = 0; i < _nodes.size(); ++i)
		{
			if (_nodes[i].get_type() != godot::Variant::DICTIONARY)
			{
				continue;
			}
			int cursor = static_cast<int>(read_float(_nodes[i], "parent", -1.0f));
			int hops = 0;
			while (cursor >= 0 && cursor < _nodes.size() && hops < _nodes.size())
			{
				if (cursor == i)
				{
					errors.push_back("Nœud " + godot::String::num_int64(i + 1) + " : cycle de parenté.");
					break;
				}
				if (_nodes[cursor].get_type() != godot::Variant::DICTIONARY)
				{
					break;
				}
				cursor = static_cast<int>(read_float(_nodes[cursor], "parent", -1.0f));
				++hops;
			}
		}
		return errors;
	}

	// ==================================================================
	// VoxelAnimation
	// ==================================================================

	void VoxelAnimation::_bind_methods()
	{
		godot::ClassDB::bind_method(godot::D_METHOD("set_animation_id", "id"), &VoxelAnimation::set_animation_id);
		godot::ClassDB::bind_method(godot::D_METHOD("get_animation_id"), &VoxelAnimation::get_animation_id);
		ADD_PROPERTY(godot::PropertyInfo(godot::Variant::STRING, "animation_id"), "set_animation_id", "get_animation_id");

		godot::ClassDB::bind_method(godot::D_METHOD("set_animation_name", "name"), &VoxelAnimation::set_animation_name);
		godot::ClassDB::bind_method(godot::D_METHOD("get_animation_name"), &VoxelAnimation::get_animation_name);
		ADD_PROPERTY(godot::PropertyInfo(godot::Variant::STRING, "animation_name"), "set_animation_name", "get_animation_name");

		godot::ClassDB::bind_method(godot::D_METHOD("set_model_id", "id"), &VoxelAnimation::set_model_id);
		godot::ClassDB::bind_method(godot::D_METHOD("get_model_id"), &VoxelAnimation::get_model_id);
		ADD_PROPERTY(godot::PropertyInfo(godot::Variant::STRING, "model_id"), "set_model_id", "get_model_id");

		godot::ClassDB::bind_method(godot::D_METHOD("set_duration", "duration"), &VoxelAnimation::set_duration);
		godot::ClassDB::bind_method(godot::D_METHOD("get_duration"), &VoxelAnimation::get_duration);
		ADD_PROPERTY(godot::PropertyInfo(godot::Variant::FLOAT, "duration"), "set_duration", "get_duration");

		godot::ClassDB::bind_method(godot::D_METHOD("set_loop", "loop"), &VoxelAnimation::set_loop);
		godot::ClassDB::bind_method(godot::D_METHOD("get_loop"), &VoxelAnimation::get_loop);
		ADD_PROPERTY(godot::PropertyInfo(godot::Variant::BOOL, "loop"), "set_loop", "get_loop");

		godot::ClassDB::bind_method(godot::D_METHOD("set_tracks", "tracks"), &VoxelAnimation::set_tracks);
		godot::ClassDB::bind_method(godot::D_METHOD("get_tracks"), &VoxelAnimation::get_tracks);
		ADD_PROPERTY(godot::PropertyInfo(godot::Variant::ARRAY, "tracks"), "set_tracks", "get_tracks");

		godot::ClassDB::bind_method(godot::D_METHOD("validate"), &VoxelAnimation::validate);
	}

	void VoxelAnimation::set_animation_id(const godot::String &id) { _animation_id = id; }
	godot::String VoxelAnimation::get_animation_id() const { return _animation_id; }
	void VoxelAnimation::set_animation_name(const godot::String &name) { _animation_name = name; }
	godot::String VoxelAnimation::get_animation_name() const { return _animation_name; }
	void VoxelAnimation::set_model_id(const godot::String &id) { _model_id = id; }
	godot::String VoxelAnimation::get_model_id() const { return _model_id; }
	void VoxelAnimation::set_duration(float duration) { _duration = duration; }
	float VoxelAnimation::get_duration() const { return _duration; }
	void VoxelAnimation::set_loop(bool loop) { _loop = loop; }
	bool VoxelAnimation::get_loop() const { return _loop; }
	void VoxelAnimation::set_tracks(const godot::Array &tracks) { _tracks = tracks.duplicate(true); }
	godot::Array VoxelAnimation::get_tracks() const { return _tracks.duplicate(true); }

	godot::Array VoxelAnimation::validate() const
	{
		godot::Array errors;
		if (!std::isfinite(_duration) || _duration <= 0.0f)
		{
			errors.push_back("La durée de l'animation doit être positive.");
		}
		if (_tracks.is_empty())
		{
			errors.push_back("L'animation ne contient aucune piste.");
			return errors;
		}
		for (int64_t t = 0; t < _tracks.size(); ++t)
		{
			if (_tracks[t].get_type() != godot::Variant::DICTIONARY)
			{
				errors.push_back("Piste " + godot::String::num_int64(t + 1) + " : dictionnaire attendu.");
				continue;
			}
			const godot::Dictionary track = _tracks[t];
			const std::string target = read_string(track, "target", "rotation");
			if (target != "rotation" && target != "translation" && target != "scale")
			{
				errors.push_back("Piste " + godot::String::num_int64(t + 1) + " : cible inconnue.");
			}
			if (read_string(track, "node").empty())
			{
				errors.push_back("Piste " + godot::String::num_int64(t + 1) + " : nœud manquant.");
			}
			if (target == "rotation" && read_string(track, "slot").empty())
			{
				errors.push_back("Piste " + godot::String::num_int64(t + 1) + " : slot d'articulation manquant pour la rotation.");
			}
			if (!track.has("keys") || godot::Array(track["keys"]).is_empty())
			{
				errors.push_back("Piste " + godot::String::num_int64(t + 1) + " : aucune clé.");
				continue;
			}
			const godot::Array keys = track["keys"];
			for (int64_t k = 0; k < keys.size(); ++k)
			{
				if (keys[k].get_type() != godot::Variant::DICTIONARY)
				{
					errors.push_back("Piste " + godot::String::num_int64(t + 1) + ", clé " + godot::String::num_int64(k + 1) + " : dictionnaire attendu.");
					continue;
				}
				const godot::Dictionary key = keys[k];
				const float time = read_float(key, "time", 0.0f);
				if (!std::isfinite(time) || time < 0.0f)
				{
					errors.push_back("Piste " + godot::String::num_int64(t + 1) + ", clé " + godot::String::num_int64(k + 1) + " : temps invalide.");
				}
				const Vector3 value = read_vec(key, "value", Vector3(0, 0, 0));
				if (!finite_vec(value))
				{
					errors.push_back("Piste " + godot::String::num_int64(t + 1) + ", clé " + godot::String::num_int64(k + 1) + " : valeur invalide.");
				}
				const std::string interpolation = read_string(key, "interpolation", "linear");
				if (interpolation != "linear" && interpolation != "step" && interpolation != "quadratic" && interpolation != "cubic" && interpolation != "logarithmic")
				{
					errors.push_back("Piste " + godot::String::num_int64(t + 1) + ", clé " + godot::String::num_int64(k + 1) + " : interpolation inconnue.");
				}
			}
		}
		return errors;
	}
}
