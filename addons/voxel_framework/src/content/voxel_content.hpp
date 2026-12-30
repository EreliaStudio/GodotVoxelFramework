#pragma once

#include <cstdint>
#include <string>
#include <vector>

#include <godot_cpp/classes/array_mesh.hpp>
#include <godot_cpp/classes/concave_polygon_shape3d.hpp>
#include <godot_cpp/classes/resource.hpp>
#include <godot_cpp/classes/standard_material3d.hpp>
#include <godot_cpp/classes/texture2d.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_string_array.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>

#include "voxel_mesh.hpp"
#include "voxel_csg.hpp"

namespace vx
{
	class VoxelShape : public godot::Resource
	{
		GDCLASS(VoxelShape, godot::Resource)

	private:
		godot::PackedStringArray _slots;
		godot::Array _polygons;

		[[nodiscard]] std::vector<CsgPolygon> _csg_polygons() const;
		void _set_csg_polygons(const std::vector<CsgPolygon> &polygons);
		void _register_slots(const std::vector<CsgPolygon> &polygons);

	protected:
		static void _bind_methods();

	public:
		VoxelShape() = default;

		void set_slots(const godot::PackedStringArray &slots);
		[[nodiscard]] godot::PackedStringArray get_slots() const;
		void set_polygons(const godot::Array &polygons);
		[[nodiscard]] godot::Array get_polygons() const;

		void clear();
		void make_box(float size = 1.0f);
		[[nodiscard]] int polygon_count() const;
		[[nodiscard]] godot::Dictionary get_polygon(int index) const;
		[[nodiscard]] godot::Dictionary get_shape_data() const;
		void set_shape_data(const godot::Dictionary &data);
		[[nodiscard]] godot::Array validate() const;
		[[nodiscard]] godot::Ref<godot::ArrayMesh> build_preview_mesh() const;
		[[nodiscard]] godot::Vector3 face_centroid(int index) const;
		[[nodiscard]] godot::Vector3 face_normal(int index) const;
		[[nodiscard]] godot::String extrude_face(int index, float depth);
		[[nodiscard]] godot::String extrude_profile(int face_index, const godot::PackedVector3Array &profile, float depth);
		[[nodiscard]] godot::String add_box(const godot::Vector3 &minimum, const godot::Vector3 &maximum);
		[[nodiscard]] godot::String subtract_box(const godot::Vector3 &minimum, const godot::Vector3 &maximum);
		[[nodiscard]] bool is_full_cube() const;
		[[nodiscard]] bool point_inside(const godot::Vector3 &point) const;
		[[nodiscard]] godot::Array get_shells() const;
		[[nodiscard]] godot::Dictionary get_mesh_info() const;

		[[nodiscard]] std::vector<godot::Vector3> polygon_positions(int index) const;
		[[nodiscard]] godot::String polygon_slot(int index) const;
		[[nodiscard]] std::vector<CsgPolygon> csg_polygons() const;
	};

	class VoxelDefinition : public godot::Resource
	{
		GDCLASS(VoxelDefinition, godot::Resource)

	private:
		int _registry_id = 0;
		godot::String _display_name = "voxel";
		godot::Ref<VoxelShape> _shape;
		godot::Dictionary _slot_sprites;
		godot::Color _fallback_color{0.72f, 0.78f, 0.88f, 1.0f};
		bool _translucent = false;

	protected:
		static void _bind_methods();

	public:
		void set_registry_id(int id);
		[[nodiscard]] int get_registry_id() const;
		void set_display_name(const godot::String &name);
		[[nodiscard]] godot::String get_display_name() const;
		void set_shape(const godot::Ref<VoxelShape> &shape);
		[[nodiscard]] godot::Ref<VoxelShape> get_shape() const;
		void set_slot_sprites(const godot::Dictionary &sprites);
		[[nodiscard]] godot::Dictionary get_slot_sprites() const;
		void set_fallback_color(const godot::Color &color);
		[[nodiscard]] godot::Color get_fallback_color() const;
		void set_translucent(bool translucent);
		[[nodiscard]] bool get_translucent() const;
	};

	class VoxelRegistry : public godot::Resource
	{
		GDCLASS(VoxelRegistry, godot::Resource)

	private:
		godot::Array _definitions;
		godot::Ref<godot::Texture2D> _atlas_texture;
		godot::Vector2i _atlas_grid{4, 4};

	protected:
		static void _bind_methods();

	public:
		void set_definitions(const godot::Array &definitions);
		[[nodiscard]] godot::Array get_definitions() const;
		void set_atlas_texture(const godot::Ref<godot::Texture2D> &texture);
		[[nodiscard]] godot::Ref<godot::Texture2D> get_atlas_texture() const;
		void set_atlas_grid(const godot::Vector2i &grid);
		[[nodiscard]] godot::Vector2i get_atlas_grid() const;

		void add_definition(const godot::Ref<VoxelDefinition> &definition);
		[[nodiscard]] godot::Ref<VoxelDefinition> get_definition(int registry_id) const;
		[[nodiscard]] godot::PackedInt32Array get_definition_ids() const;
		[[nodiscard]] godot::Array validate() const;

		[[nodiscard]] MeshSpec make_mesh_spec() const;
		[[nodiscard]] godot::Ref<godot::StandardMaterial3D> make_material(bool translucent = false) const;
		[[nodiscard]] godot::Ref<godot::ArrayMesh> build_definition_mesh(const godot::Ref<VoxelDefinition> &definition, int orientation = 0) const;
		// Builds a volume from {size: Vector3i, ids: PackedInt32Array, orientations: PackedByteArray}
		// with optional neighbour volumes {"px","nx","py","ny","pz","nz"} and returns the
		// occlusion-meshed triangle soup and stats for tests/tools.
		[[nodiscard]] godot::Dictionary debug_mesh_volume(const godot::Dictionary &volume_data, const godot::Dictionary &neighbour_volumes = godot::Dictionary()) const;
	};

	[[nodiscard]] godot::Ref<godot::ArrayMesh> mesh_from_arrays(const MeshArrays &arrays, const godot::Ref<godot::Material> &material, bool translucent = false);
	[[nodiscard]] godot::Ref<godot::ConcavePolygonShape3D> collision_from_arrays(const MeshArrays &arrays);
	[[nodiscard]] godot::Ref<godot::StandardMaterial3D> default_shape_material();
	[[nodiscard]] MeshSpec make_default_mesh_spec();
}
