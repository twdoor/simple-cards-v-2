## Owns and cancels the transform tweens for one Card.
@tool
class_name CardMotion extends RefCounted

const POSITION_TRANSITION := Tween.TRANS_CUBIC
const POSITION_EASE := Tween.EASE_OUT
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
	var position_callable: Callable
	var deferred_origin := Vector2.INF


var _move: Move
var _card: Card
var _scale_tween: Tween
var _rotation_tween: Tween
var _pos_tween: Tween


func _init(card: Card) -> void:
	_card = card


func begin_move(position_callable: Callable = Callable(), defer_layout: bool = false) -> Move:
	_move = Move.new()
	_move.position_callable = position_callable
	if defer_layout:
		_move.deferred_origin = _card.global_position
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
	_scale_tween = _card.create_tween().set_ease(SCALE_EASE).set_trans(SCALE_TRANSITION)
	_scale_tween.tween_property(_card, "scale", desired_scale, duration)
	_scale_tween.finished.connect(func(): _scale_tween = null, CONNECT_ONE_SHOT)

func tween_rotation(desired_rotation: float = 0, duration: float = 0.2) -> void:
	if _rotation_tween:
		_rotation_tween.kill()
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

func tween_to_container_position(target: CardContainer, target_position: Vector2, duration: float = .3, emit_complete: bool = false) -> void:
	_cancel_position()
	if emit_complete:
		begin_move()
	apply_container_position(target, target_position, duration)


# Rearrangement replaces only the path. The current transfer still owns the
# completion, even if the new layout snaps to its destination immediately.
func apply_container_position(
	target: CardContainer, target_position: Vector2, duration: float, arranging: bool = false
) -> void:
	_stop_position_tween()
	if _move and _move.deferred_origin != Vector2.INF:
		_card.global_position = _move.deferred_origin
		_move.deferred_origin = Vector2.INF

	if _move and _move.position_callable.is_valid():
		_pos_tween = _move.position_callable.call(_card, target_position, duration)
		if duration <= 0.0:
			_stop_position_tween()
	elif duration > 0.0:
		var from_center := _card.get_global_transform() * _card.pivot_offset
		_pos_tween = _create_position_tween()
		_pos_tween.tween_method(func(weight: float) -> void:
			if not is_instance_valid(target):
				return
			# Interpolating the visual center keeps rotation from shifting the endpoint.
			var target_center := target.get_global_transform() * (target_position + _card.pivot_offset)
			_card.global_position = from_center.lerp(target_center, weight) - _card.get_global_transform().basis_xform(_card.pivot_offset)
		, 0.0, 1.0, duration)

	if _pos_tween:
		_pos_tween.finished.connect(_finish_container_position.bind(target_position), CONNECT_ONE_SHOT)
	else:
		_finish_container_position(target_position, arranging)


func _finish_container_position(target_position: Vector2, arranging: bool = false) -> void:
	_card.position = target_position
	_on_position_finished()
	if arranging and _move:
		# A sibling may still be exiting the tree. A resumed caller can reparent
		# this card only after Godot unlocks the parent's child list.
		_move.position_callable = Callable()
		_finish_arrangement.call_deferred(_move)
		return
	_resolve_move(true)


func _finish_arrangement(move: Move) -> void:
	if _move == move and not _pos_tween:
		_resolve_move(true)


func _create_position_tween() -> Tween:
	return _card.create_tween().set_ease(POSITION_EASE).set_trans(POSITION_TRANSITION)


func _on_position_finished() -> void:
	_pos_tween = null
	_card._queue_interaction_state_sync()


func cancel() -> void:
	if _scale_tween:
		_scale_tween.kill()
		_scale_tween = null
	if _rotation_tween:
		_rotation_tween.kill()
		_rotation_tween = null
	_cancel_position()


func _cancel_position() -> void:
	_stop_position_tween()
	_resolve_move(false)


func _stop_position_tween() -> void:
	if _pos_tween:
		_pos_tween.kill()
		_pos_tween = null
