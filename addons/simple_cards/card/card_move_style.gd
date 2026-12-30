## Reusable movement recipe for container transfers and standalone [Card] motion.
##
## Assign a [CardMoveStyle] to [member CardContainer.move_style] in the Inspector,
## or build one inline using the static presets and chainable [code]with_*[/code]
## methods. Every [code]with_*[/code] helper returns a modified copy so shared
## styles and [code].tres[/code] resources are never mutated.
@tool
class_name CardMoveStyle extends Resource

## Face applied to a card when it enters a container.
enum Face {
	## Inherit the target container's [member CardContainer.entry_face].
	DEFAULT = -1,
	## Keep the card's current face.
	KEEP = 0,
	## Show the front face on entry.
	FRONT = 1,
	## Show the back face on entry.
	BACK = 2,
}

## Flight duration in seconds. [code]-1[/code] inherits the target container's
## [member CardContainer.card_move_duration]. [code]0[/code] snaps immediately.
@export var duration: float = -1.0

## Face applied on entry. [constant Face.DEFAULT] inherits the target container's
## [member CardContainer.entry_face].
@export var face: Face = Face.DEFAULT

## Tween transition curve used for movement interpolation.
@export var transition: Tween.TransitionType = Tween.TRANS_CUBIC

## Tween easing mode used for movement interpolation.
@export var ease: Tween.EaseType = Tween.EASE_OUT

## Peak upward screen-space arc offset in pixels during flight.
@export var arc_height: float = 0.0

## Temporary [member CanvasItem.z_index] offset added while a card is in flight.
## Set to [code]0[/code] to disable in-flight elevation.
@export var flight_z_boost: int = 100

## Optional custom position animation override.
## Signature: [code](card: Card, target_pos: Vector2, duration: float) -> Tween[/code].
## Return [code]null[/code] for an instant snap.
var position_callable: Callable


## Returns a style that snaps immediately to the destination.
static func instant() -> CardMoveStyle:
	var style := CardMoveStyle.new()
	style.duration = 0.0
	return style


## Returns a style with the given flight duration in seconds.
static func timed(p_duration: float) -> CardMoveStyle:
	var style := CardMoveStyle.new()
	style.duration = p_duration
	return style


## Returns a style that flips cards to their front face on entry.
static func face_up(p_duration: float = -1.0) -> CardMoveStyle:
	var style := CardMoveStyle.new()
	style.duration = p_duration
	style.face = Face.FRONT
	return style


## Returns a style that flips cards to their back face on entry.
static func face_down(p_duration: float = -1.0) -> CardMoveStyle:
	var style := CardMoveStyle.new()
	style.duration = p_duration
	style.face = Face.BACK
	return style


## Returns a style with an upward arc in pixels and optional duration.
static func arc(p_height: float, p_duration: float = -1.0) -> CardMoveStyle:
	var style := CardMoveStyle.new()
	style.arc_height = p_height
	style.duration = p_duration
	return style


## Returns a copy with [member duration] set to [param p_duration].
func with_duration(p_duration: float) -> CardMoveStyle:
	var copy := _clone()
	copy.duration = p_duration
	return copy


## Returns a copy with [member face] set to [param p_face].
func with_face(p_face: Face) -> CardMoveStyle:
	var copy := _clone()
	copy.face = p_face
	return copy


## Returns a copy with [member transition] and [member ease] updated.
func with_curve(p_transition: Tween.TransitionType, p_ease: Tween.EaseType = Tween.EASE_OUT) -> CardMoveStyle:
	var copy := _clone()
	copy.transition = p_transition
	copy.ease = p_ease
	return copy


## Returns a copy with [member arc_height] set to [param p_height].
func with_arc(p_height: float) -> CardMoveStyle:
	var copy := _clone()
	copy.arc_height = p_height
	return copy


## Returns a copy with [member flight_z_boost] set to [param p_boost].
func with_z_boost(p_boost: int) -> CardMoveStyle:
	var copy := _clone()
	copy.flight_z_boost = p_boost
	return copy


## Returns a copy with [member position_callable] set to [param p_callable].
func with_path(p_callable: Callable) -> CardMoveStyle:
	var copy := _clone()
	copy.position_callable = p_callable
	return copy


static func _resolve(override: CardMoveStyle, container: CardContainer) -> CardMoveStyle:
	var base: CardMoveStyle
	if override:
		base = override._clone()
	elif container and container.move_style:
		base = container.move_style._clone()
	else:
		base = CardMoveStyle.new()

	if base.duration < 0.0:
		if container and container.move_style and container.move_style.duration >= 0.0:
			base.duration = container.move_style.duration
		elif container:
			base.duration = container.card_move_duration
		else:
			base.duration = 0.3

	if base.face == Face.DEFAULT:
		if container and container.move_style and container.move_style.face != Face.DEFAULT:
			base.face = container.move_style.face
		elif container:
			base.face = container.entry_face
		else:
			base.face = Face.KEEP

	return base


static func _resolve_free(style: CardMoveStyle, fallback_duration: float = 0.3) -> CardMoveStyle:
	var base := style._clone() if style else CardMoveStyle.new()
	if base.duration < 0.0:
		base.duration = fallback_duration
	return base


func _clone() -> CardMoveStyle:
	var copy := CardMoveStyle.new()
	copy.duration = duration
	copy.face = face
	copy.transition = transition
	copy.ease = ease
	copy.arc_height = arc_height
	copy.flight_z_boost = flight_z_boost
	copy.position_callable = position_callable
	return copy
