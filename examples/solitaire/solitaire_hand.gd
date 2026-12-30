## A CardHand representing a single pile in Solitaire.
##
## Three pile types:
## - SIMPLE: Deal/waste pile. Only the top card is clickable.
## - SUIT_MATCH: Foundation piles. Same suit, ascending order (Ace → King).
## - COLOR_MATCH: Tableau piles. Alternating colors, descending (King → Ace).
##
## Supports multi-card drag on COLOR_MATCH piles: grabbing a face-up card
## mid-tableau drags the entire valid sequence below it as a visual stack.
## CardMat supplies the full stack to the drop target.
##
## Set hand_type and optionally drop_area in the inspector,
## then call set_solitaire_signals() during setup.
@tool
class_name SolitaireHand extends CardHand

## Emitted when a card is clicked. The main scene handles finding the right destination.
signal go_to_pile(origin_hand: SolitaireHand, card: Card)

## Emitted after this hand moves a run to another pile.
signal run_moved(
	source: CardContainer,
	target: SolitaireHand,
	cards: Array[Card],
	source_index: int,
	flipped_card: Card
)

enum type {
	SIMPLE,      ## Deal/waste pile
	SUIT_MATCH,  ## Foundation (same suit, Ace → King)
	COLOR_MATCH, ## Tableau (alternating colors, King → Ace)
}

@export var hand_type: type = type.SIMPLE

## Optional CardMat for drag-and-drop. Cards dropped here get validated and added.
@export var drop_area: CardMat

## Call this once during scene setup to wire up the pile's signals.
func set_solitaire_signals() -> void:
	if drop_area:
		drop_area.card_dropped.connect(_on_mat_card_dropped)


## When [code]true[/code], card interaction updates on entry and exposed cards
## flip on removal. Set to [code]false[/code] during animated dealing, then call
## [method apply_rules] when finished.
var auto_update: bool = true


func _container_ready() -> void:
	enable_pile_drag = true
	super._container_ready()


## Reveals the exposed card and updates input after a deal, removal, or undo.
func apply_rules() -> void:
	if not cards.is_empty():
		cards.back().is_front_face = true
		_update_card_input()


func _update_card_input() -> void:
	var top := get_card_at(-1)
	for card in cards:
		var interactive := card.is_front_face if hand_type == type.COLOR_MATCH else card == top
		card.disabled = not interactive
		if hand_type == type.COLOR_MATCH:
			card.undraggable = not interactive


func _handle_card_added(_card: Card, _index: int) -> void:
	if auto_update:
		_update_card_input()


func _handle_card_removed(_card: Card, _index: int) -> void:
	if auto_update:
		apply_rules()


#region Pile Drag

## Returns a legal face-up run from the selected card through the top card.
func get_run(card: Card) -> Array[Card]:
	var index := get_card_index(card)
	if index < 0 or not card.is_front_face:
		return []
	if index == cards.size() - 1:
		return [card]
	if hand_type != type.COLOR_MATCH:
		return []

	var run := cards.slice(index)
	for i in range(1, run.size()):
		if not run[i].is_front_face or not _is_valid_follow(run[i - 1], run[i]):
			return []
	return run


func _get_drag_companions(card: Card) -> Array[Card]:
	return get_run(card).slice(1)


#endregion


#region Drop Handling

func _on_mat_card_dropped(source: CardContainer, group: Array[Card]) -> void:
	if source is SolitaireHand:
		source.move_run_to(group, self)


## Moves a run and records the card that actually flipped after it left.
func move_run_to(group: Array[Card], target: SolitaireHand) -> bool:
	if group.is_empty() or group != get_run(group.front()):
		return false
	var source_index := get_card_index(group.front())
	var exposed := cards[source_index - 1] if source_index > 0 else null
	var was_hidden: bool = exposed != null and not exposed.is_front_face

	if not move_group_to(target, group).ok:
		return false

	var flipped: Card = exposed if was_hidden and exposed.is_front_face else null
	run_moved.emit(self, target, group, source_index, flipped)
	return true


#endregion


#region Validation

func _check_group_conditions(group: Array[Card]) -> bool:
	if not can_accept_card(group.front()):
		return false
	if group.size() > 1 and hand_type != type.COLOR_MATCH:
		return false
	for i in range(1, group.size()):
		if not _is_valid_follow(group[i - 1], group[i]):
			return false
	return true


## Hooks solitaire rules into CardContainer's acceptance check.
## This makes [method Card.move_to] respect pile rules automatically.
## Bypassed when [member auto_update] is off (setup/dealing mode).
func _check_conditions(card: Card) -> bool:
	if not auto_update: return true
	match hand_type:
		type.SIMPLE:
			return true
		type.SUIT_MATCH, type.COLOR_MATCH:
			if cards.is_empty():
				var card_data = card.card_data as StandardCardResource
				match hand_type:
					type.SUIT_MATCH:
						return card_data.value == 14
					type.COLOR_MATCH:
						return card_data.value == 13
			return _is_valid_follow(cards.back(), card)
	return false


func _is_alternating_color(suit1: StandardCardResource.Suit, suit2: StandardCardResource.Suit) -> bool:
	var blacks = [StandardCardResource.Suit.CLUBS, StandardCardResource.Suit.SPADE]
	var reds = [StandardCardResource.Suit.HEART, StandardCardResource.Suit.DIAMOND]
	return (blacks.has(suit1) and reds.has(suit2)) or (reds.has(suit1) and blacks.has(suit2))


## Checks if card can legally follow after_card based on pile rules.
func _is_valid_follow(after_card: Card, card: Card) -> bool:
	var after_data = after_card.card_data as StandardCardResource
	var card_data = card.card_data as StandardCardResource

	match hand_type:
		type.SUIT_MATCH:
			var cond_1: bool = card_data.card_suit == after_data.card_suit
			var cond_2: bool = card_data.value == after_data.value + 1
			var cond_3: bool = card_data.value == 2 and after_data.value == 14
			var cond_4: bool = cond_2 or cond_3
			return cond_1 and cond_4
		type.COLOR_MATCH:
			var cond_1: bool = _is_alternating_color(after_data.card_suit, card_data.card_suit)
			var cond_2: bool = card_data.value == after_data.value - 1
			var cond_3: bool = after_data.value != 14
			var cond_4: bool = cond_2 and cond_3
			return cond_1 and cond_4
	return false


#endregion


func _handle_clicked_card(card: Card) -> void:
	go_to_pile.emit(self, card)
