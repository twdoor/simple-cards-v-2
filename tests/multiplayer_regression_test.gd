## Exercises the addon in a single scene without a multiplayer peer or RPCs.
extends Node


class TestIdleAnimation extends CardAnimationResource:
	var play_count := 0

	func play_animation(_layout: CardLayout) -> void:
		play_count += 1


class TestResource extends CardResource:
	@export var stats := {"values": [2, 4]}
	@export var artwork := Resource.new()
	@export var mixed := [1, {"nested": Resource.new()}]


var _failures: Array[String] = []


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	await _test_restore()
	await _test_hidden_cards()
	await _test_transfer()
	_test_resources()
	_test_rejection()
	await get_tree().process_frame
	for failure in _failures:
		push_error(failure)
	if _failures.is_empty():
		print("Multiplayer regression tests passed.")
	get_tree().quit(0 if _failures.is_empty() else 1)


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)


func _pile() -> CardPile:
	var pile := CardPile.new()
	pile.card_move_duration = 0.0
	add_child(pile)
	return pile


func _card(container: CardContainer, data: CardResource = null) -> Card:
	var card := Card.new(data)
	card.move_to(container, -1, CardMoveStyle.instant())
	return card


func _test_restore() -> void:
	var template := StandardCardResource.new()
	template.definition_id = &"jack"
	template.value = 11
	var source := _pile()
	var destination := _pile()
	var unrelated := _pile()
	var outside := _card(unrelated)
	var first := _card(source, template)
	var second := _card(source, template)
	first.set_layout(LayoutID.DEFAULT)
	second.flip()
	var writer := CardTable.new({"cards": source})
	var reader := CardTable.new({&"cards": destination}, [template])

	var state := writer.get_snapshot()
	_expect(first.card_id != second.card_id, "Two instances of one definition shared an ID.")
	_expect(state == writer.get_snapshot(), "IDs changed between snapshots.")
	_expect(state.size() == 1 and state.cards.size() == 2, "Unlisted containers entered the snapshot.")
	state.cards[0].data.value = 7
	state.cards[1].data.value = 9
	_expect(reader.apply_snapshot(bytes_to_var(var_to_bytes(state))), "Serialized table failed to restore.")
	var a := destination.get_card_at(0)
	var b := destination.get_card_at(1)
	_expect(a.card_id == first.card_id and b.card_id == second.card_id, "Card order or IDs changed.")
	_expect(a.is_front_face and not b.is_front_face, "Face state changed.")
	_expect(a.current_layout_name == LayoutID.DEFAULT, "A template overrode a live card's layout.")
	_expect(a.card_data.value == 7 and b.card_data.value == 9, "Copies of one definition shared mutable state.")
	_expect(template.value == 11 and first.card_data.value == 11, "Restore mutated the shared template.")
	_expect(reader.get_snapshot() == state, "Restored visible data did not round-trip.")

	state.cards.reverse()
	_expect(reader.apply_snapshot(state) and destination.cards == [b, a], "Reorder replaced the existing nodes.")
	state.cards.pop_back()
	_expect(reader.apply_snapshot(state), "Removing a card from the snapshot failed.")
	await get_tree().process_frame
	_expect(not is_instance_valid(a) and destination.cards == [b], "A removed card survived a full snapshot.")
	_expect(unrelated.cards == [outside] and source.cards == [first, second], "A table mutated unrelated containers.")


func _test_hidden_cards() -> void:
	var source := _pile()
	var target := _pile()
	var data := StandardCardResource.new()
	data.definition_id = &"secret"
	var secret := _card(source, data)
	var writer := CardTable.new({&"zone": source})
	var reader := CardTable.new({&"zone": target}, [data])
	reader.hidden_back_layout = LayoutID.STANDARD_BACK_LAYOUT
	var visible := writer.get_snapshot()
	var hidden := writer.get_snapshot(func(_card): return false)
	_expect(hidden == {&"zone": [null]}, "Hidden cards leaked identity, layout or resource data.")
	_expect(reader.apply_snapshot(visible), "Initial visible card failed to restore.")
	var previous := target.peek_top()
	_expect(reader.apply_snapshot(hidden), "Concealing a visible card failed.")
	await get_tree().process_frame
	var back := target.peek_top()
	_expect(not is_instance_valid(previous), "Concealment retained the previously visible card.")
	_expect(not back.card_data and not back.is_front_face and back.current_layout_name == LayoutID.STANDARD_BACK_LAYOUT,
		"Anonymous back retained a face or private data.")
	_expect(reader.get_snapshot() == hidden, "Re-saving a hidden card gave it an identity.")
	_expect(reader.apply_snapshot(hidden) and target.peek_top() == back, "Unchanged backs were rebuilt.")
	_expect(reader.apply_snapshot(visible) and target.peek_top().card_id == secret.card_id, "Reveal lost its visible ID.")
	_expect(target.peek_top().card_data != null and target.peek_top().is_front_face, "Reveal did not restore data and face.")


func _test_transfer() -> void:
	var pile := _pile()
	var hand := CardHand.new()
	hand.shape = LineShape.new()
	hand.position = Vector2(300, 180)
	var idle := TestIdleAnimation.new()
	hand.idle_animation = idle
	add_child(hand)
	var card := _card(pile)
	var table := CardTable.new({&"hand": hand, &"pile": pile})
	var state := table.get_snapshot()
	state.hand.append(state.pile.pop_back())
	var actions := []
	hand.card_added.connect(func(c, _i): actions.append(c))
	pile.card_removed.connect(func(c, _i): actions.append(c))
	var origin := card.global_position
	_expect(table.apply_snapshot(state, 0.05), "Animated snapshot failed.")
	_expect(card.get_parent() == hand and hand.cards == [card] and pile.is_empty(), "Transfer lost membership.")
	_expect(card.global_position.is_equal_approx(origin), "Animated transfer snapped on arrival.")
	await get_tree().create_timer(0.12).timeout
	_expect(card.position.is_equal_approx(hand.get_card_target_position(card)), "Snapshot animation missed its endpoint.")
	_expect(not card.disabled and card.visible and idle.play_count > 0, "Transfer did not restore input, visibility or idle.")
	_expect(actions.is_empty(), "Snapshot replayed local game actions.")
	card.get_layout().card_size = Vector2i(105, 150)
	_expect(card.size == Vector2(105, 150), "Resizing a transferred layout did not update its card.")
	card.move_to(pile, -1, CardMoveStyle.instant())
	_expect(pile.peek_top() == card, "Creating a table changed normal local moves.")


func _test_resources() -> void:
	var template := TestResource.new()
	template.definition_id = &"test"
	var source := _pile()
	_card(source, template)
	var table := CardTable.new({&"cards": source}, [template])
	var state := table.get_snapshot()
	var data: Dictionary = state.cards[0].data
	_expect(not data.has("artwork") and not data.has("mixed"), "Snapshot included object references.")
	data.stats.values[0] = 15
	_expect(template.stats.values[0] == 2, "Snapshot retained nested source data.")
	_expect(table.apply_snapshot(state), "Failed to restore nested data.")
	data.stats.values[0] = 30
	_expect(source.peek_top().card_data.stats.values[0] == 15, "Restored card retained the input dictionary.")


func _test_rejection() -> void:
	var left := _pile()
	var right := _pile()
	var a := _card(left)
	var b := _card(right)
	var table := CardTable.new({&"left": left, &"right": right})
	var original := table.get_snapshot()
	var invalid := original.duplicate(true)
	invalid.right[0].id = a.card_id
	_expect(not table.apply_snapshot(invalid), "Duplicate IDs were accepted.")
	invalid = original.duplicate(true)
	invalid.left.clear()
	invalid.right[0].definition = &"unregistered"
	_expect(not table.apply_snapshot(invalid), "Unknown local template was accepted.")
	_expect(not table.apply_snapshot({"left": []}), "Incomplete snapshot was accepted.")
	right.max_cards = 1
	invalid = original.duplicate(true)
	invalid.right.append(invalid.left.pop_back())
	_expect(not table.apply_snapshot(invalid), "Snapshot exceeded container capacity.")
	_expect(left.cards == [a] and right.cards == [b] and table.get_snapshot() == original,
		"Rejected snapshot changed the table.")
