## Runtime autoload for shared card state and layout lookup. Access as CardGlobal.
extends Control


## Emitted when a card starts being held/dragged.
signal holding_card(card: Card)
## Emitted when a card stops being held/dragged.
signal dropped_card
## Emitted when layouts have been loaded.
signal layouts_loaded
## Emitted when a layout is registered.
signal layout_registered(layout_id: StringName)
## Emitted when a layout is unregistered.
signal layout_unregistered(layout_id: StringName)
## Emitted when layouts are refreshed.
signal layouts_refreshed()


const DEFAULT_LAYOUT = "res://addons/simple_cards/card/card_layout/default_card_layout.tscn"
const DEFAULT_BACK_LAYOUT = "res://addons/simple_cards/card/card_layout/default_card_back_layout.tscn"
const CACHE_PATH = "res://addons/simple_cards/editor/layout_cache.json"

## Default front layout ID used when a card does not specify one.
var def_front_layout: StringName = LayoutID.DEFAULT:
	set(value):
		if value.is_empty() or has_layout(value):
			def_front_layout = value
		else:
			push_warning("CardGlobal: Layout ID '%s' not found" % value)

## Default back layout ID used when a card does not specify one.
var def_back_layout: StringName = LayoutID.DEFAULT_BACK:
	set(value):
		if value.is_empty() or has_layout(value):
			def_back_layout = value
		else:
			push_warning("CardGlobal: Layout ID '%s' not found" % value)

## Dictionary: {layout_id: path} - All enabled layouts.
var _layout_paths: Dictionary = {}
## Dictionary: {layout_id: tags} - Tags for each layout.
var _layout_tags: Dictionary = {}
## Dictionary: {tag: [layout_ids]} - Layouts grouped by tags.
var _layouts_by_tag: Dictionary = {}

## Counter used by [Card] to assign a unique default node name to each new instance.
var card_index: int
## Currently held/dragged [Card], or [code]null[/code] when idle.
## Setting this starts or ends centralized drag hover and drop tracking.
var current_held_item: Card = null:
	set(value):
		var previous: Card = current_held_item if is_instance_valid(current_held_item) else null
		var was_dragging := _is_dragging
		if value == null and not was_dragging:
			current_held_item = null
			return
		if value != null and was_dragging and previous == value:
			return
		current_held_item = value
		if value:
			if was_dragging:
				_clear_hovered_target(previous)
			_is_dragging = true
			_begin_drag(value)
			holding_card.emit(value)
		else:
			_is_dragging = false
			_end_drag(previous)
			dropped_card.emit()
			_last_drop_target = null

var _is_dragging: bool = false
var _drop_targets: Array[Control] = []
var _hovered_drop_target: Control = null
var _last_drop_target: Control = null
var _drag_source: Node = null
var _drop_suppressed: bool = false
var _cursor_override: Variant = null

var rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _atlas_baker: CardAtlasBaker = null


## Global function to get cursor position.
func get_cursor_position() -> Vector2:
	if _cursor_override is Vector2:
		return _cursor_override
	return get_global_mouse_position()


func get_local_cursor_position(node: Node) -> Vector2:
	if _cursor_override is Vector2 and node is CanvasItem:
		return (node as CanvasItem).get_global_transform_with_canvas().affine_inverse() * (_cursor_override as Vector2)
	return node.get_local_mouse_position()


func _init() -> void:
	_load_layouts_from_cache()


func _ready() -> void:
	set_process(false)


func _process(_delta: float) -> void:
	if not _is_dragging or not is_instance_valid(current_held_item) or not current_held_item.is_inside_tree():
		_cancel_drag()
		return
	_update_drag_hover(current_held_item)


func _register_drop_target(target: Control) -> void:
	if is_instance_valid(target) and not _drop_targets.has(target):
		_drop_targets.append(target)


func _unregister_drop_target(target: Control) -> void:
	_drop_targets.erase(target)
	if _hovered_drop_target == target:
		_hovered_drop_target = null
		if is_instance_valid(target) and is_instance_valid(current_held_item):
			target._on_drag_exited(current_held_item)


func _cancel_drag() -> void:
	if not _is_dragging:
		set_process(false)
		_drag_source = null
		_hovered_drop_target = null
		_last_drop_target = null
		return
	_drop_suppressed = true
	current_held_item = null


func _begin_drag(card: Card) -> void:
	_drag_source = card.get_parent()
	_hovered_drop_target = null
	_last_drop_target = null
	set_process(true)


func _clear_hovered_target(card: Card) -> void:
	var prev := _hovered_drop_target
	_hovered_drop_target = null
	if is_instance_valid(prev) and is_instance_valid(card):
		prev._on_drag_exited(card)


func _end_drag(card: Card) -> void:
	set_process(false)
	var source := _drag_source
	_drag_source = null
	var suppressed := _drop_suppressed
	_drop_suppressed = false
	if suppressed or not is_instance_valid(card) or not card.is_inside_tree():
		_last_drop_target = null
		_clear_hovered_target(card)
		return
	_update_drag_hover(card)
	var target := _hovered_drop_target
	_hovered_drop_target = null
	_last_drop_target = target
	if is_instance_valid(target) and card.get_parent() == source:
		target._on_drag_dropped(card, source)


func _update_drag_hover(card: Card) -> void:
	var next_target := _find_topmost_drop_target(card)
	if next_target == _hovered_drop_target:
		return
	var prev_target := _hovered_drop_target
	_hovered_drop_target = next_target
	if is_instance_valid(prev_target):
		prev_target._on_drag_exited(card)
	if is_instance_valid(next_target):
		if _hovered_drop_target != next_target:
			return
		next_target._on_drag_entered(card)


func _find_topmost_drop_target(card: Card) -> Control:
	var card_viewport := card.get_viewport()
	var best: Control = null
	for i in range(_drop_targets.size() - 1, -1, -1):
		var target: Control = _drop_targets[i]
		if not is_instance_valid(target):
			_drop_targets.remove_at(i)
			continue
		if not target.is_inside_tree() or not target.is_visible_in_tree():
			continue
		if target.get_viewport() != card_viewport:
			continue
		if not Rect2(Vector2.ZERO, target.size).has_point(get_local_cursor_position(target)):
			continue
		if best == null or _is_target_above(target, best):
			best = target
	return best


static func _is_target_above(candidate: Control, current_best: Control) -> bool:
	var cand_layer := _get_canvas_layer_order(candidate)
	var best_layer := _get_canvas_layer_order(current_best)
	if cand_layer != best_layer:
		return cand_layer > best_layer
	var cand_z := _get_effective_z_index(candidate)
	var best_z := _get_effective_z_index(current_best)
	if cand_z != best_z:
		return cand_z > best_z
	return _is_drawn_after(candidate, current_best)


static func _get_canvas_layer_order(node: Node) -> int:
	var current: Node = node
	while current != null and not (current is Viewport):
		if current is CanvasLayer:
			return (current as CanvasLayer).layer
		current = current.get_parent()
	return 0


static func _get_effective_z_index(item: CanvasItem) -> int:
	var total := 0
	var current: Node = item
	while current is CanvasItem:
		var ci := current as CanvasItem
		total += ci.z_index
		if not ci.z_as_relative:
			break
		current = current.get_parent()
	return total


static func _is_drawn_after(a: Node, b: Node) -> bool:
	var path_a: Array[Node] = []
	var n: Node = a
	while n != null:
		path_a.append(n)
		n = n.get_parent()
	path_a.reverse()

	var path_b: Array[Node] = []
	n = b
	while n != null:
		path_b.append(n)
		n = n.get_parent()
	path_b.reverse()

	var shared_len := mini(path_a.size(), path_b.size())
	for i in shared_len:
		if path_a[i] != path_b[i]:
			return path_a[i].get_index() > path_b[i].get_index()

	if path_a.size() > path_b.size():
		var child: Node = path_a[path_b.size()]
		return not (child is CanvasItem and (child as CanvasItem).show_behind_parent)
	if path_b.size() > path_a.size():
		var child: Node = path_b[path_a.size()]
		return child is CanvasItem and (child as CanvasItem).show_behind_parent
	return false


## Load layouts from the editor-generated cache file.
func _load_layouts_from_cache() -> void:
	_layout_paths.clear()
	_layout_tags.clear()
	_layouts_by_tag.clear()
	
	if not FileAccess.file_exists(CACHE_PATH):
		_register_default_layouts()
		layouts_loaded.emit()
		return

	var file = FileAccess.open(CACHE_PATH, FileAccess.READ)
	if not file:
		push_warning("CardGlobal: Failed to read layout cache, using defaults only")
		_register_default_layouts()
		layouts_loaded.emit()
		return

	var json = JSON.new()
	var error = json.parse(file.get_as_text())
	if error != OK or not json.data is Dictionary:
		push_warning("CardGlobal: Failed to parse layout cache, using defaults only")
		_register_default_layouts()
		layouts_loaded.emit()
		return
	
	var cache_data: Dictionary = json.data
	
	for path in cache_data.keys():
		var layout_data = cache_data[path]
		var message := LayoutValidation.entry_error(str(path), layout_data)
		if message.is_empty():
			message = LayoutValidation.id_error(layout_data.layout_id, cache_data, str(path))
		if not message.is_empty():
			push_warning("CardGlobal: Skipping invalid layout %s: %s" % [path, message])
			continue
		
		if not layout_data.get("enabled", true):
			continue
		
		var layout_id = layout_data.get("layout_id", "")
		var tags = layout_data.get("tags", [])
		
		if layout_id.is_empty():
			continue
		
		_register_layout_entry(layout_id, path, tags)
	
	_register_default_layouts()
	
	layouts_loaded.emit()


func _register_default_layouts() -> void:
	if "default" not in _layout_paths and ResourceLoader.exists(DEFAULT_LAYOUT):
		_register_layout_entry("default", DEFAULT_LAYOUT, [])

	if "default_back" not in _layout_paths and ResourceLoader.exists(DEFAULT_BACK_LAYOUT):
		_register_layout_entry("default_back", DEFAULT_BACK_LAYOUT, [])


## Register a layout in internal dictionaries.
func _register_layout_entry(layout_id: String, path: String, tags: Array) -> void:
	if not ResourceLoader.exists(path):
		push_warning("CardGlobal: Layout path for '%s' does not exist: %s" % [layout_id, path])
		return
	_layout_paths[layout_id] = path
	_layout_tags[layout_id] = tags
	layout_registered.emit(StringName(layout_id))
	
	for tag in tags:
		if tag not in _layouts_by_tag:
			_layouts_by_tag[tag] = []
		_layouts_by_tag[tag].append(layout_id)


## Returns all available layout IDs.
func get_available_layouts() -> Array[StringName]:
	var result: Array[StringName] = []
	for key in _layout_paths.keys():
		result.append(StringName(key))
	result.sort()
	return result


## Returns true if a layout ID is currently registered and enabled.
func has_layout(layout_id: StringName) -> bool:
	return str(layout_id) in _layout_paths


## Get layouts by tag.
func get_layouts_by_tag(tag: String) -> Array[StringName]:
	var result: Array[StringName] = []
	if tag in _layouts_by_tag:
		for layout_id in _layouts_by_tag[tag]:
			result.append(StringName(layout_id))
	return result


## Get all tags that have layouts.
func get_all_layout_tags() -> Array[String]:
	var result: Array[String] = []
	for tag in _layouts_by_tag.keys():
		result.append(String(tag))
	result.sort()
	return result


## Get tags for a specific layout.
func get_layout_tags(layout_id: StringName) -> Array:
	return _layout_tags.get(str(layout_id), []).duplicate()


## Returns the registered path for a layout ID, with fallback to a face default.
func get_layout_path(layout_id: StringName = &"", fallback_id: StringName = &"") -> String:
	if not layout_id.is_empty() and has_layout(layout_id):
		return _layout_paths[str(layout_id)]

	if not fallback_id.is_empty() and has_layout(fallback_id):
		return _layout_paths[str(fallback_id)]

	if has_layout(def_front_layout):
		return _layout_paths[str(def_front_layout)]

	if fallback_id == LayoutID.DEFAULT_BACK and ResourceLoader.exists(DEFAULT_BACK_LAYOUT):
		return DEFAULT_BACK_LAYOUT

	if ResourceLoader.exists(DEFAULT_LAYOUT):
		return DEFAULT_LAYOUT

	return ""


## Returns the ID that will be used for a requested layout/fallback pair.
func resolve_layout_id(layout_id: StringName = &"", fallback_id: StringName = &"") -> StringName:
	if not layout_id.is_empty() and has_layout(layout_id):
		return layout_id
	if not fallback_id.is_empty() and has_layout(fallback_id):
		return fallback_id
	if has_layout(def_front_layout):
		return def_front_layout
	if fallback_id == LayoutID.DEFAULT_BACK:
		return LayoutID.DEFAULT_BACK
	return LayoutID.DEFAULT


## Given a layout ID, instantiate and return the layout.
## If empty or invalid, returns the configured fallback layout.
func create_layout(layout_id: StringName = &"", fallback_id: StringName = &"") -> CardLayout:
	var path := get_layout_path(layout_id, fallback_id)
	
	if path.is_empty() or not ResourceLoader.exists(path):
		push_error("CardGlobal: Layout not found at " + path)
		return null
	
	var scene := load(path) as PackedScene
	if not scene:
		push_error("CardGlobal: Failed to load scene at " + path)
		return null
	
	var instance := LayoutValidation.instantiate_layout(scene)
	if not instance:
		push_error("CardGlobal: Scene at %s does not extend CardLayout" % path)
		return null
	
	return instance


## Reload layouts from cache (useful if cache was updated externally).
func refresh_layouts() -> void:
	_load_layouts_from_cache()
	layouts_refreshed.emit()


## Returns the shared [CardAtlasBaker] for 3D card meshes, creating it lazily on first use.
## 2D-only games never allocate a baker.
func get_atlas_baker() -> CardAtlasBaker:
	if not is_instance_valid(_atlas_baker):
		_atlas_baker = CardAtlasBaker.new()
		_atlas_baker.name = "CardAtlasBaker"
		add_child(_atlas_baker)
	return _atlas_baker
