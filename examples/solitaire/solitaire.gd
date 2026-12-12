## Solitaire example.
##
## Demonstrates dealing, draw/waste pile cycling, click-to-auto-move,
## drag-and-drop via CardMat areas, win detection, and animated card collection.
##
## Scene nodes:
## - CardDeckManager: manages the 52-card deck and draw pile
## - Stock: clickable pile for drawing and recycling
## - deal_hand: SolitaireHand (SIMPLE) — the waste pile
## - foundations: 4x SolitaireHand (SUIT_MATCH) — Ace to King by suit
## - tableau_piles: 7x SolitaireHand (COLOR_MATCH) — alternating color, descending
## - Button: restarts the game
extends CanvasLayer

const ClickablePile = preload("res://examples/cards/clickable_pile.gd")

@onready var deck_manager: CardDeckManager = $CardDeckManager
@onready var stock: ClickablePile = deck_manager.starting_pile
@export var reset_button: Button
@onready var undo_manager: SolitaireUndo = $SolitaireUndo
@export var undo_button: Button


@export var deal_hand: SolitaireHand
@export var deal_hand_num: int = 3 ## Cards drawn per click (1 = easy, 3 = hard)

@export var foundations: Array[SolitaireHand] = []
@export var tableau_piles: Array[SolitaireHand] = []
var all_piles: Array[SolitaireHand] = []


func _ready() -> void:
	reset_button.pressed.connect(set_match)

	all_piles = foundations + tableau_piles

	for hand in [deal_hand] + all_piles:
		hand.set_solitaire_signals()
		hand.go_to_pile.connect(handle_card_transport)
		hand.run_moved.connect(_on_run_moved)

	stock.clicked.connect(_on_stock_clicked)

	# Undo system setup.
	undo_manager.deal_hand = deal_hand
	undo_manager.starting_pile = stock
	undo_button.pressed.connect(func(): undo_manager.undo())
	undo_manager.undo_stack_changed.connect(func(can: bool): undo_button.disabled = not can)
	undo_button.disabled = true

	set_match()


## Stock pile click: if empty, recycle deal hand back to draw (reversed).
## Otherwise draw cards to the deal hand.
func _on_stock_clicked() -> void:
	if undo_manager._is_undoing:
		return
	var focus_owner := get_viewport().gui_get_focus_owner()
	var keep_focus := focus_owner != null and (focus_owner == stock or focus_owner == stock.peek_top())
	if stock.is_empty():
		if deal_hand.is_empty():
			return
		var original_order := deal_hand.get_cards()
		stock.click_enabled = false
		var hand_cards := original_order.duplicate()
		hand_cards.reverse()
		var recycle_config := Card.MoveConfig.new(.1)
		recycle_config.face = Card.MoveFace.BACK
		await deal_hand.move_cards_to(hand_cards, stock, recycle_config, 0.02)
		stock.click_enabled = true
		undo_manager.record_recycle(original_order)
	else:
		var pre_deal_count := deal_hand.get_card_count()
		var draw_config := Card.MoveConfig.new()
		draw_config.face = Card.MoveFace.FRONT
		stock.deal_to(deal_hand, deal_hand_num, draw_config)
		undo_manager.record_draw(deal_hand.cards.slice(pre_deal_count))

	if keep_focus and not get_viewport().gui_get_focus_owner():
		var next_focus: Control = stock.peek_top()
		if next_focus == null:
			next_focus = stock
		next_focus.grab_focus()


## Auto-move: tries to place the clicked card on the first valid pile.
## Single cards can go to foundations or tableau; stacks only go to tableau.
func handle_card_transport(origin_hand: SolitaireHand, card: Card) -> void:
	var group := origin_hand.get_run(card)
	for hand in all_piles:
		if origin_hand.move_run_to(group, hand):
			return


## New game: clear everything, reset the deck, deal tableau piles.
## Each pile i gets i+1 cards. Cards come from pile face-down.
## Rules are applied after each pile is fully dealt.
func set_match() -> void:
	if not stock.click_enabled or undo_manager._is_undoing:
		return
	undo_manager.clear()

	for pile in [deal_hand] + all_piles:
		pile.clear_and_free()

	stock.click_enabled = false
	deck_manager.setup()

	for i in tableau_piles.size():
		tableau_piles[i].auto_update = false
		await stock.deal_to(tableau_piles[i], i + 1, Card.MoveConfig.new(0.5), 0.05)
		tableau_piles[i].auto_update = true
		tableau_piles[i].apply_rules()
	stock.click_enabled = true


## Win condition: draw pile empty, deal hand empty, and all cards face-up.
func check_for_win() -> bool:
	if not stock.is_empty() or not deal_hand.cards.is_empty():
		return false

	for pile in all_piles:
		for card in pile.cards:
			if not card.is_front_face:
				return false

	return true


func finish_game() -> void:
	undo_manager.clear()

	for pile in all_piles:
		pile.set_process_input(false)

	_animate_card_collection()


var sine_conf := Card.MoveConfig.new()
var sine_call := func(card: Card, target_pos: Vector2, dur: float) -> Tween:
		var start_pos := card.position
		var travel := target_pos - start_pos
		var normal := travel.orthogonal()
		if normal.length_squared() > 0.0:
			normal = normal.normalized()

		var dist := travel.length()
		var distance_factor := clampf(dist / 720, 0.2, 1.0)
		var new_dur := dur * distance_factor

		var tween := card.create_tween()
		tween.tween_method(func(t: float):
			var base_pos := start_pos.lerp(target_pos, t)
			var wave_offset := normal * sin(t * TAU * 2.0) * 32.0
			card.position = base_pos + wave_offset
		, 0.0, 1.0, new_dur)
		return tween

## Recursively moves face-up cards into their matching foundations, one at a time.
## Tries tableau first, then the deal hand. Stops when nothing can move.
func _animate_card_collection() -> void:

	sine_conf.duration = 0.3
	sine_conf.position_callable = sine_call

	for pile in tableau_piles:
		if pile.cards.is_empty() or not pile.cards.back().is_front_face:
			continue

		var card = pile.cards.back()
		for foundation in foundations:
			if foundation.can_accept_card(card):
				if await card.move_to(foundation, sine_conf):
					_animate_card_collection()
				return

	if not deal_hand.cards.is_empty() and deal_hand.cards.back().is_front_face:
		var card = deal_hand.cards.back()
		for foundation in foundations:
			if foundation.can_accept_card(card):
				if await card.move_to(foundation, sine_conf):
					_animate_card_collection()
				return

	_on_game_finished()


func _on_game_finished() -> void:
	for pile in all_piles:
		pile.set_process_input(true)

	print("Game finished!")


#region Undo Helpers

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_Z and event.ctrl_pressed:
			if undo_manager.can_undo():
				undo_manager.undo()
				get_viewport().set_input_as_handled()


func _on_run_moved(
	source: CardContainer,
	target: SolitaireHand,
	cards: Array[Card],
	source_index: int,
	flipped_card: Card
) -> void:
	undo_manager.record_card_move(cards, source, source_index, target, flipped_card)
	if check_for_win():
		finish_game()

#endregion
