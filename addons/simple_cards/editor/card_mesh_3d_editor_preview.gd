## Editor-only 3D preview helper for CardMesh3D.
## Assigns the procedural mesh and baked preview material directly onto CardMesh3D
## (whose mesh and material_override properties strip PROPERTY_USAGE_STORAGE) so
## the MeshInstance3D configuration warning stays clear without saving generated
## assets into .tscn files.
@tool
extends RefCounted

const SHADER_NEAREST := preload("res://addons/simple_cards/card_3d/shaders/card_face_3d_nearest.gdshader")
const SHADER_LINEAR := preload("res://addons/simple_cards/card_3d/shaders/card_face_3d_linear.gdshader")
const CARD_EDITOR_PREVIEW := preload("res://addons/simple_cards/editor/card_editor_preview.gd")

var _preview_viewport: SubViewport = null
var _gen: int = 0


func update(card: CardMesh3D) -> void:
	if not is_instance_valid(card) or not card.is_inside_tree():
		return
	_gen += 1
	var gen := _gen
	_clear_viewport(card)

	var front_id := card.front_layout_name
	if front_id.is_empty() and card.card_data and not card.card_data.front_layout_name.is_empty():
		front_id = card.card_data.front_layout_name
	if front_id.is_empty():
		front_id = LayoutID.DEFAULT

	var back_id := card.back_layout_name
	if back_id.is_empty() and card.card_data and not card.card_data.back_layout_name.is_empty():
		back_id = card.card_data.back_layout_name
	if back_id.is_empty():
		back_id = LayoutID.DEFAULT_BACK

	var front_layout := _create_layout(front_id, LayoutID.DEFAULT)
	var back_layout := _create_layout(back_id, LayoutID.DEFAULT_BACK)

	var logical_size := Vector2i(80, 112)
	if front_layout:
		logical_size = Vector2i(CARD_EDITOR_PREVIEW.get_layout_size(front_layout).round())
	card._logical_size = logical_size

	card.mesh = CardMeshGeometry.get_or_build(
		card.get_card_size_3d(),
		card.thickness,
		card.get_effective_corner_radius(),
		card.corner_segments,
		card.orientation as CardMeshGeometry.CardOrientation
	)
	card.update_configuration_warnings()

	if DisplayServer.get_name() == "headless" or (not front_layout and not back_layout):
		if front_layout:
			front_layout.free()
		if back_layout:
			back_layout.free()
		return

	_bake_preview_async(card, front_layout, back_layout, logical_size, gen)


func clear(card: CardMesh3D) -> void:
	_gen += 1
	_clear_viewport(card)
	if is_instance_valid(card):
		card.mesh = null
		card.material_override = null


func _clear_viewport(card: CardMesh3D) -> void:
	if is_instance_valid(_preview_viewport):
		if is_instance_valid(card) and _preview_viewport.get_parent() == card:
			card.remove_child(_preview_viewport)
		_preview_viewport.queue_free()
		_preview_viewport = null


func _bake_preview_async(
	card: CardMesh3D,
	front_layout: CardLayout,
	back_layout: CardLayout,
	logical_size: Vector2i,
	gen: int
) -> void:
	# Front and back share one horizontal preview texture.
	var pad := 2
	var limit := CardAtlasBaker.DEFAULT_MAX_TEXTURE_SIZE
	var available := Vector2i(limit / 2 - 2 * pad, limit - 2 * pad)
	var scale := CardAtlasBaker._fit_render_scale(logical_size, card.render_scale, available)
	var cell_px := Vector2i((Vector2(logical_size) * scale).round()).max(Vector2i(2, 2))
	var stride_x := cell_px.x + pad * 2
	var vp_size := Vector2i(stride_x * 2, cell_px.y + pad * 2)

	var vp := SubViewport.new()
	vp.name = "_CardMesh3DEditorBakeVP"
	vp.size = vp_size
	vp.disable_3d = true
	vp.transparent_bg = true
	vp.gui_disable_input = true
	vp.handle_input_locally = false
	vp.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	card.add_child(vp, false, Node.INTERNAL_MODE_BACK)
	_preview_viewport = vp

	var root := Control.new()
	root.size = Vector2(vp_size)
	vp.add_child(root)

	var has_vp_layout := false
	var layouts := [front_layout, back_layout]
	var resources := [card.card_data, card.card_data if card.back_uses_card_data else null]

	for i in 2:
		var layout: CardLayout = layouts[i]
		if not layout:
			continue
		var holder := Control.new()
		holder.position = Vector2(i * stride_x + pad, pad)
		holder.scale = Vector2(scale, scale)
		holder.size = Vector2(logical_size)
		holder.clip_contents = true
		root.add_child(holder)

		var script = layout.get_script()
		if script and script.is_tool() and layout.has_method("set_capture_size_limit"):
			layout.call("set_capture_size_limit", limit)
		holder.add_child(layout)
		if script and script.is_tool():
			layout.setup(null, resources[i])
			if layout.has_node("SubViewport") and layout.has_method("set_shader_enabled"):
				has_vp_layout = true
				if not card.bake_2d_shaders:
					var stack = layout.get("shader_stack")
					if stack is Array:
						for s_i in stack.size():
							layout.call("set_shader_enabled", s_i, false)
				layout.set("render_scale", scale)
				layout.set("live_source", false)
				layout.set("live_effects", false)
		layout.size = Vector2(logical_size)
		layout.position = Vector2.ZERO

	var wait_frames := 3 if has_vp_layout else 1
	for _f in wait_frames:
		await RenderingServer.frame_post_draw
		if gen != _gen or not is_instance_valid(card) or not card.is_inside_tree():
			_clear_viewport(card)
			return

	var img := vp.get_texture().get_image()
	_clear_viewport(card)

	if not img or gen != _gen or not is_instance_valid(card) or not card.is_inside_tree():
		return

	var front_px := Rect2i(pad, pad, cell_px.x, cell_px.y)
	var back_px := Rect2i(stride_x + pad, pad, cell_px.x, cell_px.y)
	card._detected_corner_ratio = CardAtlasBaker.detect_corner_radius_ratio(img, front_px)
	CardAtlasBaker.extrude_cell_padding(img, front_px, pad)
	CardAtlasBaker.extrude_cell_padding(img, back_px, pad)

	card.mesh = CardMeshGeometry.get_or_build(
		card.get_card_size_3d(),
		card.thickness,
		card.get_effective_corner_radius(),
		card.corner_segments,
		card.orientation as CardMeshGeometry.CardOrientation
	)

	img.generate_mipmaps()
	var tex := ImageTexture.create_from_image(img)
	var front_rect := Vector4(
		(float(pad) + 0.5) / float(vp_size.x),
		(float(pad) + 0.5) / float(vp_size.y),
		maxf(float(cell_px.x) - 1.0, 1.0) / float(vp_size.x),
		maxf(float(cell_px.y) - 1.0, 1.0) / float(vp_size.y)
	)
	var back_rect := Vector4(
		(float(stride_x + pad) + 0.5) / float(vp_size.x),
		(float(pad) + 0.5) / float(vp_size.y),
		maxf(float(cell_px.x) - 1.0, 1.0) / float(vp_size.x),
		maxf(float(cell_px.y) - 1.0, 1.0) / float(vp_size.y)
	)

	var solid_faces := card.thickness > 0.0
	var mat: ShaderMaterial
	if card.custom_material:
		mat = card.custom_material.duplicate() as ShaderMaterial
	else:
		mat = ShaderMaterial.new()
		mat.shader = SHADER_LINEAR if card.texture_filter == CardMesh3D.TextureFilterMode.LINEAR_MIPMAP else SHADER_NEAREST
		mat.set_shader_parameter("edge_color", card.edge_color)
		mat.set_shader_parameter("roughness_value", card.roughness)
		mat.set_shader_parameter("metallic_value", card.metallic)
		mat.set_shader_parameter("alpha_scissor", card.alpha_scissor)

	mat.set_shader_parameter("solid_faces", solid_faces)
	mat.set_shader_parameter("front_atlas_texture", tex)
	mat.set_shader_parameter("back_atlas_texture", tex)
	mat.set_shader_parameter("front_uv_rect", front_rect)
	mat.set_shader_parameter("back_uv_rect", back_rect)
	card.material_override = mat
	card.update_configuration_warnings()


static func _create_layout(layout_id: StringName, fallback_id: StringName) -> CardLayout:
	var cache := LayoutCache.new()
	var path := cache.get_layout_path(layout_id, fallback_id)
	if not ResourceLoader.exists(path):
		return null
	var scene = load(path)
	if not scene is PackedScene:
		return null
	var instance = scene.instantiate()
	if not instance is CardLayout:
		instance.free()
		return null
	return instance
