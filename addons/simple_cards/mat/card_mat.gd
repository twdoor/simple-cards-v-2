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

func _enter_tree() -> void:
	if Engine.is_editor_hint(): return
	CardGlobal._register_drop_target(self)


func _ready() -> void:
	mouse_entered.connect(_on_mouse_entered)
	mouse_exited.connect(_on_mouse_exited)


func _on_drag_entered(card: Card) -> void:
	card_entered.emit(card)
	_handle_card_entered(card)


func _on_drag_exited(card: Card) -> void:
	card_exited.emit(card)
	_handle_card_exited(card)


func _on_drag_dropped(card: Card, source: Node) -> void:
	var drag_source := source as CardContainer
	if not is_instance_valid(card) or (card.get_parent() as CardContainer) != drag_source:
		return
	var group: Array[Card] = [card]
	if drag_source is CardHand:
		var stack := (drag_source as CardHand).get_drag_stack()
		if not stack.is_empty() and stack.front() == card:
			group = stack
	card_dropped.emit(drag_source, group)
	_handle_dropped_group(drag_source, group)


func _on_mouse_entered() -> void:
	mat_hovered.emit()
	_handle_mat_hovered()


func _on_mouse_exited() -> void:
	mat_unhovered.emit()
	_handle_mat_unhovered()


func _exit_tree() -> void:
	if not Engine.is_editor_hint():
		CardGlobal._unregister_drop_target(self)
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
