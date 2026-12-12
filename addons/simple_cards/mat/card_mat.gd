##A simple panel that detects when cards are dropped on it
@icon("uid://bukyt18o5dnp2")
class_name CardMat extends Panel

##Emitted when a card starts hovering over this mat
signal card_entered(card: Card)
##Emitted when a card stops hovering over this mat
signal card_exited(card: Card)
## Emitted with the original container (if any) and the full group dropped on this mat.
signal card_dropped(source: CardContainer, group: Array[Card])
##Emitted when mouse enters mat area
signal mat_hovered()
##Emitted when mouse exits mat area
signal mat_unhovered()

var _card_over: bool = false
var _card_currently_over: Card = null
var _drag_source: CardContainer

func _ready() -> void:
	CardGlobal.holding_card.connect(_on_holding_card)
	CardGlobal.dropped_card.connect(_on_card_dropped)
	
	mouse_entered.connect(_on_mouse_entered)
	mouse_exited.connect(_on_mouse_exited)
	
	set_process(false)


func _process(_delta: float) -> void:
	var cursor_pos = CardGlobal.get_cursor_position()
	var is_over = get_global_rect().has_point(cursor_pos)
	
	if is_over and not _card_over:
		_card_over = true
		_card_currently_over = CardGlobal.current_held_item
		card_entered.emit(_card_currently_over)
		_handle_card_entered(_card_currently_over)
	
	elif not is_over and _card_over:
		_card_over = false
		if _card_currently_over:
			card_exited.emit(_card_currently_over)
			_handle_card_exited(_card_currently_over)
		_card_currently_over = null


func _on_holding_card(card: Card) -> void:
	_drag_source = card.get_parent() as CardContainer
	set_process(true)


func _on_card_dropped() -> void:
	var lead := _card_currently_over
	# Another overlapping drop target may already have accepted the group.
	if _card_over and is_instance_valid(lead) and (lead.get_parent() as CardContainer) == _drag_source:
		var group: Array[Card] = [lead]
		if _drag_source is CardHand:
			var stack := (_drag_source as CardHand).get_drag_stack()
			if not stack.is_empty() and stack.front() == lead:
				group = stack
		card_dropped.emit(_drag_source, group)
		_handle_dropped_group(_drag_source, group)

	_card_over = false
	_card_currently_over = null
	_drag_source = null
	set_process(false)

func _on_mouse_entered() -> void:
	mat_hovered.emit()
	_handle_mat_hovered()

func _on_mouse_exited() -> void:
	mat_unhovered.emit()
	_handle_mat_unhovered()


func _exit_tree() -> void:
	if CardGlobal.holding_card.is_connected(_on_holding_card):
		CardGlobal.holding_card.disconnect(_on_holding_card)
	if CardGlobal.dropped_card.is_connected(_on_card_dropped):
		CardGlobal.dropped_card.disconnect(_on_card_dropped)
	if mouse_entered.is_connected(_on_mouse_entered):
		mouse_entered.disconnect(_on_mouse_entered)
	if mouse_exited.is_connected(_on_mouse_exited):
		mouse_exited.disconnect(_on_mouse_exited)

#region Overridable Callbacks

## Called after a group is dropped. Override for custom behavior.
func _handle_dropped_group(source: CardContainer, group: Array[Card]) -> void: pass

## Called after a card entered the mat. Override for custom behavior.
func _handle_card_entered(card: Card) -> void: pass

## Called after a card exited the mat. Override for custom behavior.
func _handle_card_exited(card: Card) -> void: pass

## Called after the mouse entered the mat. Override for custom behavior.
func _handle_mat_hovered() -> void: pass

## Called after the mouse exited the mat. Override for custom behavior.
func _handle_mat_unhovered() -> void: pass

#endregion
