## Keep the pick shape fixed while the visible card lifts and flips.
extends Area3D

@onready var card: CardMesh3D = $Card
@onready var rest := card.position

var flipped := false
var lift_tween: Tween
var flip_tween: Tween
var original: StandardCardResource


func _enter_tree() -> void:
	# Leave the deck resource untouched and duplicate before the first bake.
	original = $Card.card_data
	$Card.card_data = original.duplicate()


func _ready() -> void:
	mouse_entered.connect(_lift.bind(rest + Vector3.UP * 0.095))
	mouse_exited.connect(_lift.bind(rest))


func _input_event(_camera: Camera3D, event: InputEvent, _point: Vector3, _normal: Vector3, _shape: int) -> void:
	if not event is InputEventMouseButton or not event.pressed:
		return
	if event.button_index == MOUSE_BUTTON_LEFT:
		_flip(not flipped)
	elif event.button_index == MOUSE_BUTTON_RIGHT:
		var data := card.card_data as StandardCardResource
		var next := (int(data.current_modifier) + 1) % StandardCardResource.Modifier.size()
		data.current_modifier = next as StandardCardResource.Modifier
		card.refresh_layout()


func _flip(show_back: bool) -> void:
	flipped = show_back
	if flip_tween:
		flip_tween.kill()
	flip_tween = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	flip_tween.tween_property(card, "rotation:y", PI if flipped else 0.0, 0.35)


func _lift(target: Vector3) -> void:
	if lift_tween:
		lift_tween.kill()
	lift_tween = create_tween().set_trans(Tween.TRANS_SINE)
	lift_tween.tween_property(card, "position", target, 0.13)


func reset() -> void:
	_flip(false)
	_lift(rest)
	card.card_data.current_modifier = original.current_modifier
	card.refresh_layout()
