## Base class for card containers.
##
## Owns the internal [code]cards[/code] array, layout computation via [ContainerShape],
## and the unified synchronous transfer engine used by all container and [method Card.move_to]
## operations.
## [br][br]
## Subclass [CardHand], [CardPile], or [CardSlot] for specific behavior.
## For custom containers, extend this class and override the virtual callbacks.
@tool @abstract @icon("uid://bhxu665rvmfng")
class_name CardContainer extends Panel


const PREVIEW_DEFAULT_CARD_COUNT := 7
const PREVIEW_CONTAINER_BOUNDS_COLOR := Color(0.35, 0.65, 1.0, 0.45)
const PREVIEW_SHAPE_BOUNDS_COLOR := Color(1.0, 0.75, 0.25, 0.75)
const PREVIEW_CARD_FILL_COLOR := Color(1.0, 1.0, 1.0, 0.12)
const PREVIEW_CARD_OUTLINE_COLOR := Color(1.0, 1.0, 1.0, 0.55)


#region Signals

## Emitted when a card is added to this container.
signal card_added(card: Card, index: int)
## Emitted when a card is removed from this container.
signal card_removed(card: Card, index: int)
## Emitted when the last card is removed.
signal container_empty()
## Emitted when [member max_cards] is reached.
signal container_full()

#endregion


#region Exports

## Layout shape. If [code]null[/code], cards stack at the origin.
@export var shape: ContainerShape:
	set(value):
		if shape and shape.changed.is_connected(_on_shape_changed):
			shape.changed.disconnect(_on_shape_changed)
		shape = value
		if shape and !shape.changed.is_connected(_on_shape_changed):
			shape.changed.connect(_on_shape_changed)
		if !cards.is_empty():
			arrange()
		if Engine.is_editor_hint():
			_queue_preview_layout_update()

## Maximum number of cards allowed. [code]-1[/code] = unlimited.
@export var max_cards: int = -1:
	set(value):
		max_cards = _clamp_max_cards(value)
		if Engine.is_editor_hint():
			_queue_preview_layout_update()

## Default tween duration for cards settling into position.
@export var card_move_duration: float = 0.3

## Default face applied to cards entering this container when the transfer style
## leaves [member CardMoveStyle.face] at [constant CardMoveStyle.Face.DEFAULT].
@export var entry_face: CardMoveStyle.Face = CardMoveStyle.Face.KEEP

## Optional default motion style applied to transfers into this container and rearrangements.
@export var move_style: CardMoveStyle = null

## If [code]false[/code], all cards in this container have keyboard/controller focus disabled
## (via [constant Control.FOCUS_BEHAVIOR_DISABLED]). Mouse interaction and dragging are
## unaffected. Useful for piles or stacked containers where directional focus makes no sense.
@export var cards_focusable: bool = true:
	set(value):
		cards_focusable = value
		if !cards.is_empty():
			_update_focus_chain()

## Idle animation looped on all cards while in this container (e.g. bobbing).
@export var idle_animation: CardAnimationResource
@export_group("Preview")
## Editor-only shape preview toggle.
@export_custom(PROPERTY_HINT_GROUP_ENABLE, "Preview") var preview_enabled: bool = false:
	set(value):
		preview_enabled = value
		_queue_preview_layout_update()
## Layout ID used to determine ghost card size in the editor preview.
@export var preview_layout_name: StringName = LayoutID.DEFAULT:
	set(value):
		preview_layout_name = value
		if Engine.is_editor_hint():
			_get_editor_preview()._preview_card_size = _get_editor_preview()._editor_get_layout_card_size(preview_layout_name)
		_queue_preview_layout_update()
## Editor preview count. [code]0[/code] auto-uses [member max_cards] or a default count.
@export_range(0, 100, 1) var preview_card_count: int = 0:
	set(value):
		preview_card_count = value
		_queue_preview_layout_update()
## If true, draws the panel/container rect in the editor preview.
@export var preview_draw_container_bounds: bool = true:
	set(value):
		preview_draw_container_bounds = value
		queue_redraw()
## If true, draws the computed shape bounds in the editor preview.
@export var preview_draw_shape_bounds: bool = true:
	set(value):
		preview_draw_shape_bounds = value
		queue_redraw()

#endregion


## Internal card array. [b]Read-only[/b] — use container transfer methods or
## [method Card.move_to] to move cards, [method get_cards] for a safe copy, or
## the query methods to inspect.
## [br]Direct mutation (append, insert, erase) bypasses registration and will
## cause layout, signal, and state tracking bugs.
var cards: Array[Card] = []
var _card_positions: Array[Vector2] = []
var _card_rotations: Array[float] = []
## Guard flag — when [code]true[/code], [method _on_child_exiting] skips auto-cleanup.
var _suppress_auto_remove: bool = false
var _idle_restart_gen: int = 0
var _editor_preview: RefCounted
var _focus_navigation: ContainerFocusNavigation


func _get_editor_preview() -> RefCounted:
	# Runtime containers never allocate editor preview state.
	if not _editor_preview:
		_editor_preview = load("res://addons/simple_cards/editor/container_editor_preview.gd").new()
	return _editor_preview


func _ready() -> void:
	if Engine.is_editor_hint():
		# Tool subclasses must not run their runtime process loops in the editor.
		set_process(false)
		_get_editor_preview()._preview_card_size = _get_editor_preview()._editor_get_layout_card_size(preview_layout_name)
		_queue_preview_layout_update()
		return
	child_exiting_tree.connect(_on_child_exiting)
	_container_ready()
	if idle_animation and not cards.is_empty():
		_start_idle()


func _exit_tree() -> void:
	if _editor_preview:
		_editor_preview._clear_preview_visual_cards()
	if Engine.is_editor_hint(): return
	_stop_idle()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		_stop_idle()


func _validate_property(property: Dictionary) -> void:
	if property.name == "preview_layout_name":
		var options: String = ",".join(LayoutID.get_all())
		property.hint = PROPERTY_HINT_ENUM
		property.hint_string = options
	elif property.name == "entry_face":
		property.hint = PROPERTY_HINT_ENUM
		property.hint_string = "Keep:0,Front:1,Back:2"


#region Queries

## Returns the number of cards in this container.
func get_card_count() -> int:
	return cards.size()


## Returns [code]true[/code] if the container has no cards.
func is_empty() -> bool:
	return cards.is_empty()


## Returns [code]true[/code] if the container has reached [member max_cards].
func is_full() -> bool:
	if max_cards < 0: return false
	return cards.size() >= max_cards


## Returns [code]true[/code] if the container holds the given card.
func has_card(card: Card) -> bool:
	return cards.has(card)


## Returns the card at [param index], or [code]null[/code] if out of bounds.
## Negative indices count from the end ([code]-1[/code] = last / top).
func get_card_at(index: int) -> Card:
	if index < 0: index = cards.size() + index
	if index < 0 or index >= cards.size(): return null
	return cards[index]


## Returns a copy of the internal card array. Safe to read and modify.
func get_cards() -> Array[Card]:
	return cards.duplicate()


## Returns the index of a card, or [code]-1[/code] if not found.
func get_card_index(card: Card) -> int:
	return cards.find(card)


## Returns remaining slots before [member max_cards]. [code]-1[/code] if unlimited.
func get_remaining_space() -> int:
	if max_cards < 0: return -1
	return max(0, max_cards - cards.size())

#endregion


#region Transfers & Registration

## Returns [code]true[/code] if this container would accept the card.
func can_accept_card(card: Card) -> bool:
	if cards.has(card): return false
	if is_full(): return false
	return _check_conditions(card)


## Checks whether the entire group can be inserted in the supplied order.
func can_accept_group(group: Array[Card]) -> bool:
	if group.is_empty() or (max_cards >= 0 and cards.size() + group.size() > max_cards):
		return false
	var seen: Dictionary[Card, bool] = {}
	for card in group:
		if not is_instance_valid(card) or seen.has(card) or has_card(card):
			return false
		seen[card] = true
	return _check_group_conditions(group)


## Returns [code]true[/code] if this container permits [param card] to leave.
func can_release_card(card: Card) -> bool:
	if not is_instance_valid(card) or not has_card(card):
		return false
	return _check_release_conditions(card)


## Returns [code]true[/code] if this container permits [param group] to leave together.
func can_release_group(group: Array[Card]) -> bool:
	if group.is_empty():
		return false
	var seen: Dictionary[Card, bool] = {}
	for card in group:
		if not is_instance_valid(card) or seen.has(card) or not has_card(card):
			return false
		seen[card] = true
	return _check_release_group_conditions(group)


## Adds [param card] (standalone or from another container) synchronously.
## Ownership and layout commit immediately before returning the [CardTransfer] handle.
func add_card(card: Card, index: int = -1, style: CardMoveStyle = null) -> CardTransfer:
	if not is_instance_valid(card):
		return CardTransfer._rejected()
	return _commit_transfer([card], index, 0.0, style, true, true)


## Adds [param card_array] synchronously using best-effort filtering.
## Rejected cards are skipped. Order is preserved when inserting at [param index] >= 0.
## Positive [param stagger] launches the first card immediately and schedules the rest.
func add_cards(
	card_array: Array[Card], index: int = -1, stagger: float = 0.0, style: CardMoveStyle = null
) -> CardTransfer:
	var list := card_array.duplicate()
	if stagger > 0.0 and list.size() > 1:
		return _start_staggered_transfer(list, index, stagger, style, false)
	return _commit_transfer(list, index, 0.0, style, false, false)


## Adds [param group] atomically in the supplied order.
## Rejection leaves both source and target containers unchanged.
func add_group(group: Array[Card], index: int = -1, style: CardMoveStyle = null) -> CardTransfer:
	return _commit_transfer(group.duplicate(), index, 0.0, style, true, true)


## Takes up to the top [param count] cards and moves them to [param target] synchronously.
## Stops at the first rejected card. Positive [param stagger] launches the first card
## immediately and schedules each remaining card [param stagger] seconds apart.
func deal_to(
	target: CardContainer, count: int, stagger: float = 0.0, style: CardMoveStyle = null
) -> CardTransfer:
	if count <= 0 or cards.is_empty() or not is_instance_valid(target) or target == self:
		return CardTransfer._rejected()
	var to_deal := cards.slice(-mini(count, cards.size()))
	to_deal.reverse()
	if stagger > 0.0 and to_deal.size() > 1:
		return target._start_staggered_transfer(to_deal, -1, stagger, style, true, self)
	return target._commit_transfer(to_deal, -1, 0.0, style, false, true)


## Moves [param card_array] from this container to [param target] synchronously.
## Skips cards not in this container or rejected by either side.
func move_cards_to(
	target: CardContainer, card_array: Array[Card], stagger: float = 0.0, style: CardMoveStyle = null
) -> CardTransfer:
	if not is_instance_valid(target) or target == self:
		return CardTransfer._rejected()
	var owned: Array[Card] = []
	for card in card_array:
		if is_instance_valid(card) and has_card(card) and card.get_parent() == self:
			owned.append(card)
	if stagger > 0.0 and owned.size() > 1:
		return target._start_staggered_transfer(owned, -1, stagger, style, false, self)
	return target._commit_transfer(owned, -1, 0.0, style, false, false)


## Moves [param group] atomically from this container to [param target].
## Rejection leaves both containers unchanged.
func move_group_to(
	target: CardContainer, group: Array[Card], index: int = -1, style: CardMoveStyle = null
) -> CardTransfer:
	if not is_instance_valid(target) or target == self or group.is_empty():
		return CardTransfer._rejected()
	var moved: Array[Card] = group.duplicate()
	var seen: Dictionary[Card, bool] = {}
	for card in moved:
		if not is_instance_valid(card) or seen.has(card) or not has_card(card) or card.get_parent() != self:
			return CardTransfer._rejected()
		seen[card] = true
	return target._commit_transfer(moved, index, 0.0, style, true, true)


## Moves all cards from this container to [param target] synchronously.
func move_all_to(target: CardContainer, stagger: float = 0.0, style: CardMoveStyle = null) -> CardTransfer:
	return move_cards_to(target, cards.duplicate(), stagger, style)


## Reorders [param card] within this container and animates affected cards.
func reorder_card(card: Card, new_index: int, style: CardMoveStyle = null) -> CardTransfer:
	if not is_inside_tree() or not is_instance_valid(card) or not has_card(card):
		return CardTransfer._rejected()
	var old_index := get_card_index(card)
	var target_index := clampi(new_index, 0, cards.size() - 1) if new_index >= 0 else cards.size() - 1
	var transfer := CardTransfer.new()
	transfer.ok = true
	transfer.cards.append(card)
	if old_index == target_index:
		transfer._mark_launched(true)
		transfer._seal(true)
		return transfer

	var resolved := CardMoveStyle._resolve(style, self)
	cards.remove_at(old_index)
	cards.insert(target_index, card)
	_compute_layout()
	for other in cards:
		if other == card or other.holding:
			continue
		_settle_card(other, resolved.duration)
	_handle_card_reordered(card, old_index, target_index)
	var z_boost := resolved.flight_z_boost if resolved.flight_z_boost > 0 else 0
	var move := card._get_motion().begin_move(resolved, self, z_boost)
	transfer._attach_move(move)
	card._get_motion().apply_container_motion(
		self,
		get_card_target_position(card),
		get_card_target_rotation(card),
		resolved.duration,
		resolved,
		0.0,
		false,
		z_boost
	)
	_update_card_layer_order()
	card._queue_interaction_state_sync()
	transfer._mark_launched(true)
	transfer._seal(true)
	return transfer


## Cleanly detaches [param card] from this container into a standalone node.
## Reparents to [param reparent_to] when valid, otherwise to this container's parent.
func remove_card(card: Card, reparent_to: Node = null) -> bool:
	if not is_instance_valid(card) or not has_card(card) or not can_release_card(card):
		return false
	var index := get_card_index(card)
	var dest: Node = reparent_to if is_instance_valid(reparent_to) else get_parent()

	_stop_card_idle(card)
	_suppress_auto_remove = true
	_raw_unregister(card)
	if dest:
		card._reparent_to(dest)
	else:
		card.kill_all_tweens()
		remove_child(card)
	_suppress_auto_remove = false

	_compute_layout()
	for c in cards:
		if c.holding:
			continue
		_settle_card(c, card_move_duration)
	_update_card_layer_order()

	_handle_card_removed(card, index)
	card_removed.emit(card, index)
	if cards.is_empty():
		container_empty.emit()
		_handle_container_empty()
	return true


func _start_staggered_transfer(
	candidates: Array[Card],
	index: int,
	stagger: float,
	style: CardMoveStyle,
	stop_on_rejection: bool,
	required_source: CardContainer = null
) -> CardTransfer:
	if not is_inside_tree() or candidates.is_empty():
		return CardTransfer._rejected()

	var resolved := CardMoveStyle._resolve(style, self)
	var transfer := CardTransfer.new()
	var state := {
		"next_idx": 0,
		"insert_at": index,
		"launched_count": 0,
		"stopped": false,
		"tween": null,
		"cleanup": Callable(),
	}

	_step_stagger(candidates, state, resolved, transfer, stop_on_rejection, required_source)
	if transfer.cards.is_empty():
		return CardTransfer._rejected()
	if state.stopped or state.next_idx >= candidates.size():
		transfer._mark_launched(true)
		transfer._seal(true)
		return transfer

	var cleanup := func() -> void:
		if state.stopped:
			return
		state.stopped = true
		var active_tween := state.tween as Tween
		state.tween = null
		if active_tween:
			active_tween.kill()
		transfer._mark_interrupted()
		transfer._mark_launched(false)
		transfer._seal(false)
	state.cleanup = cleanup
	tree_exiting.connect(cleanup, CONNECT_ONE_SHOT)

	_schedule_next_stagger_tick(candidates, state, stagger, resolved, transfer, stop_on_rejection, required_source)
	return transfer


func _step_stagger(
	candidates: Array[Card],
	state: Dictionary,
	resolved: CardMoveStyle,
	transfer: CardTransfer,
	stop_on_rejection: bool,
	required_source: CardContainer
) -> bool:
	while state.next_idx < candidates.size():
		var card: Card = candidates[state.next_idx]
		state.next_idx += 1
		if not is_instance_valid(card) or (
			required_source != null
			and (not is_instance_valid(required_source) or not required_source.has_card(card) or card.get_parent() != required_source)
		):
			if stop_on_rejection:
				state.stopped = true
				return false
			continue
		var before := transfer.count
		_commit_transfer([card], state.insert_at, 0.0, resolved, false, true, transfer, state.launched_count)
		if transfer.count > before:
			if state.insert_at >= 0:
				state.insert_at += 1
			state.launched_count += 1
			return true
		if stop_on_rejection:
			state.stopped = true
			return false
	return false


func _schedule_next_stagger_tick(
	candidates: Array[Card],
	state: Dictionary,
	stagger: float,
	resolved: CardMoveStyle,
	transfer: CardTransfer,
	stop_on_rejection: bool,
	required_source: CardContainer
) -> void:
	var tick_tween := create_tween()
	state.tween = tick_tween
	tick_tween.tween_interval(stagger)
	tick_tween.finished.connect(func() -> void:
		state.tween = null
		if state.stopped:
			return
		if not is_inside_tree():
			var cleanup_cb: Callable = state.cleanup
			if cleanup_cb.is_valid():
				cleanup_cb.call()
			return
		_step_stagger(candidates, state, resolved, transfer, stop_on_rejection, required_source)
		if not state.stopped and state.next_idx < candidates.size():
			_schedule_next_stagger_tick(candidates, state, stagger, resolved, transfer, stop_on_rejection, required_source)
		else:
			state.stopped = true
			var cleanup_cb: Callable = state.cleanup
			if cleanup_cb.is_valid() and tree_exiting.is_connected(cleanup_cb):
				tree_exiting.disconnect(cleanup_cb)
			transfer._mark_launched(false)
			transfer._seal(false)
	, CONNECT_ONE_SHOT)


func _commit_transfer(
	candidates: Array[Card],
	index: int,
	stagger: float,
	style: CardMoveStyle,
	atomic: bool,
	stop_on_rejection: bool,
	external_transfer: CardTransfer = null,
	z_offset: int = 0
) -> CardTransfer:
	if not is_inside_tree() or candidates.is_empty():
		return external_transfer if external_transfer else CardTransfer._rejected()

	var accepted: Array[Card] = []
	if atomic:
		if not can_accept_group(candidates):
			return external_transfer if external_transfer else CardTransfer._rejected()
		var by_source: Dictionary[CardContainer, Array] = {}
		for card in candidates:
			var src := card.get_parent() as CardContainer
			if src and src.has_card(card):
				if not by_source.has(src):
					var group_for_src: Array[Card] = []
					by_source[src] = group_for_src
				by_source[src].append(card)
		for src in by_source:
			var src_group: Array[Card] = []
			src_group.assign(by_source[src])
			if not src.can_release_group(src_group):
				return external_transfer if external_transfer else CardTransfer._rejected()
		accepted.assign(candidates)
	else:
		var seen: Dictionary[Card, bool] = {}
		for card in candidates:
			if not is_instance_valid(card) or seen.has(card) or has_card(card):
				if stop_on_rejection:
					break
				continue
			if max_cards >= 0 and cards.size() + accepted.size() >= max_cards:
				if stop_on_rejection:
					break
				continue
			var src := card.get_parent() as CardContainer
			if src and src.has_card(card) and not src.can_release_card(card):
				if stop_on_rejection:
					break
				continue
			if not _check_conditions(card):
				if stop_on_rejection:
					break
				continue
			seen[card] = true
			accepted.append(card)
		if accepted.is_empty():
			return external_transfer if external_transfer else CardTransfer._rejected()

	var resolved := CardMoveStyle._resolve(style, self)
	var insert_at := clampi(index, 0, cards.size()) if index >= 0 else cards.size()

	# Snapshot visual state and source membership before any mutation.
	var snapshots: Array[Dictionary] = []
	var affected_sources: Array[CardContainer] = []
	var source_removals: Dictionary[CardContainer, Array] = {}
	var moved_set: Dictionary[Card, bool] = {}
	for card in accepted:
		var src := card.get_parent() as CardContainer
		var src_index := -1
		if src and src.has_card(card):
			src_index = src.get_card_index(card)
			if not source_removals.has(src):
				affected_sources.append(src)
				source_removals[src] = []
			source_removals[src].append({"card": card, "index": src_index})
		else:
			src = null
		snapshots.append({
			"card": card,
			"source": src,
			"source_index": src_index,
			"was_in_tree": card.is_inside_tree(),
			"from_center": card.get_global_transform() * card.pivot_offset,
			"from_global_rot": card._get_global_rotation_degrees(),
			"from_scale": card.scale,
		})
		moved_set[card] = true

	# Commit source unregistration, reparenting, face updates, and target registration in one pass.
	for src in affected_sources:
		src._suppress_auto_remove = true
	for snap in snapshots:
		var card: Card = snap.card
		var src: CardContainer = snap.source
		if src:
			src._stop_card_idle(card)
			src._raw_unregister(card)
	for i in snapshots.size():
		var snap := snapshots[i]
		var card: Card = snap.card
		# Newly created cards should load the intended face during _ready().
		if not snap.was_in_tree:
			card._apply_move_face(resolved.face)
		card._reparent_to(self)
		card._apply_move_face(resolved.face)
		_raw_register(card, insert_at + i)
		card._set_global_rotation_degrees(snap.from_global_rot)
		card.scale = snap.from_scale
		card.global_position = snap.from_center - card.get_global_transform().basis_xform(card.pivot_offset)
	for src in affected_sources:
		src._suppress_auto_remove = false

	# Recompute layout once per affected source and once on target.
	for src in affected_sources:
		src._compute_layout()
		for c in src.cards:
			if c.holding:
				continue
			src._settle_card(c, src.card_move_duration)
		src._update_card_layer_order()

	_compute_layout()
	for c in cards:
		if moved_set.has(c) or c.holding:
			continue
		_settle_card(c, resolved.duration)
	_update_card_layer_order()

	# Emit signals only after both source and target state are committed.
	for src in affected_sources:
		var entries: Array = source_removals[src]
		for entry in entries:
			var removed_card: Card = entry.card
			var removed_index: int = entry.index
			src._handle_card_removed(removed_card, removed_index)
			src.card_removed.emit(removed_card, removed_index)
		if src.is_empty():
			src.container_empty.emit()
			src._handle_container_empty()

	for i in accepted.size():
		var added_card: Card = accepted[i]
		_handle_card_added(added_card, insert_at + i)
		card_added.emit(added_card, insert_at + i)
	if is_full():
		container_full.emit()
		_handle_container_full()

	var transfer: CardTransfer = external_transfer if external_transfer else CardTransfer.new()
	transfer.ok = true
	if external_transfer:
		transfer.cards.append_array(accepted)
	else:
		transfer.cards = accepted.duplicate()
	var step := maxf(stagger, 0.0)
	for i in accepted.size():
		var card: Card = accepted[i]
		# A card_added listener may have redirected or freed this card.
		if not is_instance_valid(card) or card.get_parent() != self or not has_card(card):
			transfer._mark_interrupted()
			continue
		var delay := step * float(i)
		var z_boost := (resolved.flight_z_boost + z_offset + i) if resolved.flight_z_boost > 0 else 0
		var move := card._get_motion().begin_move(resolved, self, z_boost)
		transfer._attach_move(move)
		card._get_motion().apply_container_motion(
			self,
			get_card_target_position(card),
			get_card_target_rotation(card),
			resolved.duration,
			resolved,
			delay,
			false,
			z_boost
		)
		card._queue_interaction_state_sync()
		_start_card_idle(card, delay + resolved.duration)

	_update_card_layer_order()
	if not external_transfer:
		transfer._mark_launched(true)
		transfer._seal(true)
	return transfer


## Unregisters a card from internal state. Safety fallback triggered by [signal child_exiting_tree].
func _unregister_card(card: Card) -> void:
	var index = cards.find(card)
	if index == -1: return

	_stop_card_idle(card)

	_raw_unregister(card)
	_compute_layout()

	for c in cards:
		if c.holding: continue
		_settle_card(c, card_move_duration)
	_update_card_layer_order()

	_handle_card_removed(card, index)
	card_removed.emit(card, index)
	if cards.is_empty():
		container_empty.emit()
		_handle_container_empty()

## Registers a card without triggering layout or signals.
## Used for atomic multi-card operations like swaps and snapshots.
func _raw_register(card: Card, index: int = -1) -> void:
	if index < 0 or index > cards.size():
		cards.append(card)
	else:
		cards.insert(index, card)
	_connect_card_signals(card)
	_apply_card_state(card)


## Unregisters a card without triggering layout or signals.
## Used for atomic multi-card operations like swaps and snapshots.
func _raw_unregister(card: Card) -> void:
	cards.erase(card)
	_disconnect_card_signals(card)
	_restore_card_state(card)

#endregion


#region Layout

## Computes [member _card_positions] and [member _card_rotations] from the [member shape].
## If no shape is assigned, all cards stack at the pivot origin.
func _compute_layout() -> void:
	if cards.is_empty():
		_card_positions.clear()
		_card_rotations.clear()
		update_minimum_size()
		return

	if shape:
		var result: ContainerShape.LayoutResult = shape.compute_layout(cards)
		_card_positions = result.positions
		_card_rotations = result.rotations
		_update_focus_chain()
	else:
		_card_positions.clear()
		_card_rotations.clear()
		for card in cards:
			_card_positions.append(card.pivot_offset)
			_card_rotations.append(0.0)
		_update_focus_chain()

	update_minimum_size()


## Applies focus state and directional neighbors to all cards based on the shape.
func _update_focus_chain() -> void:
	_get_focus_navigation().update(self)

func _neighbor_path(card: Card, index: int, direction: String, card_count: int) -> NodePath:
	return _get_focus_navigation().neighbor_path(self, card, index, direction, card_count)


## Returns the local position a card should occupy after layout.
func get_card_target_position(card: Card) -> Vector2:
	var i = cards.find(card)
	if i == -1 or i >= _card_positions.size(): return Vector2.ZERO
	var rot = _card_rotations[i] if i < _card_rotations.size() else 0.0
	return _card_positions[i] - card.pivot_offset + card.position_offset.rotated(rot)


## Returns the rotation (in degrees) a card should have after layout.
func get_card_target_rotation(card: Card) -> float:
	var i = cards.find(card)
	if i == -1 or i >= _card_rotations.size(): return 0.0
	return rad_to_deg(_card_rotations[i]) + card.rotation_offset


## Recomputes layout and tweens all cards to their positions.
func arrange(duration: float = -1) -> void:
	if duration < 0: duration = card_move_duration
	_compute_layout()
	for card in cards:
		if card.holding: continue
		_settle_card(card, duration)
	_update_card_layer_order()


## Tweens a single card's position, rotation, and scale to its layout target.
func _settle_card(card: Card, duration: float) -> void:
	card._get_motion().apply_container_motion(
		self,
		get_card_target_position(card),
		get_card_target_rotation(card),
		duration,
		move_style,
		0.0,
		true,
		0
	)

#endregion


#region Idle Animation

## Plays the [member idle_animation] on every card in this container.
func _start_idle() -> void:
	if not idle_animation: return
	for card in cards:
		if card.holding: continue
		var layout = card.get_layout()
		if layout:
			idle_animation.play_animation(layout)


## Stops a looping [member idle_animation] on every card.
## Also cancels any pending restart scheduled by [method _schedule_idle_restart].
func _stop_idle() -> void:
	_idle_restart_gen += 1
	if not idle_animation or not idle_animation.looping: return
	for card in cards:
		var layout = card.get_layout()
		if layout:
			idle_animation.stop_animation(layout)


## Stops a looping [member idle_animation] on a single card.
func _stop_card_idle(card: Card) -> void:
	if not idle_animation or not idle_animation.looping: return
	var layout = card.get_layout()
	if layout:
		idle_animation.stop_animation(layout)


## Starts idle animation on a single card after a delay.
func _start_card_idle(card: Card, delay: float) -> void:
	if not idle_animation: return
	# A bound callback disconnects on owner deletion without retaining an await.
	get_tree().create_timer(maxf(delay, 0.001)).timeout.connect(_finish_card_idle.bind(weakref(card)), CONNECT_ONE_SHOT)


func _finish_card_idle(card_ref: WeakRef) -> void:
	if not is_inside_tree(): return
	var card := card_ref.get_ref() as Card
	if not is_instance_valid(card) or not cards.has(card): return
	if card.holding: return
	var layout = card.get_layout()
	if layout:
		idle_animation.play_animation(layout)


## Starts idle on all cards after [param duration] seconds. Used after snapshot restores.
## Subsequent calls cancel the previous timer via generation counter.
func _schedule_idle_restart(duration: float) -> void:
	if not idle_animation: return
	_idle_restart_gen += 1
	var gen = _idle_restart_gen
	get_tree().create_timer(maxf(duration, 0.001)).timeout.connect(_finish_idle_restart.bind(gen), CONNECT_ONE_SHOT)


func _finish_idle_restart(gen: int) -> void:
	if not is_inside_tree(): return
	if gen != _idle_restart_gen: return
	_start_idle()

#endregion


#region Utility Operations

func _finish_snapshot_restore(duration: float) -> void:
	var settle_duration := duration if duration >= 0.0 else card_move_duration
	arrange(settle_duration)
	_schedule_idle_restart(settle_duration)


## Sorts cards using a custom comparison and re-arranges.
func sort_cards(compare_func: Callable) -> void:
	cards.sort_custom(compare_func)
	arrange()


#endregion


#region Clear

## Removes all cards and frees them.
func clear_and_free() -> void:
	_stop_idle()
	_suppress_auto_remove = true
	for card in cards:
		_disconnect_card_signals(card)
		card.queue_free()
	cards.clear()
	_card_positions.clear()
	_card_rotations.clear()
	_suppress_auto_remove = false
	update_minimum_size()
	container_empty.emit()
	_handle_container_empty()

#endregion


#region Overridable Callbacks

## Called at the end of [method _ready]. Override for subclass setup.
func _container_ready() -> void: pass

## Called after a card is added and both source and target state have committed
## (paired with [signal card_added]). Override for custom behavior.
func _handle_card_added(card: Card, index: int) -> void: pass

## Called after a card is removed and both source and target state have committed
## (paired with [signal card_removed]). Override for custom behavior.
func _handle_card_removed(card: Card, index: int) -> void: pass

## Called after the last card is removed (paired with [signal container_empty]).
## Override for custom behavior.
func _handle_container_empty() -> void: pass

## Called when [member max_cards] is reached (paired with [signal container_full]).
## Override for custom behavior.
func _handle_container_full() -> void: pass

## Override to constrain [member max_cards]. Called by the [member max_cards] setter.
## Return the value to actually store. Default: pass through unchanged.
func _clamp_max_cards(value: int) -> int: return value

## Override to apply additional container-specific state when a card enters.
func _apply_card_state(card: Card) -> void: pass

## Override to restore card state when it leaves this container.
func _restore_card_state(card: Card) -> void: pass

## Override to add custom acceptance rules. Called by [method can_accept_card].
func _check_conditions(card: Card) -> bool: return true

## Override to check placement rules that depend on the order of incoming cards.
func _check_group_conditions(group: Array[Card]) -> bool:
	for card in group:
		if not can_accept_card(card):
			return false
	return true

## Override to restrict when an individual card may leave this container.
func _check_release_conditions(_card: Card) -> bool: return true

## Override to restrict when a group of cards may leave this container together.
func _check_release_group_conditions(group: Array[Card]) -> bool:
	for card in group:
		if not can_release_card(card):
			return false
	return true

## Called after [method reorder_card] moves a card within this container.
func _handle_card_reordered(_card: Card, _old_index: int, _new_index: int) -> void: pass

## Override to connect custom signals when a card is registered.
func _connect_card_signals(card: Card) -> void: pass

## Override to disconnect custom signals when a card is unregistered.
func _disconnect_card_signals(card: Card) -> void: pass

#endregion


#region Internal

func _on_child_exiting(node: Node) -> void:
	if _suppress_auto_remove: return
	if not node is Card: return
	if not cards.has(node): return
	_unregister_card(node as Card)


func _on_shape_changed() -> void:
	if Engine.is_editor_hint():
		_queue_preview_layout_update()
		return
	if !cards.is_empty():
		arrange()


func _queue_preview_layout_update() -> void:
	update_minimum_size()
	if Engine.is_editor_hint():
		_get_editor_preview()._update_preview_visual_cards(self)
	queue_redraw()


func _compute_preview_layout(preview_cards: Array[Card]) -> ContainerShape.LayoutResult:
	if shape:
		var script = shape.get_script()
		if script and script.is_tool():
			return shape.compute_layout(preview_cards)

	return _compute_stacked_preview_layout(preview_cards)


func _compute_stacked_preview_layout(preview_cards: Array[Card]) -> ContainerShape.LayoutResult:
	var positions: Array[Vector2] = []
	var rotations: Array[float] = []
	for card in preview_cards:
		positions.append(card.pivot_offset)
		rotations.append(0.0)
	return ContainerShape.LayoutResult.new(positions, rotations)


func _get_layout_bounds(layout_cards: Array[Card], positions: Array[Vector2], rotations: Array[float]) -> Rect2:
	if shape:
		var script = shape.get_script()
		if script and script.is_tool():
			return shape.get_layout_bounds(layout_cards, ContainerShape.LayoutResult.new(positions, rotations))

	return _get_raw_layout_bounds(layout_cards, positions, rotations)


func _get_raw_layout_bounds(layout_cards: Array[Card], positions: Array[Vector2], rotations: Array[float]) -> Rect2:
	if layout_cards.is_empty() or positions.is_empty():
		return Rect2()

	var min_x := INF
	var max_x := -INF
	var min_y := INF
	var max_y := -INF
	var has_bounds := false

	for i in mini(layout_cards.size(), positions.size()):
		var card_position = positions[i]
		var half_size: Vector2 = layout_cards[i].size / 2.0
		var rot: float = rotations[i] if i < rotations.size() else 0.0
		var corners := [
			Vector2(-half_size.x, -half_size.y),
			Vector2(half_size.x, -half_size.y),
			Vector2(half_size.x, half_size.y),
			Vector2(-half_size.x, half_size.y)
		]
		for corner in corners:
			var rotated_corner: Vector2 = card_position + corner.rotated(rot)
			min_x = min(min_x, rotated_corner.x)
			max_x = max(max_x, rotated_corner.x)
			min_y = min(min_y, rotated_corner.y)
			max_y = max(max_y, rotated_corner.y)
			has_bounds = true

	if !has_bounds:
		return Rect2()
	return Rect2(Vector2(min_x, min_y), Vector2(max_x - min_x, max_y - min_y))


func _get_minimum_size() -> Vector2:
	if Engine.is_editor_hint() and preview_enabled:
		return _get_editor_preview()._get_preview_bounds(self).size

	if cards.is_empty() or _card_positions.is_empty():
		return Vector2.ZERO

	return _get_layout_bounds(cards, _card_positions, _card_rotations).size

func _update_card_layer_order() -> void:
	for i in range(cards.size()):
		var card = cards[i]
		if card._is_in_flight():
			continue
		card.z_index = i

#endregion


func _draw() -> void:
	if Engine.is_editor_hint() and preview_enabled:
		_get_editor_preview()._draw(self)


func _enter_tree() -> void:
	if Engine.is_editor_hint() and is_node_ready():
		_queue_preview_layout_update()


func _get_focus_navigation() -> ContainerFocusNavigation:
	if not _focus_navigation:
		_focus_navigation = ContainerFocusNavigation.new()
	return _focus_navigation
