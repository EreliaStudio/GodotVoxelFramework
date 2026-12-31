class_name VoxelUvEditor
extends Control
## Compact 2D UV editor (0..1 square) for a shape face: shows the face polygon in UV space
## with numbered vertices (matching the 3D face overlay) and supports dragging points.

signal uv_changed(index: int, uv: Vector2)
signal point_selected(index: int)

const MARGIN := 16.0
const HIT_RADIUS := 12.0

var uvs: PackedVector2Array = PackedVector2Array()
var selected_index := -1

var _dragging := -1


func _ready() -> void:
	custom_minimum_size = Vector2(206, 206)
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_NONE


func set_uvs(new_uvs: PackedVector2Array, selected: int = -1) -> void:
	uvs = new_uvs.duplicate()
	selected_index = selected
	queue_redraw()


func set_selected(index: int) -> void:
	selected_index = index
	queue_redraw()


func update_point(index: int, uv: Vector2) -> void:
	if index >= 0 and index < uvs.size():
		uvs[index] = Vector2(clampf(uv.x, 0.0, 1.0), clampf(uv.y, 0.0, 1.0))
		queue_redraw()


func _area() -> Rect2:
	var side := maxf(24.0, minf(size.x, size.y) - MARGIN * 2.0)
	var origin := Vector2((size.x - side) * 0.5, (size.y - side) * 0.5)
	return Rect2(origin, Vector2(side, side))


func _uv_to_local(uv: Vector2) -> Vector2:
	var r := _area()
	return Vector2(r.position.x + uv.x * r.size.x, r.position.y + uv.y * r.size.y)


func _local_to_uv(pos: Vector2) -> Vector2:
	var r := _area()
	return Vector2(
		clampf((pos.x - r.position.x) / maxf(1.0, r.size.x), 0.0, 1.0),
		clampf((pos.y - r.position.y) / maxf(1.0, r.size.y), 0.0, 1.0))


func _draw() -> void:
	var r := _area()
	var font := get_theme_default_font()
	draw_rect(r, Color("#0B1526"))
	draw_rect(r, Color("#2A3D5A"), false, 1.0)
	for i in range(1, 4):
		var t := float(i) / 4.0
		var grid_color := Color(1.0, 1.0, 1.0, 0.085)
		draw_line(Vector2(r.position.x + t * r.size.x, r.position.y), Vector2(r.position.x + t * r.size.x, r.end.y), grid_color, 1.0)
		draw_line(Vector2(r.position.x, r.position.y + t * r.size.y), Vector2(r.end.x, r.position.y + t * r.size.y), grid_color, 1.0)
	if font != null:
		draw_string(font, Vector2(r.position.x, r.end.y + 13.0), "U  0 → 1", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(0.55, 0.66, 0.82))
		draw_string(font, Vector2(r.position.x, r.position.y - 4.0), "V  0 → 1", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(0.55, 0.66, 0.82))
	if uvs.size() >= 2:
		for i in uvs.size():
			var a := _uv_to_local(uvs[i])
			var b := _uv_to_local(uvs[(i + 1) % uvs.size()])
			draw_line(a, b, Color(0.25, 0.75, 1.0, 0.65), 1.5, true)
	if uvs.size() >= 3:
		var poly := PackedVector2Array()
		for uv in uvs:
			poly.append(_uv_to_local(uv))
		var indices := Geometry2D.triangulate_polygon(poly)
		if not indices.is_empty():
			var fill := Color(0.22, 0.74, 1.0, 0.10)
			for i in range(0, indices.size(), 3):
				draw_colored_polygon(PackedVector2Array([poly[indices[i]], poly[indices[i + 1]], poly[indices[i + 2]]]), fill)
	for i in uvs.size():
		var pos := _uv_to_local(uvs[i])
		var selected := i == selected_index
		var color := Color("#FDE68A") if selected else Color("#7DD3FC")
		draw_circle(pos, 7.0, Color("#061120"))
		draw_circle(pos, 5.0 if not selected else 6.0, color)
		if selected:
			draw_arc(pos, 10.0, 0.0, TAU, 24, Color("#FDE68A"), 2.0, true)
		if font != null:
			var label_offset := Vector2(9.0, -7.0)
			if uvs[i].y < 0.12:
				label_offset.y = 15.0
			elif uvs[i].y > 0.88:
				label_offset.y = -7.0
			if uvs[i].x > 0.88:
				label_offset.x = -19.0
			draw_string(font, pos + label_offset, str(i + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("#EAF6FF") if not selected else Color("#FDE68A"))


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if mb.pressed:
			var best := -1
			var best_dist := HIT_RADIUS
			for i in uvs.size():
				var dist := _uv_to_local(uvs[i]).distance_to(mb.position)
				if dist <= best_dist:
					best_dist = dist
					best = i
			if best >= 0:
				selected_index = best
				_dragging = best
				emit_signal("point_selected", best)
				queue_redraw()
				accept_event()
		else:
			if _dragging >= 0:
				_dragging = -1
				accept_event()
	elif event is InputEventMouseMotion and _dragging >= 0:
		var mm := event as InputEventMouseMotion
		var uv := _local_to_uv(mm.position)
		uvs[_dragging] = uv
		emit_signal("uv_changed", _dragging, uv)
		queue_redraw()
		accept_event()
