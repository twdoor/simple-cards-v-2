## Owns and cancels the transform tweens for one Card.
@tool
class_name CardMotion extends RefCounted

const DEFAULT_POSITION_TRANSITION := Tween.TRANS_CUBIC
const DEFAULT_POSITION_EASE := Tween.EASE_OUT
const ROTATION_TRANSITION := Tween.TRANS_ELASTIC
const ROTATION_EASE := Tween.EASE_OUT
const SCALE_TRANSITION := Tween.TRANS_BOUNCE
const SCALE_EASE := Tween.EASE_OUT

# A transfer can span several layout tweens. Each caller waits on its own
# result so a replacement move can never complete an older request.
class Move:
	signal finished
	var done := false
	var arrived := false
	var style: CardMoveStyle
	var target: CardContainer
	var target_position: Vector2 = Vector2.INF
	var target_rotation_deg: float = 0.0
	var z_boost: int = 0
	var elevated: bool = false


var _move: Move
var _card: Card
var _scale_tween: Tween
var _rotation_tween: Tween
var _pos_tween: Tween
var _in_flight: bool = false


func _init(card: Card) -> void:
	_card = card


func is_in_flight() -> bool:
	return _in_flight


func begin_move(style: CardMoveStyle = null, target: CardContainer = null, z_boost: int = 0) -> Move:
	_cancel_position()
	_move = Move.new()
	_move.style = style
	_move.target = target
	_move.z_boost = z_boost
	return _move


func _resolve_move(arrived: bool) -> void:
	if not _move:
		return
	var move := _move
	_move = null
	move.done = true
	move.arrived = arrived
	if arrived:
		_card.move_completed.emit(_card)
	move.finished.emit()


func tween_scale(desired_scale: Vector2 = Vector2.ONE, duration: float = 0.2) -> void:
	if _scale_tween:
		_scale_tween.kill()
	if duration <= 0.0:
		_card.scale = desired_scale
		_scale_tween = null
		return
	_scale_tween = _card.create_tween().set_ease(SCALE_EASE).set_trans(SCALE_TRANSITION)
	_scale_tween.tween_property(_card, "scale", desired_scale, duration)
	_scale_tween.finished.connect(func(): _scale_tween = null, CONNECT_ONE_SHOT)


func tween_rotation(desired_rotation: float = 0, duration: float = 0.2) -> void:
	if _rotation_tween:
		_rotation_tween.kill()
	if duration <= 0.0:
		_card.rotation_degrees = desired_rotation
		_rotation_tween = null
		return
	_rotation_tween = _card.create_tween().set_ease(ROTATION_EASE).set_trans(ROTATION_TRANSITION)
	_rotation_tween.tween_property(_card, "rotation_degrees", desired_rotation, duration)
	_rotation_tween.finished.connect(func(): _rotation_tween = null, CONNECT_ONE_SHOT)


func tween_position(desired_position: Vector2, duration: float = .3, global: bool = false) -> void:
	_cancel_position()

	if duration <= 0.0:
		if global:
			_card.global_position = desired_position
		else:
			_card.position = desired_position
		_card._queue_interaction_state_sync()
		return

	_pos_tween = _create_position_tween()
	if global:
		_pos_tween.tween_property(_card, "global_position", desired_position, duration)
	else:
		_pos_tween.tween_property(_card, "position", desired_position, duration)
	_pos_tween.finished.connect(_on_position_finished, CONNECT_ONE_SHOT)


func tween_free(
	target_position: Vector2,
	target_rotation_deg: float,
	target_scale: Vector2,
	style: CardMoveStyle,
	global: bool
) -> CardTransfer:
	var resolved := CardMoveStyle._resolve_free(style)
	var transfer := CardTransfer.new()
	transfer.ok = true
	transfer.cards.append(_card)
	var move := begin_move(resolved, null, 0)
	transfer._attach_move(move)

	if resolved.duration <= 0.0 or not _card.is_inside_tree():
		if resolved.position_callable.is_valid():
			var instant_tween: Tween = resolved.position_callable.call(_card, target_position, 0.0)
			if instant_tween:
				instant_tween.kill()
		_apply_free_endpoint(target_position, target_rotation_deg, target_scale, global)
		transfer._mark_launched(true)
		transfer._seal(true)
		return transfer

	_kill_aux_tweens()
	var from_pos := _card.global_position if global else _card.position
	var from_rot := _card.rotation_degrees
	var rot_delta := wrapf(target_rotation_deg - from_rot, -180.0, 180.0)
	var from_scale := _card.scale

	if resolved.position_callable.is_valid():
		var custom_tween: Tween = resolved.position_callable.call(_card, target_position, resolved.duration)
		if custom_tween:
			_pos_tween = custom_tween
			_start_aux_tweens(from_rot + rot_delta, target_scale, resolved, resolved.duration)
			_pos_tween.finished.connect(
				_finish_free_motion.bind(target_position, target_rotation_deg, target_scale, global),
				CONNECT_ONE_SHOT
			)
		else:
			_apply_free_endpoint(target_position, target_rotation_deg, target_scale, global)
		transfer._mark_launched(true)
		transfer._seal(true)
		return transfer

	_pos_tween = _card.create_tween()
	_pos_tween.tween_method(func(weight: float) -> void:
		var pos := from_pos.lerp(target_position, weight)
		if resolved.arc_height != 0.0:
			var t := clampf(weight, 0.0, 1.0)
			pos += Vector2.UP * (4.0 * t * (1.0 - t) * resolved.arc_height)
		if global:
			_card.global_position = pos
		else:
			_card.position = pos
		_card.rotation_degrees = from_rot + rot_delta * weight
		_card.scale = from_scale.lerp(target_scale, weight)
	, 0.0, 1.0, resolved.duration).set_trans(resolved.transition).set_ease(resolved.ease)
	_pos_tween.finished.connect(
		_finish_free_motion.bind(target_position, target_rotation_deg, target_scale, global),
		CONNECT_ONE_SHOT
	)
	transfer._mark_launched(true)
	transfer._seal(true)
	return transfer


# Rearrangement replaces only the path. The current transfer still owns the
# completion, even if the new layout snaps to its destination immediately.
func apply_container_motion(
	target: CardContainer,
	target_position: Vector2,
	target_rotation_deg: float,
	duration: float,
	style: CardMoveStyle = null,
	delay: float = 0.0,
	arranging: bool = false,
	z_boost: int = 0
) -> void:
	if arranging and delay <= 0.0 and duration > 0.0:
		if (
			_move
			and _pos_tween
			and _pos_tween.is_valid()
			and _move.target == target
			and _move.target_position != Vector2.INF
			and _move.target_position.is_equal_approx(target_position)
			and is_zero_approx(wrapf(target_rotation_deg - _move.target_rotation_deg, -180.0, 180.0))
		):
			return
		if (
			not _move
			and not _pos_tween
			and not _rotation_tween
			and not _scale_tween
			and (not style or not style.position_callable.is_valid())
			and _card.position.is_equal_approx(target_position)
			and is_zero_approx(wrapf(target_rotation_deg - _card.rotation_degrees, -180.0, 180.0))
			and _card.scale.is_equal_approx(Vector2.ONE)
		):
			_card.position = target_position
			_card.rotation_degrees = target_rotation_deg
			_card.scale = Vector2.ONE
			return

	_stop_position_tween()
	_kill_aux_tweens()

	var effective_style: CardMoveStyle
	if _move and _move.style:
		effective_style = _move.style
	elif style:
		effective_style = style
	else:
		effective_style = CardMoveStyle.new()

	var effective_z_boost := z_boost
	if arranging:
		effective_z_boost = _move.z_boost if (_move and _move.elevated) else 0
	elif _move:
		_move.z_boost = z_boost

	if duration <= 0.0 and delay <= 0.0:
		if effective_style.position_callable.is_valid():
			var instant_tween: Tween = effective_style.position_callable.call(_card, target_position, 0.0)
			if instant_tween:
				instant_tween.kill()
		_finish_container_motion(target, target_position, target_rotation_deg, arranging)
		return

	if duration <= 0.0 and delay > 0.0:
		_pos_tween = _card.create_tween()
		_pos_tween.tween_interval(delay)
		_pos_tween.finished.connect(
			_finish_delayed_instant.bind(target, target_position, target_rotation_deg, effective_style, arranging),
			CONNECT_ONE_SHOT
		)
		return

	if effective_style.position_callable.is_valid():
		if _move:
			_move.target = target
			_move.target_position = target_position
			_move.target_rotation_deg = target_rotation_deg
		if delay > 0.0:
			_pos_tween = _card.create_tween()
			_pos_tween.tween_interval(delay)
			_pos_tween.finished.connect(
				_launch_custom_motion.bind(target, target_position, target_rotation_deg, duration, effective_style, effective_z_boost, arranging),
				CONNECT_ONE_SHOT
			)
		else:
			_launch_custom_motion(target, target_position, target_rotation_deg, duration, effective_style, effective_z_boost, arranging)
		return

	var from_center := _card.get_global_transform() * _card.pivot_offset
	var from_rot := _card.rotation_degrees
	var rot_delta := wrapf(target_rotation_deg - from_rot, -180.0, 180.0)
	var from_scale := _card.scale
	var animate_rot := not is_zero_approx(rot_delta)
	var animate_scale := not from_scale.is_equal_approx(Vector2.ONE)
	var has_arc := effective_style.arc_height != 0.0

	if _move:
		_move.target = target
		_move.target_position = target_position
		_move.target_rotation_deg = target_rotation_deg

	if delay <= 0.0 and effective_z_boost > 0:
		_enter_flight(target, effective_z_boost)

	_pos_tween = _card.create_tween()
	if delay > 0.0:
		_pos_tween.tween_interval(delay)
		if effective_z_boost > 0:
			_pos_tween.tween_callback(_enter_flight.bind(target, effective_z_boost))
	_pos_tween.tween_method(func(weight: float) -> void:
		if not is_instance_valid(target):
			return
		if animate_rot:
			_card.rotation_degrees = from_rot + rot_delta * weight
		if animate_scale:
			_card.scale = from_scale.lerp(Vector2.ONE, weight)
		# Interpolating the visual center keeps rotation from shifting the endpoint.
		var target_center := target.get_global_transform() * (target_position + _card.pivot_offset)
		var center := from_center.lerp(target_center, weight)
		if has_arc:
			var t := clampf(weight, 0.0, 1.0)
			center += Vector2.UP * (4.0 * t * (1.0 - t) * effective_style.arc_height)
		_card.global_position = center - _card.get_global_transform().basis_xform(_card.pivot_offset)
	, 0.0, 1.0, duration).set_trans(effective_style.transition).set_ease(effective_style.ease)
	_pos_tween.finished.connect(
		_finish_container_motion.bind(target, target_position, target_rotation_deg, false),
		CONNECT_ONE_SHOT
	)


func _launch_custom_motion(
	target: CardContainer,
	target_position: Vector2,
	target_rotation_deg: float,
	duration: float,
	style: CardMoveStyle,
	z_boost: int,
	arranging: bool
) -> void:
	_pos_tween = null
	if not is_instance_valid(target) or not is_instance_valid(_card):
		return
	if z_boost > 0:
		_enter_flight(target, z_boost)
	var from_rot := _card.rotation_degrees
	var rot_delta := wrapf(target_rotation_deg - from_rot, -180.0, 180.0)
	var custom_tween: Tween = style.position_callable.call(_card, target_position, duration)
	if custom_tween:
		_pos_tween = custom_tween
		_start_aux_tweens(from_rot + rot_delta, Vector2.ONE, style, duration)
		_pos_tween.finished.connect(
			_finish_container_motion.bind(target, target_position, target_rotation_deg, false),
			CONNECT_ONE_SHOT
		)
	else:
		_finish_container_motion(target, target_position, target_rotation_deg, arranging)


func _finish_delayed_instant(
	target: CardContainer,
	target_position: Vector2,
	target_rotation_deg: float,
	style: CardMoveStyle,
	arranging: bool
) -> void:
	_pos_tween = null
	if not is_instance_valid(target) or not is_instance_valid(_card):
		return
	if style.position_callable.is_valid():
		var instant_tween: Tween = style.position_callable.call(_card, target_position, 0.0)
		if instant_tween:
			instant_tween.kill()
	_finish_container_motion(target, target_position, target_rotation_deg, arranging)


func _enter_flight(target: CardContainer, z_boost: int) -> void:
	_in_flight = true
	if _move:
		_move.elevated = true
	if is_instance_valid(target):
		_card.z_index = maxi(0, target.get_card_index(_card)) + z_boost


func _start_aux_tweens(target_rotation_deg: float, target_scale: Vector2, style: CardMoveStyle, duration: float) -> void:
	_kill_aux_tweens()
	_rotation_tween = _card.create_tween().set_trans(style.transition).set_ease(style.ease)
	_rotation_tween.tween_property(_card, "rotation_degrees", target_rotation_deg, duration)
	_rotation_tween.finished.connect(func(): _rotation_tween = null, CONNECT_ONE_SHOT)
	_scale_tween = _card.create_tween().set_trans(style.transition).set_ease(style.ease)
	_scale_tween.tween_property(_card, "scale", target_scale, duration)
	_scale_tween.finished.connect(func(): _scale_tween = null, CONNECT_ONE_SHOT)


func _kill_aux_tweens() -> void:
	if _rotation_tween:
		_rotation_tween.kill()
		_rotation_tween = null
	if _scale_tween:
		_scale_tween.kill()
		_scale_tween = null


func _finish_free_motion(
	target_position: Vector2,
	target_rotation_deg: float,
	target_scale: Vector2,
	global: bool
) -> void:
	_pos_tween = null
	_kill_aux_tweens()
	_apply_free_endpoint(target_position, target_rotation_deg, target_scale, global)


func _apply_free_endpoint(
	target_position: Vector2,
	target_rotation_deg: float,
	target_scale: Vector2,
	global: bool
) -> void:
	if global:
		_card.global_position = target_position
	else:
		_card.position = target_position
	_card.rotation_degrees = target_rotation_deg
	_card.scale = target_scale
	_on_position_finished()
	_resolve_move(true)


func _finish_container_motion(
	target: CardContainer,
	target_position: Vector2,
	target_rotation_deg: float,
	arranging: bool
) -> void:
	_pos_tween = null
	_in_flight = false
	_kill_aux_tweens()
	_card.position = target_position
	_card.rotation_degrees = target_rotation_deg
	_card.scale = Vector2.ONE
	if is_instance_valid(target) and _card.get_parent() == target:
		target._update_card_layer_order()
	_on_position_finished()
	if arranging and _move:
		# A sibling may still be exiting the tree. A resumed caller can reparent
		# this card only after Godot unlocks the parent's child list.
		_move.style = null
		_move.target_position = Vector2.INF
		_finish_arrangement.call_deferred(_move)
		return
	_resolve_move(true)


func _finish_arrangement(move: Move) -> void:
	if _move == move and not _pos_tween:
		_resolve_move(true)


func _create_position_tween() -> Tween:
	return _card.create_tween().set_ease(DEFAULT_POSITION_EASE).set_trans(DEFAULT_POSITION_TRANSITION)


func _on_position_finished() -> void:
	_pos_tween = null
	_card._queue_interaction_state_sync()


func cancel() -> void:
	_kill_aux_tweens()
	_cancel_position()


func _cancel_position() -> void:
	var was_in_flight := _in_flight
	var prior_target: CardContainer = _move.target if _move else null
	_in_flight = false
	_stop_position_tween()
	if was_in_flight and is_instance_valid(prior_target) and is_instance_valid(_card) and _card.get_parent() == prior_target:
		prior_target._update_card_layer_order()
	_resolve_move(false)


func _stop_position_tween() -> void:
	if _pos_tween:
		_pos_tween.kill()
		_pos_tween = null
