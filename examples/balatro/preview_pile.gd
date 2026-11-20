@tool
extends CardPile

signal clicked()

var click_enabled: bool = true:
	set(value):
		click_enabled = value
		_update_card_input()

var _card_mouse_filters: Dictionary[Card, Control.MouseFilter] = {}
var _card_drag_states: Dictionary[Card, bool] = {}


func _connect_card_signals(card: Card) -> void:
	card.card_clicked.connect(_on_card_clicked)
	_card_mouse_filters[card] = card.mouse_filter
	_card_drag_states[card] = card.undraggable
	card.undraggable = true
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE


func _disconnect_card_signals(card: Card) -> void:
	card.card_clicked.disconnect(_on_card_clicked)
	card.mouse_filter = _card_mouse_filters[card]
	card.undraggable = _card_drag_states[card]
	card.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_INHERITED
	_card_mouse_filters.erase(card)
	_card_drag_states.erase(card)


func _compute_layout() -> void:
	super._compute_layout()
	_update_card_input()


func _update_card_input() -> void:
	var top := peek_top() if click_enabled else null
	for card in cards:
		var clickable: bool = card == top
		card.disabled = not clickable
		card.mouse_filter = _card_mouse_filters[card] if clickable else Control.MOUSE_FILTER_IGNORE
		card.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_INHERITED if clickable and cards_focusable else Control.FOCUS_BEHAVIOR_DISABLED


func _on_card_clicked(card: Card) -> void:
	if click_enabled and card == peek_top():
		clicked.emit()
