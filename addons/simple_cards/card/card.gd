## Simple card with basic drag and drop functionality.
@tool @icon("res://addons/simple_cards/card/icon_card.png")
class_name Card extends BaseButton

## Emitted when card is pressed but not dragged.
signal card_clicked(card: Card)
## Emitted when mouse enters card area.
signal card_hovered()
## Emitted when mouse exits card area.
signal card_unhovered()
## Emitted when the drag threshold is exceeded.
signal drag_started(card: Card)
## Emitted when drag completes.
signal drag_ended(card: Card)
## Emitted when [method flip] is called.
signal card_flipped(is_front_face: bool)
## Emitted when card gains focus.
signal card_focused()
## Emitted when card loses focus.
signal card_unfocused()
## Emitted when layout switches.
signal layout_changed(layout_name: StringName)
## Emitted when [member card_data] is set.
signal card_data_changed(new_data: CardResource)
## Emitted once when the card arrives, including instant moves.
signal move_completed(card: Card)

## Default card size used for editor preview when no layout is loaded.
const EDITOR_DEFAULT_SIZE := Vector2(80, 112)

## Smoothing coefficient for drag movement. Uses exponential interpolation.
## [br]Values closer to [code]0[/code] feel floatier, larger negative values feel snappier.
## [br]Default [code]-30[/code] gives a responsive but smooth follow.
@export var drag_coef: float = -30
## Max angle the card will swing when moving.
@export var max_card_rotation_deg: float = 25
## Distance in px the cursor must move when pressed to trigger dragging.
@export var drag_threshold: float = 10

## Center position of the card.
var center_pos: Vector2
## True when the card is being dragged.
var holding: bool = false
## True when the card has focus.
var focused: bool = false
## True when the card is hovered.
var hovered: bool = false

var _cursor_down_pos: Vector2
var _last_pos: Vector2
var _dragging_offset: Vector2 = Vector2.ZERO
var _released: bool = true
var _dragged_during_press: bool = false
var _interaction_sync_queued: bool = false

## Used to add custom offsets in containers (e.g. selected bump in a hand).
var position_offset: Vector2 = Vector2.ZERO
## Used to add custom rotation offsets in containers.
var rotation_offset: float = 0
var _layout_switching: bool = false
var _pending_layout_switch: bool = false

## If true, disables drag function.
@export var undraggable: bool = false

## Stable instance ID for snapshots. A game can assign its own before first use.
var card_id: StringName:
	get:
		if card_id.is_empty():
			card_id = Crypto.new().generate_random_bytes(16).hex_encode()
		return card_id

## Holds the reference to the card resource.
@export var card_data: CardResource:
	set(value):
		card_data = value
		if _layout:
			_layout.card_resource = value
		card_data_changed.emit(value)
		if Engine.is_editor_hint() and is_node_ready():
			_editor_setup_layout()

## Front face layout ID. Resolved to [code]CardGlobal.def_front_layout[/code] if empty at runtime.
@export var front_layout_name: StringName = &"":
	set(value):
		front_layout_name = value
		if Engine.is_editor_hint() and is_node_ready():
			_editor_setup_layout()

## Back face layout ID. Resolved to [code]CardGlobal.def_back_layout[/code] if empty at runtime.
@export var back_layout_name: StringName = &"":
	set(value):
		back_layout_name = value

var _layout: CardLayout
## Requested layout ID for the active face. On setter, layout is updated.
var layout_name: StringName = &"":
	set(value):
		layout_name = value
		if !Engine.is_editor_hint() and is_node_ready():
			_setup_layout()

## Resolved layout ID currently displayed after fallback rules are applied.
var current_layout_name: StringName = &""
var _local_face_override: int = -1
var _motion: CardMotion

## If true uses front_layout else uses back_layout.
var is_front_face: bool = true:
	set(value):
		if is_front_face == value: return
		is_front_face = value
		if value: layout_name = front_layout_name
		else: layout_name = back_layout_name


func _validate_property(property: Dictionary) -> void:
	if property.name == "front_layout_name" or property.name == "back_layout_name":
		var options: String = ",".join(LayoutID.get_all())
		property.hint = PROPERTY_HINT_ENUM
		property.hint_string = options

func _init(card_resource: CardResource = null) -> void:
	if Engine.is_editor_hint(): return
	name = "card_" + str(CardGlobal.card_index)
	CardGlobal.card_index += 1
	if card_resource:
		card_data = card_resource


func _enter_tree() -> void:
	if Engine.is_editor_hint() and is_node_ready() and not _layout:
		_editor_setup_layout()

func _ready() -> void:
	if Engine.is_editor_hint():
		_editor_ready()
		return

	# Resolve empty layout names to CardGlobal defaults at runtime.
	if front_layout_name.is_empty():
		front_layout_name = CardGlobal.def_front_layout
	if back_layout_name.is_empty():
		back_layout_name = CardGlobal.def_back_layout

	button_down.connect(_on_button_down)
	button_up.connect(_on_button_up)
	pressed.connect(_on_pressed)
	focus_entered.connect(_on_focus_entered)
	focus_exited.connect(_on_focus_exited)
	mouse_entered.connect(_on_mouse_entered)
	mouse_exited.connect(_on_mouse_exited)

	if card_data and CardGlobal.get_available_layouts().has(card_data.front_layout_name):
		front_layout_name = card_data.front_layout_name
	if card_data and CardGlobal.get_available_layouts().has(card_data.back_layout_name):
		back_layout_name = card_data.back_layout_name

	_setup_layout(true)
	set_process(false)
	_card_ready()


#region Editor

## Editor-only: sets up the card with a static layout preview.
func _editor_ready() -> void:
	set_process(false)
	_editor_setup_layout()

## Editor-only: (re)loads the layout scene and adds it as a child.
## Called on ready, and when card_data or front_layout_name changes in inspector.
func _editor_setup_layout() -> void:
	load("res://addons/simple_cards/editor/card_editor_preview.gd").setup(self)


## Editor-only: creates a CardLayout by reading layout_cache.json directly,
## bypassing CardGlobal (which may not be available in editor context).
## Reuses LayoutCache (already @tool) to avoid duplicating JSON logic.
func _editor_create_layout(layout_id: StringName) -> CardLayout:
	return load("res://addons/simple_cards/editor/card_editor_preview.gd").create_layout(layout_id)

#endregion


func set_card_size() -> void:
	if not _layout: return
	var new_size := Vector2(_layout.card_size) if _layout.card_size != Vector2i.ZERO else _layout.size
	var changed := size != new_size or custom_minimum_size != new_size
	# Lower the old minimum before shrinking the button, or Godot clamps its size.
	custom_minimum_size = new_size
	size = new_size
	self_modulate.a = 0
	center_pos = size / 2.0
	pivot_offset = center_pos

	if changed and not Engine.is_editor_hint():
		var parent := get_parent() as CardContainer
		if parent and parent.has_card(self):
			parent.arrange()
		_queue_interaction_state_sync()


func _process(delta: float) -> void:
	if Engine.is_editor_hint(): return
	_drag(delta)
	_check_for_hold()


func _drag(delta: float) -> void:
	if !holding: return

	global_position = lerp(
		global_position,
		CardGlobal.get_cursor_position() - _dragging_offset,
		1 - exp(delta * drag_coef))
	_set_movement_rotation(delta)


#region Movement

## Moves this card into [param target]. Synchronous wrapper around [method CardContainer.add_card].
## Ownership and layout commit immediately; inspect [member CardTransfer.ok] or
## [code]await transfer.wait()[/code] when later logic depends on arrival.
func move_to(target: CardContainer, index: int = -1, style: CardMoveStyle = null) -> CardTransfer:
	if not is_instance_valid(target):
		return CardTransfer._rejected()
	return target.add_card(self, index, style)


func _apply_move_face(face: CardMoveStyle.Face) -> void:
	match face:
		CardMoveStyle.Face.FRONT:
			is_front_face = true
		CardMoveStyle.Face.BACK:
			is_front_face = false


func _is_in_flight() -> bool:
	return _motion != null and _motion.is_in_flight()


func _get_global_rotation_degrees() -> float:
	return rad_to_deg(get_global_transform().get_rotation())


func _set_global_rotation_degrees(deg: float) -> void:
	var parent_ci := get_parent() as CanvasItem
	if parent_ci:
		rotation_degrees = deg - rad_to_deg(parent_ci.get_global_transform().get_rotation())
	else:
		rotation_degrees = deg


## Reparents this card to [param new_parent], preserving global position.
func _reparent_to(new_parent: Node) -> void:
	kill_all_tweens()
	var current = get_parent()
	if current == new_parent: return
	if current:
		reparent(new_parent, true)
	else:
		var stored_global = global_position
		new_parent.add_child(self)
		global_position = stored_global


## Returns [code]true[/code] if this card is inside a [CardContainer].
func _is_owned() -> bool:
	return get_parent() is CardContainer

#endregion

#region Signal Connections

func _on_button_down() -> void:
	_released = false
	_dragged_during_press = false
	set_process(true)
	_cursor_down_pos = CardGlobal.get_cursor_position()

func _on_button_up() -> void:
	_released = true
	if holding:
		holding = false
		set_process(false)
		CardGlobal.current_held_item = null
		drag_ended.emit(self)

		if !_is_owned():
			tween_rotation()
			tween_scale()

		_queue_interaction_state_sync()

	else:
		if not focused: set_process(false)


func _on_pressed() -> void:
	if not _dragged_during_press:
		card_clicked.emit(self)

func _check_for_hold() -> void:
	if !_released and !holding:
		var current_cursor_pos = CardGlobal.get_cursor_position()
		var drag_distance = _cursor_down_pos.distance_to(current_cursor_pos)

		if drag_distance > drag_threshold and !undraggable:
			_dragged_during_press = true
			rotation = 0
			holding = true
			_dragging_offset = center_pos
			CardGlobal.current_held_item = self
			drag_started.emit(self)

func _on_focus_entered() -> void:
	if focused:
		return
	focused = true
	set_process(true)
	if _layout and _layout.is_inside_tree():
		await _layout._focus_in()
	if !is_instance_valid(self) or !is_inside_tree() or !focused: return
	card_focused.emit()

func _on_focus_exited() -> void:
	if !focused:
		return
	focused = false
	# A press may leave the card before the next frame detects the drag threshold.
	if !holding and _released: set_process(false)
	if _layout and _layout.is_inside_tree():
		await _layout._focus_out()
	if !is_instance_valid(self) or !is_inside_tree() or focused: return
	card_unfocused.emit()


func _on_layout_size_changed(new_size: Vector2i) -> void:
	if new_size != Vector2i.ZERO:
		set_card_size()


func _on_mouse_entered() -> void:
	if hovered:
		return
	hovered = true
	card_hovered.emit()
	if !CardGlobal.current_held_item and get_focus_mode_with_override() != Control.FOCUS_NONE:
		var focused_card := get_viewport().gui_get_focus_owner() as Card
		if focused_card and not focused_card._released:
			return
		grab_focus()

func _on_mouse_exited() -> void:
	if !hovered:
		return
	hovered = false
	card_unhovered.emit()
	# Releasing focus during a press makes BaseButton cancel it with button_up.
	if _released and !holding and !CardGlobal.current_held_item and has_focus():
		release_focus()

func _queue_interaction_state_sync() -> void:
	if _interaction_sync_queued:
		return
	_interaction_sync_queued = true
	_defer_interaction_state_sync.call_deferred()

func _defer_interaction_state_sync() -> void:
	_sync_interaction_state.call_deferred()

func _sync_interaction_state() -> void:
	_interaction_sync_queued = false
	if !is_inside_tree():
		return

	var cursor_over_card := _is_cursor_over_card()
	if hovered and !cursor_over_card:
		_on_mouse_exited()
	elif !hovered and cursor_over_card:
		_on_mouse_entered()

	if focused and !has_focus():
		_on_focus_exited()
	elif !focused and has_focus():
		_on_focus_entered()

func _is_cursor_over_card() -> bool:
	if !is_inside_tree() or !is_visible_in_tree():
		return false
	if disabled or mouse_filter == Control.MOUSE_FILTER_IGNORE:
		return false

	var local_cursor: Vector2 = CardGlobal.get_local_cursor_position(self)
	return Rect2(Vector2.ZERO, size).has_point(local_cursor)

#endregion

#region Transform Functions

## Tween the scale.
func tween_scale(desired_scale: Vector2 = Vector2.ONE, duration: float = 0.2) -> void:
	_get_motion().tween_scale(desired_scale, duration)


## Tween the rotation.
func tween_rotation(desired_rotation: float = 0, duration: float = 0.2) -> void:
	_get_motion().tween_rotation(desired_rotation, duration)


## Tween the position. If [param global] is true, tweens [code]global_position[/code].
func tween_position(desired_position: Vector2, duration: float = .3, global: bool = false) -> void:
	_get_motion().tween_position(desired_position, duration, global)


## Tweens a standalone card's position, rotation, and scale using an optional [CardMoveStyle].
func tween_to(
	target_position: Vector2,
	target_rotation_deg: float = 0.0,
	target_scale: Vector2 = Vector2.ONE,
	style: CardMoveStyle = null,
	global: bool = false
) -> CardTransfer:
	return _get_motion().tween_free(target_position, target_rotation_deg, target_scale, style, global)

func _set_movement_rotation(delta: float) -> void:
	var desired_rotation: float = clamp(
		(global_position - _last_pos).x,
		-max_card_rotation_deg,
		max_card_rotation_deg)

	rotation_degrees = lerp(
		rotation_degrees,
		 desired_rotation,
		 1 - exp(drag_coef * delta))

	_last_pos = global_position

## Kills all active tweens on this card.
func kill_all_tweens() -> void:
	if _motion:
		_motion.cancel()

#endregion

#region Layout Functions

func _setup_layout(no_animations: bool = false) -> void:
	if _layout_switching:
		_pending_layout_switch = true
		return
	_layout_switching = true

	if _layout:
		if _layout.card_size_changed.is_connected(_on_layout_size_changed):
			_layout.card_size_changed.disconnect(_on_layout_size_changed)
		if !no_animations:
			await _layout._flip_out()
		if !is_inside_tree():
			_layout_switching = false
			_pending_layout_switch = false
			return
		_layout.queue_free()
		_layout = null

	var requested_layout := _get_requested_layout_id()
	var fallback_layout: StringName = CardGlobal.def_front_layout if is_front_face else CardGlobal.def_back_layout
	current_layout_name = CardGlobal.resolve_layout_id(requested_layout, fallback_layout)
	_layout = CardGlobal.create_layout(requested_layout, fallback_layout)

	if not _layout:
		push_error("Card: Failed to create layout")
		_layout_switching = false
		_pending_layout_switch = false
		return

	add_child(_layout)
	_layout.card_size_changed.connect(_on_layout_size_changed)
	_layout.setup(self, card_data)
	# Layouts emit their initial size on ready, before the signal is connected.
	set_card_size()
	if !no_animations:
		await _layout._flip_in()
	if !is_inside_tree():
		_layout_switching = false
		_pending_layout_switch = false
		return

	_layout.anchors_preset = Control.PRESET_FULL_RECT
	_layout.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layout.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
	_layout.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED

	_layout_switching = false
	layout_changed.emit(current_layout_name)

	if _pending_layout_switch:
		_pending_layout_switch = false
		_setup_layout()


## Sets the layout of either the front or back face.
func set_layout(new_layout_name: String, is_front: bool = true) -> void:
	if is_front:
		front_layout_name = StringName(new_layout_name)
	else:
		back_layout_name = StringName(new_layout_name)
	if Engine.is_editor_hint(): return
	if is_front == is_front_face:
		layout_name = StringName(new_layout_name)
		return

func get_layout() -> CardLayout:
	return _layout

## Refreshes layout display.
func refresh_layout() -> void:
	if _layout:
		_layout._update_display()

## Flips the card face and emits [signal card_flipped].
func flip() -> void:
	is_front_face = !is_front_face
	card_flipped.emit(is_front_face)

#endregion


func _get_requested_layout_id() -> StringName:
	if _local_face_override == 1:
		return front_layout_name
	if _local_face_override == 0:
		return back_layout_name
	if is_front_face:
		return front_layout_name
	return back_layout_name


## Overrides the displayed face without changing [member is_front_face].
## Pass [code]-1[/code] to display [member is_front_face], [code]0[/code] for back,
## or [code]1[/code] for front.
func set_local_face_override(face_override: int = -1) -> void:
	face_override = clampi(face_override, -1, 1)
	if _local_face_override == face_override:
		return
	_local_face_override = face_override
	if not Engine.is_editor_hint() and is_node_ready():
		_setup_layout()


## Called at the end of [method _ready]. Override for subclass setup.
func _card_ready() -> void:
	pass


func _exit_tree() -> void:
	if Engine.is_editor_hint():
		if _layout:
			_layout.queue_free()
			_layout = null
		return
	kill_all_tweens()


func _get_motion() -> CardMotion:
	if not _motion:
		_motion = CardMotion.new(self)
	return _motion
