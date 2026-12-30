## A single-card container that detects when a held card is dropped on it.
##
## Supports locking, swap-on-drop, abandon-on-empty-space, and custom placement rules.
## Override [method _check_conditions] to add game-specific validation.
@tool @icon("uid://campsjrxwba25")
class_name CardSlot extends CardContainer


#region Signals

## Emitted when a held card starts hovering over this slot.
signal card_entered(card: Card)
## Emitted when a held card stops hovering over this slot.
signal card_exited(card: Card)
## Emitted when a dragged card is dropped on and accepted by this slot (including self-drops and swaps).
signal card_dropped_on(card: Card)
## Emitted when the slot's locked state changes.
signal slot_lock_changed(is_locked: bool)
## Emitted when mouse enters slot area.
signal slot_hovered()
## Emitted when mouse exits slot area.
signal slot_unhovered()
## Emitted when cards are swapped.
signal slot_swapped(old_card: Card, new_card: Card)
## Emitted when a drop is rejected. Calling [method can_accept_card] does not emit this signal.
signal card_rejected(card: Card, reason: String)
## Emitted when a card is abandoned (dropped on empty space with abandon enabled).
signal card_abandoned(card: Card)

#endregion


#region Exports

## When true, blocks both drag-and-drop and programmatic transfers into and out of this slot
## via [method can_accept_card] and [method CardContainer.can_release_card].
@export var slot_locked: bool = false:
	set(value):
		if slot_locked == value:
			return
		slot_locked = value
		slot_lock_changed.emit(slot_locked)
		_handle_slot_lock_changed(slot_locked)

## When false, dropping a card on an occupied slot is rejected instead of swapping.
@export var allow_swap: bool = true

## When true, cards dropped on empty space will be removed from the slot.
@export var abandon_on_empty_space: bool = false

## The node to reparent abandoned cards to. If null, uses this slot's parent.
@export var abandon_reparent_target: Node = null

#endregion


var _card_originated_from_this_slot: bool = false


#region Setup

func _validate_property(property: Dictionary) -> void:
	super._validate_property(property)
	if property.name in ["max_cards", "shape"]:
		property.usage = PROPERTY_USAGE_NO_EDITOR


## CardSlot is fixed at 1 card. Any other value is ignored.
func _clamp_max_cards(_value: int) -> int:
	return 1


func _init() -> void:
	max_cards = 1
	card_move_duration = 0.15


func _container_ready() -> void:
	max_cards = 1

	CardGlobal.holding_card.connect(_on_card_held)
	CardGlobal.dropped_card.connect(_on_card_dropped)

	mouse_entered.connect(_on_mouse_entered)
	mouse_exited.connect(_on_mouse_exited)

	for child in get_children():
		if child is Card and !cards.has(child):
			cards.append(child)
			_connect_card_signals(child)

	if !cards.is_empty():
		arrange(0)


func _enter_tree() -> void:
	super._enter_tree()
	if Engine.is_editor_hint(): return
	CardGlobal._register_drop_target(self)


func _exit_tree() -> void:
	super._exit_tree()
	if Engine.is_editor_hint(): return
	CardGlobal._unregister_drop_target(self)
	if CardGlobal.holding_card.is_connected(_on_card_held):
		CardGlobal.holding_card.disconnect(_on_card_held)
	if CardGlobal.dropped_card.is_connected(_on_card_dropped):
		CardGlobal.dropped_card.disconnect(_on_card_dropped)

#endregion


#region Public API

## Locks the slot, preventing cards from being placed or removed.
func lock() -> void:
	slot_locked = true

## Unlocks the slot.
func unlock() -> void:
	slot_locked = false

## Returns whether the slot is currently locked.
func is_locked() -> bool:
	return slot_locked

## Returns the card in this slot, or [code]null[/code] if empty.
func get_card() -> Card:
	return get_card_at(-1)


## Swaps cards between this slot and another slot synchronously.
## Fails if either slot is locked, empty, or rejects the incoming card.
func swap_with(other_slot: CardSlot, style: CardMoveStyle = null) -> CardTransfer:
	if not is_instance_valid(other_slot) or other_slot == self:
		return CardTransfer._rejected()
	if slot_locked or other_slot.slot_locked:
		return CardTransfer._rejected()
	if is_empty() or other_slot.is_empty():
		return CardTransfer._rejected()

	var this_card := cards[0]
	var other_card := other_slot.cards[0]
	if not can_release_card(this_card) or not other_slot.can_release_card(other_card):
		return CardTransfer._rejected()
	if not _check_conditions(other_card) or not other_slot._check_conditions(this_card):
		return CardTransfer._rejected()

	return _execute_swap(other_card, other_slot, style, true)

#endregion


#region Acceptance Override

## Returns whether the slot can accept this card without swapping. Use the return value
## for placement previews. Only rejected drops trigger [signal card_rejected].
func can_accept_card(card: Card) -> bool:
	if cards.has(card): return false
	if slot_locked: return false
	if !_check_conditions(card): return false
	if is_full(): return false
	return true


## Override to add custom placement rules. Called by [method can_accept_card].
func _check_conditions(card: Card) -> bool:
	return true


func _check_release_conditions(_card: Card) -> bool:
	return not slot_locked

#endregion


#region Layout Override

## Centers the card in the slot.
func get_card_target_position(card: Card) -> Vector2:
	return size / 2.0 - card.pivot_offset


func get_card_target_rotation(_card: Card) -> float:
	return 0.0

#endregion


#region Drop Detection

func _on_drag_entered(card: Card) -> void:
	card_entered.emit(card)
	_handle_card_entered(card)


func _on_drag_exited(card: Card) -> void:
	card_exited.emit(card)
	_handle_card_exited(card)


func _on_drag_dropped(card: Card, source: Node) -> void:
	if card.get_parent() != source:
		return
	if source == self:
		_card_originated_from_this_slot = false
	_handle_drop(card)


func _on_card_held(card: Card) -> void:
	if slot_locked and cards.has(card):
		_card_originated_from_this_slot = false
		_force_return_card.call_deferred(card)
		return

	_card_originated_from_this_slot = cards.has(card)


func _on_card_dropped() -> void:
	if _card_originated_from_this_slot and not cards.is_empty():
		var card := cards[0]
		if card.get_parent() == self:
			if abandon_on_empty_space and CardGlobal._last_drop_target == null:
				_abandon_card(card)
			else:
				_settle_card(card, card_move_duration)

	_card_originated_from_this_slot = false

#endregion


#region Drop Handling

func _handle_drop(incoming: Card) -> void:
	var source := incoming.get_parent()
	if source is CardHand and source._is_dragging_stack(incoming):
		_reject_card(incoming, "slot_full")
		_return_to_source(incoming)
		return

	if source == self and cards.has(incoming):
		_settle_card(incoming, card_move_duration)
		card_dropped_on.emit(incoming)
		_handle_card_dropped_on(incoming)
		return

	if slot_locked:
		_reject_card(incoming, "slot_locked")
		_return_to_source(incoming)
		return

	if !_check_conditions(incoming):
		_reject_card(incoming, "failed_conditions")
		_return_to_source(incoming)
		return

	if cards.is_empty():
		if source is CardContainer and not source.can_release_card(incoming):
			_reject_card(incoming, "source_rejected")
			_return_to_source(incoming)
			return
		add_card(incoming)
		card_dropped_on.emit(incoming)
		_handle_card_dropped_on(incoming)
		return

	if allow_swap:
		if source is CardContainer:
			if not source.can_release_card(incoming) or not source._check_conditions(cards[0]):
				_reject_card(incoming, "source_rejected")
				_return_to_source(incoming)
				return
		_execute_swap(incoming, source, null, false)
		card_dropped_on.emit(incoming)
		_handle_card_dropped_on(incoming)
		return

	_reject_card(incoming, "slot_full")
	_return_to_source(incoming)


func _execute_swap(incoming: Card, source: Node, style: CardMoveStyle, emit_source_swapped: bool) -> CardTransfer:
	var old_card := cards[0]
	var source_container := source as CardContainer
	var source_index := -1
	if source_container:
		source_index = source_container.get_card_index(incoming)

	var target_style := CardMoveStyle._resolve(style, self)
	var source_style := CardMoveStyle._resolve(style, source_container) if source_container else target_style

	var old_center := old_card.get_global_transform() * old_card.pivot_offset
	var old_rot := old_card._get_global_rotation_degrees()
	var old_scale := old_card.scale
	var incoming_center := incoming.get_global_transform() * incoming.pivot_offset
	var incoming_rot := incoming._get_global_rotation_degrees()
	var incoming_scale := incoming.scale

	_stop_card_idle(old_card)
	if source_container:
		source_container._stop_card_idle(incoming)

	_suppress_auto_remove = true
	if source_container:
		source_container._suppress_auto_remove = true

	_raw_unregister(old_card)
	if source_container:
		source_container._raw_unregister(incoming)

	incoming._reparent_to(self)
	incoming._apply_move_face(target_style.face)
	old_card._reparent_to(source)
	if source_container:
		old_card._apply_move_face(source_style.face)

	_raw_register(incoming)
	if source_container:
		source_container._raw_register(old_card, source_index)

	incoming._set_global_rotation_degrees(incoming_rot)
	incoming.scale = incoming_scale
	incoming.global_position = incoming_center - incoming.get_global_transform().basis_xform(incoming.pivot_offset)
	old_card._set_global_rotation_degrees(old_rot)
	old_card.scale = old_scale
	old_card.global_position = old_center - old_card.get_global_transform().basis_xform(old_card.pivot_offset)

	_suppress_auto_remove = false
	if source_container:
		source_container._suppress_auto_remove = false

	_compute_layout()
	_update_card_layer_order()
	if source_container:
		source_container._compute_layout()
		for c in source_container.cards:
			if c == old_card or c.holding:
				continue
			source_container._settle_card(c, source_style.duration)
		source_container._update_card_layer_order()

	# Emit signals after both containers have committed state.
	_handle_card_removed(old_card, 0)
	card_removed.emit(old_card, 0)
	_handle_card_added(incoming, 0)
	card_added.emit(incoming, 0)
	if source_container:
		source_container._handle_card_removed(incoming, source_index)
		source_container.card_removed.emit(incoming, source_index)
		source_container._handle_card_added(old_card, source_index)
		source_container.card_added.emit(old_card, source_index)
	slot_swapped.emit(old_card, incoming)
	_handle_slot_swapped(old_card, incoming)
	if emit_source_swapped and source_container is CardSlot:
		var other_slot := source_container as CardSlot
		other_slot.slot_swapped.emit(incoming, old_card)
		other_slot._handle_slot_swapped(incoming, old_card)

	var transfer := CardTransfer.new()
	transfer.ok = true
	transfer.cards.append(incoming)
	transfer.cards.append(old_card)

	if is_instance_valid(incoming) and incoming.get_parent() == self and has_card(incoming):
		var in_boost := target_style.flight_z_boost if target_style.flight_z_boost > 0 else 0
		var in_move := incoming._get_motion().begin_move(target_style, self, in_boost)
		transfer._attach_move(in_move)
		incoming._get_motion().apply_container_motion(
			self,
			get_card_target_position(incoming),
			get_card_target_rotation(incoming),
			target_style.duration,
			target_style,
			0.0,
			false,
			in_boost
		)
		incoming._queue_interaction_state_sync()
		_start_card_idle(incoming, target_style.duration)
	else:
		transfer._mark_interrupted()

	if source_container and is_instance_valid(old_card) and old_card.get_parent() == source_container and source_container.has_card(old_card):
		var out_boost := (source_style.flight_z_boost + 1) if source_style.flight_z_boost > 0 else 0
		var out_move := old_card._get_motion().begin_move(source_style, source_container, out_boost)
		transfer._attach_move(out_move)
		old_card._get_motion().apply_container_motion(
			source_container,
			source_container.get_card_target_position(old_card),
			source_container.get_card_target_rotation(old_card),
			source_style.duration,
			source_style,
			0.0,
			false,
			out_boost
		)
		old_card._queue_interaction_state_sync()
		source_container._start_card_idle(old_card, source_style.duration)

	transfer._mark_launched(true)
	transfer._seal(true)
	return transfer


func _reject_card(card: Card, reason: String) -> void:
	card_rejected.emit(card, reason)
	_handle_card_rejected(card, reason)

## Returns a card to its source container for re-settling.
func _return_to_source(card: Card) -> void:
	var parent = card.get_parent()
	if parent is CardContainer:
		parent.arrange()


## Forces a card back to this slot (used when dragging from a locked slot).
func _force_return_card(card: Card) -> void:
	if cards.has(card):
		card.holding = false
		_settle_card(card, card_move_duration)
		if CardGlobal.current_held_item == card:
			CardGlobal._cancel_drag()


## Removes the card from the slot and reparents it to [member abandon_reparent_target].
func _abandon_card(card: Card) -> void:
	if !card: return
	var target = abandon_reparent_target if abandon_reparent_target else get_parent()
	if not remove_card(card, target):
		return
	card.rotation = 0.0
	card.scale = Vector2.ONE
	card_abandoned.emit(card)
	_handle_card_abandoned(card)

#endregion


#region Signal Management

func _connect_card_signals(card: Card) -> void:
	if not card.card_clicked.is_connected(_on_card_clicked):
		card.card_clicked.connect(_on_card_clicked)


func _disconnect_card_signals(card: Card) -> void:
	if card.card_clicked.is_connected(_on_card_clicked):
		card.card_clicked.disconnect(_on_card_clicked)


## Called when the card in the slot is clicked. Override to implement custom action.
func _on_card_clicked(card: Card) -> void:
	pass


func _on_mouse_entered() -> void:
	slot_hovered.emit()
	_handle_slot_hovered()

func _on_mouse_exited() -> void:
	slot_unhovered.emit()
	_handle_slot_unhovered()

#endregion

#region Overridable Callbacks

## Called when a held card starts hovering over this slot (paired with [signal card_entered]).
## Override for custom behavior such as drop highlights; use [method CardContainer._handle_card_added] for cards entering the slot.
func _handle_card_entered(card: Card) -> void: pass

## Called when a held card stops hovering over this slot (paired with [signal card_exited]).
## Override for custom behavior; use [method CardContainer._handle_card_removed] for cards leaving the slot.
func _handle_card_exited(card: Card) -> void: pass

## Called after a dragged card is dropped on and accepted by this slot (paired with [signal card_dropped_on]).
## Override for custom behavior.
func _handle_card_dropped_on(card: Card) -> void: pass

## Called after the slot's lock state changes (paired with [signal slot_lock_changed]).
## Override for custom behavior.
func _handle_slot_lock_changed(is_locked: bool) -> void: pass

## Called when the mouse enters the slot area (paired with [signal slot_hovered]).
## Override for custom behavior.
func _handle_slot_hovered() -> void: pass

## Called when the mouse exits the slot area (paired with [signal slot_unhovered]).
## Override for custom behavior.
func _handle_slot_unhovered() -> void: pass

## Called after cards are swapped (paired with [signal slot_swapped]).
## Override for custom behavior.
func _handle_slot_swapped(old_card: Card, new_card: Card) -> void: pass

## Called when a drop is rejected (paired with [signal card_rejected]).
## Override for custom behavior.
func _handle_card_rejected(card: Card, reason: String) -> void: pass

## Called after a card is abandoned to empty space (paired with [signal card_abandoned]).
## Override for custom behavior.
func _handle_card_abandoned(card: Card) -> void: pass

#endregion
