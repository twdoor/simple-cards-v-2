extends Node

const PreviewPile = preload("res://examples/balatro/preview_pile.gd")

class RejectSlot extends CardSlot:
	var reject: bool = false
	func _check_conditions(_card: Card) -> bool:
		return not reject

var failures: Array[String] = []
var events: Array[String] = []

func _ready() -> void:
	_run.call_deferred()

func expect(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)

func _pile(root: Node) -> CardPile:
	var pile := CardPile.new()
	root.add_child(pile)
	pile.card_move_duration = 0.0
	return pile

func _card(pile: CardContainer) -> Card:
	var card := Card.new()
	card.move_to(pile, Card.MoveConfig.new(0.0))
	return card

func _run() -> void:
	await _transfers()
	await _transfer_faces()
	await _preview_card_input()
	await _interaction()
	await _motion_and_navigation()
	await _slots()
	await _lifecycle_and_layouts()
	await _undo()
	await _solitaire_interrupted_undo()
	await _solitaire_rejected_drop()
	for failure in failures:
		push_error(failure)
	if failures.is_empty(): print("Core regression tests passed.")
	get_tree().quit(0 if failures.is_empty() else 1)

func _transfer_faces() -> void:
	var root := Node.new()
	add_child(root)
	var stock := _pile(root)
	var manager := CardDeckManager.new()
	manager.starting_pile = stock
	manager.starting_face = Card.MoveFace.FRONT
	manager.shuffle_on_setup = false
	manager.deck = CardDeck.new()
	manager.deck.cards = [StandardCardResource.new(), StandardCardResource.new()]
	root.add_child(manager)
	manager.setup()

	var front := stock.peek_top()
	var back := stock.get_card_at(0)
	expect(front.is_front_face and back.is_front_face, "Deck setup should use the requested face.")

	var hand := CardHand.new()
	hand.shape = LineShape.new()
	root.add_child(hand)
	var config := Card.MoveConfig.new(0)
	config.face = Card.MoveFace.BACK
	var faces_at_entry: Array[bool] = []
	hand.card_added.connect(func(card: Card, _index: int): faces_at_entry.append(card.is_front_face))
	await stock.deal_to(hand, 1, config)
	expect(faces_at_entry == [false], "A deal should set the requested face before card_added.")
	expect(back.is_front_face, "A partial deal should leave the remaining stock face unchanged.")

	config.face = Card.MoveFace.FRONT
	await stock.deal_to(hand, 1, config)
	await hand.move_all_to(stock, Card.MoveConfig.new(0))
	expect(stock.cards == [front, back] and not front.is_front_face and back.is_front_face, "One pile should retain both incoming faces by default.")

	var slot := RejectSlot.new()
	root.add_child(slot)
	slot.reject = true
	config.face = Card.MoveFace.FRONT
	front.move_to(slot, config)
	expect(not front.is_front_face and front.get_parent() == stock, "Rejected moves should leave the original face intact.")
	slot.reject = false
	front.move_to(slot, config)
	expect(slot.get_card() == front and front.is_front_face, "A direct move into a slot should use the requested face.")
	front.flip()
	expect(not front.is_front_face, "A card can still flip independently after the move.")
	root.queue_free()
	await get_tree().process_frame


func _preview_card_input() -> void:
	var pile := PreviewPile.new()
	pile.size = Vector2(100, 120)
	pile.show_cards = true
	add_child(pile)
	pile.card_move_duration = 0
	var lower := _card(pile)
	var top := _card(pile)

	var clicks: Array[Card] = []
	pile.clicked.connect(func(): clicks.append(pile.peek_top()))
	await get_tree().process_frame
	_click_pile()
	expect(clicks == [top] and get_viewport().gui_get_focus_owner() == top, "The top card should receive the preview click and focus.")
	expect(top.undraggable and lower.disabled, "Preview input should leave the top card fixed and lower cards disabled.")
	var accept := InputEventAction.new()
	accept.action = &"ui_accept"
	accept.pressed = true
	get_viewport().push_input(accept)
	accept.pressed = false
	get_viewport().push_input(accept)
	expect(clicks == [top, top], "The focused card should open the preview with ui_accept.")
	pile.click_enabled = false
	_click_pile()
	expect(clicks == [top, top], "Disabling preview input should disable the card button.")
	var hand := CardHand.new()
	hand.shape = LineShape.new()
	add_child(hand)
	hand.position.x = 200
	top.move_to(hand, Card.MoveConfig.new(0))
	expect(not top.undraggable and top.mouse_filter == Control.MOUSE_FILTER_STOP, "Moving a preview card to a hand should restore input.")
	pile.click_enabled = true
	_click_pile()
	expect(clicks == [top, top, lower], "The newly exposed top card should receive the next preview click.")
	pile.queue_free()
	hand.queue_free()
	await get_tree().process_frame


func _click_pile() -> void:
	var click := InputEventMouseButton.new()
	click.position = Vector2(20, 20)
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	get_viewport().push_input(click, true)
	click.pressed = false
	get_viewport().push_input(click, true)


func _transfers() -> void:
	var root := Node.new()
	add_child(root)
	var source := _pile(root)
	var target := _pile(root)
	target.max_cards = 2
	var a := _card(source)
	var b := _card(source)
	var c := _card(source)
	source.card_removed.connect(func(_card, _index): events.append("removed"))
	target.card_added.connect(func(_card, _index): events.append("added"))
	target.container_full.connect(func(): events.append("full"))
	var dealt := await source.deal_to(target, 3, Card.MoveConfig.new(0.0))
	expect(dealt == 2, "Partial deal must report only accepted cards.")
	expect(source.cards == [a] and target.cards == [c, b], "Deal must preserve top-of-pile order and capacity.")
	expect(events == ["removed", "added", "removed", "added", "full"], "Transfer signals must describe each mutation exactly once.")
	a.move_to(target, Card.MoveConfig.new(0.0))
	expect(a.get_parent() == source and source.cards == [a], "Rejected transfer changed ownership.")
	var same := await target.move_all_to(target, Card.MoveConfig.new(0.0))
	expect(same == 0 and target.cards == [c, b], "Same-container bulk move must be a no-op.")
	var copied := target.get_cards()
	copied.clear()
	expect(target.get_card_count() == 2, "get_cards leaked mutable storage.")
	var moved := await target.move_all_to(source, Card.MoveConfig.new(0.0, 0))
	expect(moved == 2 and target.is_empty() and source.cards == [b, c, a], "Indexed bulk transfer order/count mismatch.")
	for card in source.cards:
		expect(card.get_parent() == source, "Parent and card registry disagree.")
	root.queue_free()
	await get_tree().process_frame

func _slots() -> void:
	var root := Node.new()
	add_child(root)
	var a := RejectSlot.new()
	var b := RejectSlot.new()
	root.add_child(a)
	root.add_child(b)
	var ca := _card(a)
	var cb := _card(b)
	a.lock()
	expect(not await a.swap_with(b), "Locked slot accepted swap.")
	a.unlock()
	b.reject = true
	expect(not await a.swap_with(b), "Slot swap bypassed target conditions.")
	expect(a.get_card() == ca and b.get_card() == cb, "Rejected swap mutated cards.")
	b.reject = false
	events.clear()
	a.card_removed.connect(func(_card, _index): events.append("removed"))
	a.card_added.connect(func(_card, _index): events.append("added"))
	expect(await a.swap_with(b), "Valid slot swap failed.")
	expect(a.get_card() == cb and b.get_card() == ca, "Slot swap did not exchange ownership.")
	expect(events == ["removed", "added"], "Public slot swap omitted transfer signals.")
	a.reject = true
	b._handle_drop(a.get_card())
	expect(a.get_card() == cb and b.get_card() == ca, "Drop swap bypassed source placement conditions.")
	root.queue_free()
	await get_tree().process_frame

func _lifecycle_and_layouts() -> void:
	var root := Node.new()
	add_child(root)
	var pile := _pile(root)
	var card := _card(pile)
	var other := _card(pile)
	var doomed := _card(pile)
	pile.idle_animation = BobCardAnimation.new()
	pile._start_card_idle(doomed, 0.02)
	doomed.queue_free()
	await get_tree().create_timer(0.04).timeout
	# Interrupt finite animation coroutines while their layout owns the tween.
	for animation_name in ["scale", "fade", "bob"]:
		var animated := _card(pile)
		var effect: CardAnimationResource = load("res://addons/simple_cards/card/card_layout/card_animation_resource/prebuild_animations/%s_animation.gd" % animation_name).new()
		animated.get_layout().focus_in_animation = effect
		animated.get_layout()._focus_in()
		animated.queue_free()
		await get_tree().process_frame
		await get_tree().process_frame
	# Rapid focus transitions can overlap on the same shared resource/layout.
	var shared_effect := ScaleCardAnimation.new()
	var focused := _card(pile)
	var focused_layout := focused.get_layout()
	focused_layout.focus_in_animation = shared_effect
	focused_layout.focus_out_animation = shared_effect
	var completions := [0]
	focused_layout.focus_in_completed.connect(func(): completions[0] += 1)
	focused_layout.focus_out_completed.connect(func(): completions[0] += 1)
	for index in range(4):
		focused_layout._focus_in()
		focused_layout._focus_out()
	await get_tree().create_timer(shared_effect.duration + 0.1).timeout
	expect(completions[0] == 8, "Overlapping focus animations did not all complete.")
	for index in range(4):
		focused_layout._focus_in()
		focused_layout._focus_out()
	focused.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	expect(completions[0] == 16, "Interrupted focus animation waits did not finish during teardown.")
	var layout := card.get_layout()
	layout.card_size = Vector2i(91, 133)
	expect(card.size == Vector2(91, 133), "Runtime layout size did not propagate to card.")
	expect(other.get_layout().card_size != layout.card_size, "Card size leaked to another layout.")
	expect(CardGlobal.resolve_layout_id(&"missing", LayoutID.DEFAULT_BACK) == LayoutID.DEFAULT_BACK, "Missing back layout did not use back fallback.")
	var animation := BobCardAnimation.new()
	animation.looping = true
	animation.play_animation(layout)
	animation.play_animation(other.get_layout())
	await get_tree().create_timer(0.03).timeout
	animation.stop_animation(layout)
	animation.play_animation(layout)
	CardGlobal.current_held_item = card
	# Destroy the timer owner before delayed idle callbacks become due.
	pile._start_card_idle(card, 10.0)
	pile._schedule_idle_restart(10.0)
	root.queue_free()
	await get_tree().process_frame
	expect(CardGlobal.current_held_item == null, "Held-card reference survived card teardown.")
	expect(animation._tweens.is_empty(), "Shared idle animation retained tweens after teardown.")
	await get_tree().create_timer(0.2).timeout

func _undo() -> void:
	var root := Node.new()
	add_child(root)
	var source := _pile(root)
	var target := _pile(root)
	var a := _card(source)
	var b := _card(source)
	var undo := SolitaireUndo.new()
	root.add_child(undo)
	undo.starting_pile = source
	undo.deal_hand = target
	b.move_to(target, Card.MoveConfig.new(0.0))
	undo.record_card_move([b], source, 1, target, a)
	await undo.undo()
	expect(source.cards == [a, b] and target.is_empty() and not a.is_front_face, "Move undo failed to restore order/face.")
	await source.deal_to(target, 2, Card.MoveConfig.new(0.0))
	undo.record_draw([b, a])
	await undo.undo()
	expect(source.cards == [a, b] and target.is_empty(), "Draw undo failed to restore deck order.")
	expect(not a.is_front_face and not b.is_front_face, "Undo draw should return face-down cards to stock.")
	await source.deal_to(target, 2, Card.MoveConfig.new(0.0))
	var order := target.get_cards()
	var recycle_config := Card.MoveConfig.new(0)
	recycle_config.face = Card.MoveFace.BACK
	await target.move_all_to(source, recycle_config)
	undo.record_recycle(order)
	await undo.undo()
	expect(target.cards == order and source.is_empty(), "Recycle undo failed to restore waste order.")
	for recycled_card in order:
		expect(recycled_card.is_front_face, "Recycle undo only restored the top card face.")
	undo.record_draw(order)
	undo.clear()
	expect(not undo.can_undo(), "Undo reset retained history.")
	root.queue_free()
	await get_tree().process_frame


func _interaction() -> void:
	var root := Node.new()
	add_child(root)
	var pile := _pile(root)
	var hand := CardHand.new()
	hand.shape = LineShape.new()
	root.add_child(hand)
	var a := _card(pile)
	var b := _card(pile)
	expect(a.disabled, "Pile card should start disabled.")
	a.move_to(hand, Card.MoveConfig.new(0.02))
	b.move_to(hand, Card.MoveConfig.new(0.02))
	await get_tree().create_timer(0.06).timeout
	expect(not a.disabled and not b.disabled, "Transfer did not restore hand interaction.")
	expect(a.get_node(a.focus_next) == b, "Hand focus chain does not follow card order.")
	a.grab_focus()
	a._on_button_down()
	a.hovered = true
	a._on_mouse_exited()
	b.hovered = false
	b._on_mouse_entered()
	expect(a.has_focus() and a.is_processing(), "Pointer exit or another card stole focus during a press.")
	a._on_button_up()
	a.release_focus()
	expect(not a.is_processing(), "Released unfocused card kept processing.")
	a.name = "A"
	b.name = "B"
	hand.sort_cards(_descending_name)
	expect(hand.cards == [b, a] and b.get_index() < a.get_index(), "Sorted overlap input order differs from visible order.")
	expect(b.get_node(b.focus_next) == a, "Sorting did not update focus chain.")
	var slot := CardSlot.new()
	root.add_child(slot)
	slot.lock()
	slot._handle_drop(a)
	expect(a.get_parent() == hand and hand.cards == [b, a], "Rejected drop changed hand order.")
	await get_tree().create_timer(0.35).timeout
	expect(not a.disabled, "Rejected drop left card disabled.")
	root.queue_free()
	await get_tree().process_frame


func _descending_name(left: Card, right: Card) -> bool:
	return String(left.name) > String(right.name)


func _motion_and_navigation() -> void:
	var root := Control.new()
	root.position = Vector2(120, 80)
	root.scale = Vector2(1.2, 1.2)
	root.rotation = 0.1
	add_child(root)
	var hand := CardHand.new()
	hand.shape = GridShape.new(2, 2)
	root.add_child(hand)
	var a := _card(hand)
	var b := _card(hand)
	var c := _card(hand)
	hand.arrange(0.0)
	expect(a.get_node(a.focus_neighbor_right) == b, "Grid horizontal focus neighbor changed")
	expect(a.get_node(a.focus_neighbor_bottom) == c, "Grid vertical focus neighbor changed")
	hand.cards_focusable = false
	expect(a.focus_next.is_empty() and a.focus_neighbor_bottom.is_empty(), "Disabling focus retained neighbors")
	hand.cards_focusable = true
	expect(a.get_node(a.focus_next) == b, "Re-enabling focus did not restore navigation")
	var destination := Vector2(240, 100)
	var completions := [0]
	a.move_completed.connect(func(_card): completions[0] += 1)
	a.tween_to_container_position(hand, destination, 0.03, true)
	await get_tree().create_timer(0.08).timeout
	expect(a.position.is_equal_approx(destination) and completions[0] == 1,
		"Animated motion under a transformed parent lost its endpoint or completion")
	a.tween_to_container_position(hand, Vector2(500, 300), 0.03, true)
	a.tween_to_container_position(hand, Vector2(25, 35), 0.0)
	await get_tree().create_timer(0.08).timeout
	expect(a.position.is_equal_approx(Vector2(25, 35)) and completions[0] == 1,
		"Instant arrangement left an older movement tween active")
	a.tween_position(Vector2(500, 300), 0.0, true)
	expect(a.global_position.is_equal_approx(Vector2(500, 300)), "Instant global motion used local coordinates")
	a.tween_position(Vector2(25, 35), 0.0)
	expect(a.position.is_equal_approx(Vector2(25, 35)), "Instant local motion used global coordinates")
	a.tween_scale(Vector2(2, 2), 0.03)
	a.tween_rotation(30.0, 0.03)
	await get_tree().create_timer(0.08).timeout
	expect(a.scale.is_equal_approx(Vector2(2, 2)) and is_equal_approx(a.rotation_degrees, 30.0),
		"Scale/rotation motion did not reach its target")
	a.kill_all_tweens()
	expect(a._pos_tween == null and a._scale_tween == null and a._rotation_tween == null,
		"Motion cancellation retained tween state")
	root.queue_free()
	await get_tree().process_frame


func _solitaire_interrupted_undo() -> void:
	var root := Node.new()
	add_child(root)
	var source := SolitaireHand.new()
	var target := SolitaireHand.new()
	for hand in [source, target]:
		hand.hand_type = SolitaireHand.type.COLOR_MATCH
		hand.shape = LineShape.new()
		hand.auto_update = false
		root.add_child(hand)

	var hidden := _card(source)
	hidden.is_front_face = false
	var moved := _card(source)
	var target_top := _card(target)
	target_top.is_front_face = false
	source.auto_update = true
	moved.move_to(target, Card.MoveConfig.new(0))
	target.auto_update = true
	target.apply_rules()
	expect(hidden.is_front_face, "Removing a tableau card should reveal the next card.")

	var undo := SolitaireUndo.new()
	root.add_child(undo)
	undo.record_card_move([moved], source, 1, target, hidden)
	undo.undo()
	source.arrange(0)
	await get_tree().create_timer(SolitaireUndo.UNDO_MOVE_DURATION + 0.05).timeout

	expect(not undo._is_undoing and source.auto_update and target.auto_update,
		"Rearranging during undo must not leave tableau rules suspended.")
	expect(source.get_card_at(-1) == moved and moved.is_front_face and not hidden.is_front_face,
		"Undo should restore the moved card and turn the previously revealed card face down.")
	expect(target_top.is_front_face, "Undo should reveal the newly exposed target card.")
	root.queue_free()
	await get_tree().process_frame


func _solitaire_rejected_drop() -> void:
	var root := Node.new()
	add_child(root)
	var hand_script = load("res://examples/solitaire/solitaire_hand.gd")
	var source = hand_script.new()
	var foundation = hand_script.new()
	foundation.hand_type = 1 # SUIT_MATCH: an empty foundation requires an Ace.
	root.add_child(source)
	root.add_child(foundation)
	var data := StandardCardResource.new()
	data.value = 13
	var card := Card.new(data)
	card.move_to(source, Card.MoveConfig.new(0.0))
	events.clear()
	foundation.card_dropped_from_drag.connect(func(_source, _target, _cards, _index, _flipped): events.append("undo"))
	source.card_dropped_from_drag.connect(func(_source, _target, _cards, _index, _flipped): events.append("undo"))
	foundation._on_mat_card_dropped(card)
	source._on_mat_card_dropped(card)
	expect(events.is_empty() and card.get_parent() == source, "Rejected/self Solitaire drop created an undo record.")
	root.queue_free()
	await get_tree().process_frame
