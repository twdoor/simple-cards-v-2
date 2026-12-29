## A lightweight 3D card mesh that renders existing [CardLayout] faces via a shared
## offscreen atlas baker.
##
## Holds no runtime [SubViewport] or [CardLayout] children, so you can attach it under
## any 3D parent ([Node3D], [RigidBody3D], [Area3D], [CharacterBody3D], etc.) and
## keep full control over physics, input, and game rules.
## Unfinished faces are requested again on scene re-entry or after the baker clears its cache.
@tool @icon("res://addons/simple_cards/card_3d/icon_card_mesh_3d.png")
class_name CardMesh3D extends MeshInstance3D

## Emitted when [member card_data] is set.
signal card_data_changed(new_data: CardResource)
## Emitted after both front and back faces are baked and applied to the mesh.
signal faces_baked()

## Physical orientation of the generated card mesh.
enum CardOrientation {
	## Stands upright in the XY plane with the front face pointing toward +Z.
	VERTICAL = CardMeshGeometry.CardOrientation.VERTICAL,
	## Lies flat in the XZ plane with the front face pointing toward +Y.
	HORIZONTAL = CardMeshGeometry.CardOrientation.HORIZONTAL,
}

## Texture filtering applied when sampling the baked card atlas.
enum TextureFilterMode {
	## Crisp pixel-art filtering with mipmaps.
	NEAREST_MIPMAP,
	## Smooth bilinear filtering with mipmaps.
	LINEAR_MIPMAP,
}

const DEFAULT_LOGICAL_SIZE := Vector2i(80, 112)

## Holds the reference to the card resource.
@export var card_data: CardResource:
	set(value):
		card_data = value
		card_data_changed.emit(value)
		if is_node_ready():
			if Engine.is_editor_hint():
				_editor_refresh_preview()
			else:
				_request_faces()

## Front face layout ID. Resolved to [code]CardGlobal.def_front_layout[/code] if empty at runtime.
@export var front_layout_name: StringName = &"":
	set(value):
		if front_layout_name == value:
			return
		front_layout_name = value
		if is_node_ready():
			if Engine.is_editor_hint():
				_editor_refresh_preview()
			else:
				_request_faces()

## Back face layout ID. Resolved to [code]CardGlobal.def_back_layout[/code] if empty at runtime.
@export var back_layout_name: StringName = &"":
	set(value):
		if back_layout_name == value:
			return
		back_layout_name = value
		if is_node_ready():
			if Engine.is_editor_hint():
				_editor_refresh_preview()
			else:
				_request_faces()

@export_group("Card Geometry")
## Card plane orientation. [constant CardOrientation.VERTICAL] faces +Z;
## [constant CardOrientation.HORIZONTAL] lies flat facing +Y.
@export var orientation: CardOrientation = CardOrientation.VERTICAL:
	set(value):
		if orientation == value:
			return
		orientation = value
		_on_geometry_changed()

## Physical width of the card in meters. Height is derived from the front layout's aspect ratio.
@export_range(0.05, 10.0, 0.01, "suffix:m") var card_width: float = 0.63:
	set(value):
		var clamped := maxf(value, 0.01)
		if is_equal_approx(card_width, clamped):
			return
		card_width = clamped
		_on_geometry_changed()

## Physical thickness of the card in meters. [code]0[/code] generates a flat double-sided card.
@export_range(0.0, 0.2, 0.001, "suffix:m") var thickness: float = 0.012:
	set(value):
		var clamped := maxf(value, 0.0)
		if is_equal_approx(thickness, clamped):
			return
		thickness = clamped
		_on_geometry_changed()

## Rounded corner radius in meters. [code]-1[/code] automatically matches the front layout's
## rounded corners; [code]0[/code] produces sharp corners.
@export_range(-1.0, 0.5, 0.001, "suffix:m") var corner_radius: float = -1.0:
	set(value):
		var clamped := -1.0 if value < 0.0 else value
		if is_equal_approx(corner_radius, clamped):
			return
		corner_radius = clamped
		_on_geometry_changed()

## Subdivision segments per rounded corner.
@export_range(1, 16, 1) var corner_segments: int = 8:
	set(value):
		var clamped := maxi(value, 1)
		if corner_segments == clamped:
			return
		corner_segments = clamped
		_on_geometry_changed()

@export_group("Card Appearance")
## Texture filter used when sampling baked faces in 3D.
@export var texture_filter: TextureFilterMode = TextureFilterMode.NEAREST_MIPMAP:
	set(value):
		if texture_filter == value:
			return
		texture_filter = value
		_on_appearance_changed()

## Resolution multiplier when rasterizing [CardLayout] faces into the atlas.
@export_range(0.25, 4.0, 0.25) var render_scale: float = 2.0:
	set(value):
		var clamped := clampf(value, 0.25, 4.0)
		if is_equal_approx(render_scale, clamped):
			return
		render_scale = clamped
		if is_node_ready():
			if Engine.is_editor_hint():
				_editor_refresh_preview()
			else:
				_request_faces()

## If [code]false[/code], disables 2D shader passes on viewport-based layouts when baking
## (recommended for 3D, so 2D fake-perspective hover shaders do not distort the baked face).
@export var bake_2d_shaders: bool = false:
	set(value):
		if bake_2d_shaders == value:
			return
		bake_2d_shaders = value
		if is_node_ready():
			if Engine.is_editor_hint():
				_editor_refresh_preview()
			else:
				_request_faces()

## Color of the card stock rim when [member thickness] is greater than zero.
@export var edge_color: Color = Color(0.92, 0.90, 0.86, 1.0):
	set(value):
		if edge_color == value:
			return
		edge_color = value
		_on_appearance_changed()

## Surface roughness of the built-in card material.
@export_range(0.0, 1.0, 0.01) var roughness: float = 0.45:
	set(value):
		var clamped := clampf(value, 0.0, 1.0)
		if is_equal_approx(roughness, clamped):
			return
		roughness = clamped
		_on_appearance_changed()

## Surface metallic factor of the built-in card material.
@export_range(0.0, 1.0, 0.01) var metallic: float = 0.0:
	set(value):
		var clamped := clampf(value, 0.0, 1.0)
		if is_equal_approx(metallic, clamped):
			return
		metallic = clamped
		_on_appearance_changed()

## Alpha cutout threshold for transparent card borders and rounded corners.
@export_range(0.0, 1.0, 0.01) var alpha_scissor: float = 0.5:
	set(value):
		var clamped := clampf(value, 0.0, 1.0)
		if is_equal_approx(alpha_scissor, clamped):
			return
		alpha_scissor = clamped
		_on_appearance_changed()

## If [code]true[/code], passes [member card_data] to the back layout so each card can render a
## unique back face. Leave [code]false[/code] so all cards with the same back layout share one
## baked atlas slot.
@export var back_uses_card_data: bool = false:
	set(value):
		if back_uses_card_data == value:
			return
		back_uses_card_data = value
		if is_node_ready():
			if Engine.is_editor_hint():
				_editor_refresh_preview()
			else:
				_request_faces()

## Optional custom spatial [ShaderMaterial]. Duplicated per card at runtime and automatically
## fed [code]front_atlas_texture[/code], [code]back_atlas_texture[/code], [code]front_uv_rect[/code],
## and [code]back_uv_rect[/code].
@export var custom_material: ShaderMaterial:
	set(value):
		if custom_material == value:
			return
		custom_material = value
		_custom_material_instance = null
		_on_appearance_changed()

## Optional explicit [CardAtlasBaker]. If [code]null[/code], uses [method CardGlobal.get_atlas_baker].
var atlas_baker: CardAtlasBaker = null

var _logical_size: Vector2i = DEFAULT_LOGICAL_SIZE
var _detected_corner_ratio: float = 0.0
var _front_entry: CardAtlasBaker.AtlasEntry = null
var _back_entry: CardAtlasBaker.AtlasEntry = null
var _active_baker: CardAtlasBaker
var _custom_material_instance: ShaderMaterial = null
var _request_gen: int = 0
var _baked: bool = false
var _editor_preview: RefCounted = null
var _editor_preview_pending := false


func _validate_property(property: Dictionary) -> void:
	if property.name == "front_layout_name" or property.name == "back_layout_name":
		var options: String = ",".join(LayoutID.get_all())
		property.hint = PROPERTY_HINT_ENUM
		property.hint_string = options
	elif property.name in ["mesh", "material_override", "skin", "skeleton"] or property.name.begins_with("surface_material_override/"):
		# Generated geometry and baked materials belong to CardMesh3D and must not serialize into .tscn files.
		property.usage &= ~(PROPERTY_USAGE_STORAGE | PROPERTY_USAGE_EDITOR)


func _init(card_resource: CardResource = null) -> void:
	if card_resource:
		card_data = card_resource


func _enter_tree() -> void:
	if not is_node_ready():
		return
	if Engine.is_editor_hint():
		_editor_refresh_preview()
	elif not _baked:
		_request_faces()


func _ready() -> void:
	if Engine.is_editor_hint():
		_editor_refresh_preview()
		return
	_rebuild_mesh()
	_request_faces()


func _exit_tree() -> void:
	_request_gen += 1
	_stop_waiting_for_bake()
	if is_instance_valid(_active_baker):
		_active_baker._schedule_cache_trim()
	if _editor_preview:
		_editor_preview.clear(self)
		_editor_preview = null


## Sets the front or back layout ID and requests a re-bake.
func set_layout(new_layout_name: String, is_front: bool = true) -> void:
	if is_front:
		front_layout_name = StringName(new_layout_name)
	else:
		back_layout_name = StringName(new_layout_name)


## Re-bakes both faces after mutating properties on [member card_data] in place.
func refresh_layout(force_rebake: bool = false) -> void:
	if Engine.is_editor_hint():
		_editor_refresh_preview()
		return
	if is_node_ready():
		_request_faces(force_rebake)


## Returns the physical card width and height in meters.
func get_card_size_3d() -> Vector2:
	var aspect := float(_logical_size.y) / float(maxi(_logical_size.x, 1))
	return Vector2(card_width, card_width * aspect)


## Returns [code]true[/code] once both faces have been baked and applied.
func is_baked() -> bool:
	return _baked


## Returns the front face UV rect in its atlas page (xy = origin, zw = size).
func get_front_uv_rect() -> Vector4:
	return _front_entry.uv_rect if _front_entry else Vector4(0.0, 0.0, 1.0, 1.0)


## Returns the back face UV rect in its atlas page (xy = origin, zw = size).
func get_back_uv_rect() -> Vector4:
	return _back_entry.uv_rect if _back_entry else Vector4(0.0, 0.0, 1.0, 1.0)


## Returns the [ShaderMaterial] currently applied to this card mesh.
func get_card_material() -> ShaderMaterial:
	return material_override as ShaderMaterial


func _get_baker() -> CardAtlasBaker:
	if is_instance_valid(atlas_baker):
		return atlas_baker
	return CardGlobal.get_atlas_baker()


func _resolve_front_layout_id() -> StringName:
	var requested := front_layout_name
	if requested.is_empty() and card_data and not card_data.front_layout_name.is_empty():
		if CardGlobal.has_layout(card_data.front_layout_name):
			requested = card_data.front_layout_name
	return CardGlobal.resolve_layout_id(requested, CardGlobal.def_front_layout)


func _resolve_back_layout_id() -> StringName:
	var requested := back_layout_name
	if requested.is_empty() and card_data and not card_data.back_layout_name.is_empty():
		if CardGlobal.has_layout(card_data.back_layout_name):
			requested = card_data.back_layout_name
	return CardGlobal.resolve_layout_id(requested, CardGlobal.def_back_layout)


func _request_faces(force_rebake: bool = false) -> void:
	if Engine.is_editor_hint():
		return
	_baked = false
	if not is_inside_tree():
		return
	var baker := _get_baker()
	if not is_instance_valid(baker):
		return

	_stop_waiting_for_bake()
	_active_baker = baker
	_request_gen += 1
	var gen := _request_gen
	_front_entry = null
	_back_entry = null

	var front_id := _resolve_front_layout_id()
	var back_id := _resolve_back_layout_id()

	var back_resource: CardResource = card_data if back_uses_card_data else null

	baker.request_face(front_id, card_data, render_scale, bake_2d_shaders, func(entry: CardAtlasBaker.AtlasEntry) -> void:
		if not is_instance_valid(self) or not is_inside_tree() or gen != _request_gen:
			return
		_front_entry = entry
		_try_apply_baked_faces()
	, force_rebake)

	baker.request_face(back_id, back_resource, render_scale, bake_2d_shaders, func(entry: CardAtlasBaker.AtlasEntry) -> void:
		if not is_instance_valid(self) or not is_inside_tree() or gen != _request_gen:
			return
		_back_entry = entry
		_try_apply_baked_faces()
	, force_rebake)

	if not _baked and gen == _request_gen:
		baker.cache_cleared.connect(_retry_cancelled_bake.bind(gen), CONNECT_ONE_SHOT | CONNECT_DEFERRED)


func _stop_waiting_for_bake() -> void:
	if is_instance_valid(_active_baker) and _active_baker.cache_cleared.is_connected(_retry_cancelled_bake):
		_active_baker.cache_cleared.disconnect(_retry_cancelled_bake)


func _retry_cancelled_bake(gen: int) -> void:
	if gen == _request_gen and is_inside_tree() and not is_queued_for_deletion():
		_request_faces()


func _try_apply_baked_faces() -> void:
	if not _front_entry or not _back_entry:
		return
	_stop_waiting_for_bake()
	var geometry_dirty := false
	if _front_entry.logical_size != Vector2i.ZERO and _front_entry.logical_size != _logical_size:
		_logical_size = _front_entry.logical_size
		geometry_dirty = true
	if not is_equal_approx(_front_entry.corner_radius_ratio, _detected_corner_ratio):
		_detected_corner_ratio = _front_entry.corner_radius_ratio
		if corner_radius < 0.0:
			geometry_dirty = true
	if geometry_dirty:
		_rebuild_mesh()
	_apply_material()
	_baked = true
	faces_baked.emit()


## Returns the effective rounded corner radius in meters (resolved from auto-detection when negative).
func get_effective_corner_radius() -> float:
	if corner_radius >= 0.0:
		return corner_radius
	return card_width * _detected_corner_ratio


func _rebuild_mesh() -> void:
	if Engine.is_editor_hint():
		return
	mesh = CardMeshGeometry.get_or_build(
		get_card_size_3d(),
		thickness,
		get_effective_corner_radius(),
		corner_segments,
		orientation as CardMeshGeometry.CardOrientation
	)


func _apply_material() -> void:
	if Engine.is_editor_hint() or not _front_entry or not _back_entry:
		return
	var solid_faces := thickness > 0.0
	if custom_material:
		if not _custom_material_instance:
			_custom_material_instance = custom_material.duplicate() as ShaderMaterial
		_custom_material_instance.set_shader_parameter("front_atlas_texture", _front_entry.page.texture)
		_custom_material_instance.set_shader_parameter("back_atlas_texture", _back_entry.page.texture)
		_custom_material_instance.set_shader_parameter("front_uv_rect", _front_entry.uv_rect)
		_custom_material_instance.set_shader_parameter("back_uv_rect", _back_entry.uv_rect)
		_custom_material_instance.set_shader_parameter("solid_faces", solid_faces)
		_custom_material_instance.set_meta(&"_simple_cards_faces", [_front_entry, _back_entry])
		material_override = _custom_material_instance
		return

	var baker := _get_baker()
	if not is_instance_valid(baker):
		return
	material_override = baker.get_shared_material(
		_front_entry,
		_back_entry,
		texture_filter == TextureFilterMode.LINEAR_MIPMAP,
		edge_color,
		roughness,
		metallic,
		alpha_scissor,
		solid_faces
	)


func _on_geometry_changed() -> void:
	if not is_node_ready():
		return
	if Engine.is_editor_hint():
		_editor_refresh_preview()
	else:
		_rebuild_mesh()
		_apply_material()


func _on_appearance_changed() -> void:
	if not is_node_ready():
		return
	if Engine.is_editor_hint():
		_editor_refresh_preview()
	else:
		_apply_material()


func _editor_refresh_preview() -> void:
	# On scene re-entry the card is ready, but new layout children are not.
	# Wait for tree propagation and combine inspector edits in the same frame.
	if _editor_preview_pending or not is_inside_tree():
		return
	_editor_preview_pending = true
	_update_editor_preview.call_deferred()


func _update_editor_preview() -> void:
	_editor_preview_pending = false
	if not is_inside_tree():
		return
	if not _editor_preview:
		_editor_preview = load("res://addons/simple_cards/editor/card_mesh_3d_editor_preview.gd").new()
	_editor_preview.update(self)
