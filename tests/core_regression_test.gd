extends Node

const ClickablePile = preload("res://examples/cards/clickable_pile.gd")

class RejectSlot extends CardSlot:
	var reject: bool = false
	var lock_events: Array[bool] = []
	var rejected_events: Array[String] = []
	func _check_conditions(_card: Card) -> bool:
		return not reject
	func _handle_slot_lock_changed(is_locked: bool) -> void:
		lock_events.append(is_locked)
	func _handle_card_rejected(_card: Card, reason: String) -> void:
		rejected_events.append(reason)

class CountingPile extends CardPile:
	var checks := 0
	var shuffles := 0
	func _check_conditions(_card: Card) -> bool:
		checks += 1
		return true
	func _handle_shuffled_pile() -> void:
		shuffles += 1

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
	await _staggered_transfer()
	await _transfer_faces()
	await _move_completion()
	await _reactive_card_size()
	await _preview_card_input()
	await _interaction()
	await _motion_and_navigation()
	await _slots()
	await _lifecycle_and_layouts()
	await _undo()
	await _solitaire_interrupted_undo()
	await _solitaire_stack_drop()
	await _centralized_drop_targeting()
	for failure in failures:
		push_error(failure)
	if failures.is_empty(): print("Core regression tests passed.")
	get_tree().quit(0 if failures.is_empty() else 1)

func _staggered_transfer() -> void:
	var root := Node.new()
	add_child(root)
	var source := _pile(root)
	var target := CountingPile.new()
	target.shape = LineShape.new()
	root.add_child(target)
	target.card_move_duration = 0
	var bottom := _card(source)
	var top := _card(source)

	source.deal_to(target, 2, Card.MoveConfig.new(0), 0.05, true)
	expect(target.cards == [top] and target.checks == 1, "A staggered deal should validate and place one card immediately.")
	var incoming := _card(target)
	expect(incoming.position == target.get_card_target_position(incoming),
		"A direct move must settle normally while a staggered deal is in progress.")
	var added_to_stock := _card(source)
	await get_tree().create_timer(0.1).timeout
	expect(target.cards == [top, incoming, bottom] and source.cards == [added_to_stock],
		"A staggered deal should use the original top cards.")
	expect(target.checks == 3, "Each successful local transfer should check acceptance once.")
	root.queue_free()
	await get_tree().process_frame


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


func _record_move(card: Card, target: CardContainer, results: Array[bool], config: Card.MoveConfig = null) -> void:
	results.append(await card.move_to(target, config))


func _move_completion() -> void:
	var root := Node.new()
	add_child(root)
	var pile := _pile(root)
	var hand := CardHand.new()
	hand.shape = LineShape.new()
	hand.card_move_duration = 0.04
	root.add_child(hand)
	var first := _card(pile)
	var second := _card(pile)
	var results: Array[bool] = []
	var arrivals: Array[Card] = []
	for card in [first, second]:
		card.move_completed.connect(func(moved: Card):
			arrivals.append(moved)
			expect(moved.position.is_equal_approx(moved.get_parent().get_card_target_position(moved)),
				"Movement completed before the card reached its current destination.")
		)

	_record_move(first, hand, results)
	var initial_target := hand.get_card_target_position(first)
	_record_move(second, hand, results)
	expect(hand.cards == [first, second] and initial_target != hand.get_card_target_position(first),
		"Both cards should register immediately and change the first destination.")
	expect(results.is_empty() and arrivals.is_empty(), "Awaiting an animated transfer returned before arrival.")
	expect(not await first.move_to(hand), "A rejected transfer should return false.")
	await get_tree().create_timer(0.1).timeout
	expect(results == [true, true] and arrivals.count(first) == 1 and arrivals.count(second) == 1,
		"Adding another card to the hand lost or duplicated a completion.")

	results.clear()
	arrivals.clear()
	_record_move(first, pile, results, Card.MoveConfig.new(1))
	pile.arrange(0)
	pile.arrange(0)
	await get_tree().process_frame
	expect(results == [true] and arrivals == [first], "Snapping a pending transfer should finish it once.")
	_record_move(first, hand, results)
	expect(await first.move_to(pile), "An instant transfer should report success immediately.")
	expect(results == [true, false] and arrivals == [first, first], "Replacement completed the wrong transfer.")

	var custom := Card.MoveConfig.new(0.04)
	var paths: Array[Tween] = []
	custom.position_callable = func(card: Card, endpoint: Vector2, duration: float) -> Tween:
		var tween := card.create_tween()
		paths.append(tween)
		tween.tween_property(card, "position", endpoint, duration)
		return tween
	results.clear()
	arrivals.clear()
	_record_move(first, hand, results, custom)
	first.get_layout().card_size = Vector2i(105, 150)
	expect(paths.size() == 2 and not paths[0].is_valid(), "Resizing should replace the custom tween.")
	expect(results.is_empty(), "A custom move must wait for its tween.")
	await get_tree().create_timer(0.1).timeout
	expect(results == [true] and arrivals == [first], "Custom tween completion was lost.")
	_record_move(first, pile, results, custom)
	first.kill_all_tweens()
	_record_move(first, hand, results)
	first.queue_free()
	await get_tree().create_timer(0.1).timeout
	expect(results == [true, false, false] and arrivals.size() == 1,
		"Cancelling a tween or freeing the card should release the wait without reporting arrival.")

	var discard := _pile(root)
	for i in 3:
		_move_through_hand(Card.new(), hand, discard)
	hand.card_move_duration = 0
	hand.arrange(0)
	await get_tree().process_frame
	expect(hand.cards == [second] and discard.get_card_count() == 3,
		"Resuming chained transfers during layout skipped a card or tried to reparent while the hand was busy.")
	root.queue_free()
	await get_tree().process_frame


func _move_through_hand(card: Card, hand: CardHand, pile: CardPile) -> void:
	if await card.move_to(hand):
		await card.move_to(pile)


func _reactive_card_size() -> void:
	var root := Node.new()
	add_child(root)
	var pile := _pile(root)
	var hand := CardHand.new()
	hand.shape = LineShape.new()
	hand.card_move_duration = 0
	root.add_child(hand)
	var card := _card(pile)
	var face := card.get_layout()
	card.move_to(hand)
	var clicks: Array[Card] = []
	card.card_clicked.connect(func(clicked: Card): clicks.append(clicked))
	face.card_size = Vector2i(140, 200)
	await get_tree().process_frame
	expect(card.size == Vector2(140, 200) and card.pivot_offset == Vector2(70, 100),
		"Growing a face after reparenting should update the button and pivot.")
	var edge := card.global_position + Vector2(130, 190)
	_click_at(edge)
	expect(clicks == [card], "The new area of a larger card should be clickable.")

	card.move_to(pile)
	card.move_to(hand)
	face.card_size = Vector2i(70, 98)
	await get_tree().process_frame
	expect(card.size == Vector2(70, 98) and card.custom_minimum_size == card.size and face.size == card.size,
		"A previous minimum size prevented the card from shrinking.")
	expect(card.center_pos == Vector2(35, 49) and card.pivot_offset == card.center_pos
		and card.position == hand.get_card_target_position(card), "Resizing left stale drag or layout coordinates.")
	_click_at(edge)
	expect(clicks == [card], "The old bounds of a smaller card should stop accepting clicks.")
	face.card_size = Vector2i(180, 240)
	card.flip()
	await get_tree().process_frame
	expect(card.get_layout() != face and card.size == Vector2(card.get_layout().card_size),
		"Flipping the card should adopt the new face's initial size.")
	root.queue_free()
	await get_tree().process_frame


func _preview_card_input() -> void:
	var pile := ClickablePile.new()
	pile.size = Vector2(100, 120)
	pile.show_cards = true
	pile.click_when_empty = true
	add_child(pile)
	pile.card_move_duration = 0
	var lower := _card(pile)
	var top := _card(pile)

	var clicks: Array[Card] = []
	pile.clicked.connect(func(): clicks.append(pile.peek_top()))
	await get_tree().process_frame
	_click_at(Vector2(20, 20))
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
	_click_at(Vector2(20, 20))
	expect(clicks == [top, top], "Disabling preview input should disable the card button.")
	var hand := CardHand.new()
	hand.shape = LineShape.new()
	add_child(hand)
	hand.position.x = 200
	top.move_to(hand, Card.MoveConfig.new(0))
	expect(not top.undraggable and top.mouse_filter == Control.MOUSE_FILTER_STOP, "Moving a preview card to a hand should restore input.")
	pile.click_enabled = true
	_click_at(Vector2(20, 20))
	expect(clicks == [top, top, lower], "The newly exposed top card should receive the next preview click.")
	lower.move_to(hand, Card.MoveConfig.new(0))
	_click_at(Vector2(20, 20))
	expect(clicks == [top, top, lower, null] and pile.has_focus(), "An empty clickable pile should receive the click itself.")
	accept.pressed = true
	get_viewport().push_input(accept)
	accept.pressed = false
	get_viewport().push_input(accept)
	expect(clicks == [top, top, lower, null, null], "A focused empty pile should respond to ui_accept.")
	pile.click_enabled = false
	_click_at(Vector2(20, 20))
	expect(clicks.size() == 5, "Disabling pile input should also disable empty-pile clicks.")
	pile.queue_free()
	hand.queue_free()
	await get_tree().process_frame


func _click_at(position: Vector2) -> void:
	var click := InputEventMouseButton.new()
	click.position = position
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
	var custom_moved: Array[Card] = []
	var config := Card.MoveConfig.new(0)
	config.position_callable = func(card: Card, target_position: Vector2, _duration: float) -> Tween:
		custom_moved.append(card)
		card.position = target_position
		return null
	await source.move_cards_to([b, c], target, config)
	target.arrange(0)
	expect(custom_moved == [b, c], "Batch positioning should run each custom move exactly once.")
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
	a.lock()
	expect(a.lock_events == [true], "Locking a slot should notify _handle_slot_lock_changed once.")
	expect(not a.swap_with(b), "Locked slot accepted swap.")
	a.unlock()
	expect(a.lock_events == [true, false], "Unlocking a slot should notify _handle_slot_lock_changed.")
	b.reject = true
	var query_rejects: Array[String] = []
	b.card_rejected.connect(func(_card, reason): query_rejects.append(reason))
	expect(not b.can_accept_card(ca), "Slot with failing condition should report false.")
	expect(query_rejects.is_empty() and b.rejected_events.is_empty(),
		"Querying CardSlot.can_accept_card must not emit rejection side effects.")
	expect(not a.swap_with(b), "Slot swap bypassed target conditions.")
	expect(a.get_card() == ca and b.get_card() == cb, "Rejected swap mutated cards.")
	b.reject = false
	events.clear()
	a.card_removed.connect(func(_card, _index): events.append("removed"))
	a.card_added.connect(func(_card, _index): events.append("added"))
	expect(a.swap_with(b), "Valid slot swap failed.")
	expect(a.get_card() == cb and b.get_card() == ca, "Slot swap did not exchange ownership.")
	expect(events == ["removed", "added"], "Public slot swap omitted transfer signals.")
	a.reject = true
	b._handle_drop(a.get_card())
	expect(a.get_card() == cb and b.get_card() == ca, "Drop swap bypassed source placement conditions.")
	expect(query_rejects == ["source_rejected"] and b.rejected_events == ["source_rejected"],
		"Rejected drop should still emit card_rejected and call _handle_card_rejected.")
	var pile := CountingPile.new()
	root.add_child(pile)
	pile.shuffle()
	expect(pile.shuffles == 1, "CardPile.shuffle did not invoke _handle_shuffled_pile.")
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
	var clicks: Array[Card] = []
	a.card_clicked.connect(func(card: Card): clicks.append(card))
	a.grab_focus()
	a._on_button_down()
	a.hovered = true
	a._on_mouse_exited()
	b.hovered = false
	b._on_mouse_entered()
	expect(a.has_focus() and a.is_processing(), "Pointer exit or another card stole focus during a press.")
	a._on_button_up()
	expect(clicks.is_empty(), "A button release without a completed press should not click a card.")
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
	expect(a._motion._scale_tween == null and a._motion._rotation_tween == null,
		"Finished transform tweens should be released.")
	a.tween_scale(Vector2.ONE, 1.0)
	a.tween_rotation(0, 1.0)
	a.tween_position(Vector2.ZERO, 1.0)
	a.kill_all_tweens()
	expect(a._motion._pos_tween == null and a._motion._scale_tween == null and a._motion._rotation_tween == null,
		"Motion cancellation retained tween state")

	var cursor_for_c := hand.get_global_transform() * hand._card_positions[2]
	hand._drag_start_index = 0
	expect(hand._find_insertion_index(cursor_for_c) == 2,
		"Transformed hand miscomputed reorder insertion index.")
	var transformed_slot := CardSlot.new()
	transformed_slot.size = Vector2(140, 200)
	root.add_child(transformed_slot)
	expect(transformed_slot.get_card_target_position(a).is_equal_approx(transformed_slot.size / 2.0 - a.pivot_offset),
		"Transformed slot did not center card in local coordinates.")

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


func _solitaire_stack_drop() -> void:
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
	var king_data := StandardCardResource.new()
	king_data.value = 13
	king_data.card_suit = StandardCardResource.Suit.SPADE
	var king := Card.new(king_data)
	king.move_to(source, Card.MoveConfig.new(0))
	var queen_data := StandardCardResource.new()
	queen_data.value = 12
	queen_data.card_suit = StandardCardResource.Suit.HEART
	var queen := Card.new(queen_data)
	queen.move_to(source, Card.MoveConfig.new(0))
	source.auto_update = true
	target.auto_update = true
	source.apply_rules()

	var undo := SolitaireUndo.new()
	root.add_child(undo)
	source.run_moved.connect(
		func(from: CardContainer, to: SolitaireHand, group: Array[Card], index: int, flipped: Card):
			undo.record_card_move(group, from, index, to, flipped)
	)
	source._on_holding_card(king)
	expect(source.get_drag_stack() == [king, queen], "Stack drag should carry the entire exposed run.")

	var mat := CardMat.new()
	root.add_child(mat)
	target.drop_area = mat
	target.set_solitaire_signals()
	target.max_cards = 1
	_drop_on_mat(mat, king)
	source._on_mat_card_dropped(source, source.get_drag_stack())
	expect(source.cards == [hidden, king, queen] and target.is_empty() and not undo.can_undo(),
		"Rejected stack drops must leave every card and the undo history unchanged.")
	target.max_cards = 2
	king.move_to(target)
	expect(target.is_empty(), "Moving only the lead card must not split an active stack drag.")

	target.card_added.connect(func(_added: Card, _index: int):
		expect(source.cards == [hidden] and target.cards == [king, queen],
			"Group notifications should observe the entire committed move.")
	)
	_drop_on_mat(mat, king)
	source._finish_card_drop()
	expect(target.cards == [king, queen] and hidden.is_front_face and not queen.disabled,
		"A legal drop should transfer the whole run and reveal the newly exposed card.")
	expect(undo.can_undo(), "A committed stack should create an undo record.")
	await undo.undo()
	expect(source.cards == [hidden, king, queen] and target.is_empty() and not hidden.is_front_face,
		"Stack undo should restore order and the original face.")
	root.queue_free()
	await get_tree().process_frame



func _drop_on_mat(mat: CardMat, lead: Card) -> void:
	mat._on_drag_dropped(lead, lead.get_parent())


func _move_pointer(pos: Vector2) -> void:
	CardGlobal._cursor_override = pos


func _centralized_drop_targeting() -> void:
	var root := Control.new()
	add_child(root)
	var base_target_count := CardGlobal._drop_targets.size()

	# Hidden child CardSlot over a CardMat must be ignored until shown.
	var mat := CardMat.new()
	mat.position = Vector2(50, 50)
	mat.size = Vector2(200, 200)
	root.add_child(mat)

	var child_slot := CardSlot.new()
	child_slot.position = Vector2(20, 20)
	child_slot.size = Vector2(100, 120)
	child_slot.visible = false
	mat.add_child(child_slot)

	var hand := CardHand.new()
	hand.shape = LineShape.new()
	hand.card_move_duration = 0.0
	root.add_child(hand)
	var card := _card(hand)

	var log: Array[String] = []
	mat.card_entered.connect(func(_c): log.append("mat_enter"))
	mat.card_exited.connect(func(_c): log.append("mat_exit"))
	mat.card_dropped.connect(func(_s, _g): log.append("mat_drop"))
	child_slot.card_entered.connect(func(_c): log.append("slot_enter"))
	child_slot.card_exited.connect(func(_c): log.append("slot_exit"))
	child_slot.card_dropped_on.connect(func(_c): log.append("slot_drop"))

	expect(not CardGlobal.is_processing(), "CardGlobal should not process while idle.")
	expect(not mat.is_processing() and not child_slot.is_processing(),
		"CardMat and CardSlot should not process while idle.")

	_move_pointer(Vector2(100, 100))
	CardGlobal.current_held_item = card
	expect(CardGlobal.is_processing(), "CardGlobal should process while dragging.")
	expect(not mat.is_processing() and not child_slot.is_processing(),
		"CardMat and CardSlot should stay idle during a drag.")
	await get_tree().process_frame
	expect(log == ["mat_enter"], "Hidden CardSlot must not intercept hover over CardMat.")

	child_slot.visible = true
	await get_tree().process_frame
	expect(log == ["mat_enter", "mat_exit", "slot_enter"],
		"Showing child CardSlot should switch hover from CardMat to CardSlot.")

	CardGlobal.current_held_item = null
	expect(not CardGlobal.is_processing(), "CardGlobal should stop processing after drop.")
	expect(log == ["mat_enter", "mat_exit", "slot_enter", "slot_drop"] and child_slot.get_card() == card,
		"Overlapping drop should go only to the topmost CardSlot.")

	# Sibling overlap with higher z_index wins regardless of tree order.
	var low_slot := CardSlot.new()
	low_slot.position = Vector2(300, 50)
	low_slot.size = Vector2(120, 120)
	low_slot.z_index = 10
	root.add_child(low_slot)
	var high_slot := CardSlot.new()
	high_slot.position = Vector2(300, 50)
	high_slot.size = Vector2(120, 120)
	high_slot.z_index = 2
	root.add_child(high_slot)
	var z_events: Array[String] = []
	low_slot.card_entered.connect(func(_c): z_events.append("z10"))
	high_slot.card_entered.connect(func(_c): z_events.append("z2"))
	_move_pointer(Vector2(360, 110))
	CardGlobal.current_held_item = card
	await get_tree().process_frame
	expect(z_events == ["z10"], "Higher z_index target should beat later sibling in tree order.")
	CardGlobal._cancel_drag()
	low_slot.queue_free()
	high_slot.queue_free()
	await get_tree().process_frame

	# Rotated & scaled CardSlot hit-testing uses local rect, not AABB.
	var rot_slot := CardSlot.new()
	rot_slot.position = Vector2(600, 200)
	rot_slot.size = Vector2(120, 40)
	rot_slot.pivot_offset = Vector2(60, 20)
	rot_slot.rotation = PI * 0.25
	rot_slot.scale = Vector2(1.5, 1.5)
	root.add_child(rot_slot)
	var rot_events: Array[String] = []
	rot_slot.card_entered.connect(func(_c): rot_events.append("enter"))
	rot_slot.card_dropped_on.connect(func(_c): rot_events.append("drop"))
	var aabb_miss := rot_slot.get_global_rect().position + Vector2(4, 4)
	_move_pointer(aabb_miss)
	CardGlobal.current_held_item = card
	await get_tree().process_frame
	expect(rot_events.is_empty(), "Point inside AABB corner outside rotated slot must not hover.")
	var rot_center := rot_slot.get_global_transform() * (rot_slot.size * 0.5)
	_move_pointer(rot_center)
	await get_tree().process_frame
	expect(rot_events == ["enter"], "Point inside rotated/scaled slot should hover.")
	CardGlobal.current_held_item = null
	expect(rot_events == ["enter", "drop"] and rot_slot.get_card() == card,
		"Drop inside rotated/scaled slot should be accepted.")

	# abandon_on_empty_space behavior: self-drop, locked-target reject, and empty-space abandon.
	var slot_a := CardSlot.new()
	slot_a.position = Vector2(50, 350)
	slot_a.size = Vector2(100, 120)
	slot_a.abandon_on_empty_space = true
	root.add_child(slot_a)
	slot_a.card_move_duration = 0.0
	var slot_b := RejectSlot.new()
	slot_b.position = Vector2(200, 350)
	slot_b.size = Vector2(100, 120)
	slot_b.lock()
	root.add_child(slot_b)
	slot_b.card_move_duration = 0.0
	card.move_to(slot_a, Card.MoveConfig.new(0.0))

	var abandon_events: Array[String] = []
	slot_a.card_abandoned.connect(func(_c): abandon_events.append("abandoned"))
	slot_b.card_rejected.connect(func(_c, reason): abandon_events.append("reject:" + reason))

	# Drop back onto slot_a.
	_move_pointer(slot_a.position + Vector2(50, 60))
	CardGlobal.current_held_item = card
	await get_tree().process_frame
	CardGlobal.current_held_item = null
	expect(abandon_events.is_empty() and slot_a.get_card() == card,
		"Dropping back onto own slot must not abandon.")

	# Drop onto locked slot_b.
	_move_pointer(slot_b.position + Vector2(50, 60))
	CardGlobal.current_held_item = card
	await get_tree().process_frame
	CardGlobal.current_held_item = null
	expect(abandon_events == ["reject:slot_locked"] and slot_a.get_card() == card,
		"Dropping onto locked slot must reject and settle back without abandoning.")

	# Drop onto empty space.
	_move_pointer(Vector2(10, 10))
	CardGlobal.current_held_item = card
	await get_tree().process_frame
	CardGlobal.current_held_item = null
	expect(abandon_events == ["reject:slot_locked", "abandoned"] and slot_a.is_empty(),
		"Dropping onto empty space should abandon when enabled.")

	# Dragging from a locked slot cancels cleanly without firing card_dropped_on.
	slot_b.unlock()
	card.move_to(slot_b, Card.MoveConfig.new(0.0))
	slot_b.lock()
	var locked_drops: Array[String] = []
	slot_a.card_dropped_on.connect(func(_c): locked_drops.append("a"))
	slot_b.card_dropped_on.connect(func(_c): locked_drops.append("b"))
	_move_pointer(slot_a.position + Vector2(50, 60))
	CardGlobal.current_held_item = card
	await get_tree().process_frame
	await get_tree().process_frame
	expect(locked_drops.is_empty() and not CardGlobal.is_processing() and slot_b.get_card() == card,
		"Dragging from a locked slot should cancel without dropping on a hovered slot.")

	# Freeing a held card stops CardGlobal processing, and freeing root unregisters targets.
	var temp_card := _card(hand)
	CardGlobal.current_held_item = temp_card
	expect(CardGlobal.is_processing(), "CardGlobal should be processing while holding temp_card.")
	temp_card.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	expect(not CardGlobal.is_processing(), "Freeing held card should stop CardGlobal processing.")

	CardGlobal._cursor_override = null
	root.queue_free()
	await get_tree().process_frame
	expect(CardGlobal._drop_targets.size() == base_target_count,
		"Freeing slots and mats should unregister them from CardGlobal._drop_targets.")
