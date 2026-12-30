## Captures and restores an explicit set of containers. The game chooses when to
## take a snapshot, who can see each card, and how to deliver it.
## @experimental: The snapshot format may change.
class_name CardTable extends RefCounted

## Face to use locally for anonymous cards. Empty selects the default back.
var hidden_back_layout: StringName = &""

var _containers: Dictionary[StringName, CardContainer] = {}
var _definitions: Dictionary[StringName, CardResource] = {}


## Anonymous placeholders have no link to the original card, even across shuffles.
class CardBack extends Card:
	pass


## Use the same keys on each table. Supply local templates for visible cards
## when restoring, e.g. CardTable.new({&"hand": hand, &"draw": pile}, deck.cards).
func _init(containers: Dictionary, definitions: Array[CardResource] = []) -> void:
	for key in containers:
		_containers[StringName(key)] = containers[key]
	for resource in definitions:
		if resource:
			_definitions[resource.get_definition_id()] = resource


## Each key maps to cards in container order. A visibility callback receives a
## Card and returns true for visible cards. Without a callback all cards are visible.
func get_snapshot(can_see: Callable = Callable()) -> Dictionary:
	var snapshot := {}
	var seen := {}
	for key in _containers:
		if not is_instance_valid(_containers[key]):
			push_error("Missing table container: " + key)
			return {}
		var entries := []
		for card in _containers[key].cards:
			if card is CardBack or (not can_see.is_null() and not can_see.call(card)):
				entries.append(null)
				continue
			var data := card.card_data
			var definition := data.get_definition_id() if data else &""
			if data and definition.is_empty():
				push_error("A runtime CardResource needs a definition_id for snapshots.")
				return {}
			if seen.has(card.card_id):
				push_error("Duplicate card_id in table: " + card.card_id)
				return {}
			seen[card.card_id] = true
			entries.append({
				"id": card.card_id,
				"definition": definition,
				"data": data.to_snapshot_data() if data else {},
				"face_up": card.is_front_face,
				"front": card.front_layout_name,
				"back": card.back_layout_name,
			})
		snapshot[key] = entries
	return snapshot


## Restores the complete table without replaying gameplay actions or their signals.
## Returns false on mismatched containers, IDs, capacities or missing templates.
func apply_snapshot(snapshot: Dictionary, duration: float = 0.0) -> bool:
	if not _can_apply(snapshot):
		return false

	var existing: Dictionary[StringName, Card] = {}
	for container in _containers.values():
		for card in container.cards:
			if not card is CardBack:
				existing[card.card_id] = card

	# Plan every destination first so swaps, deletions and transfers are independent
	# of the order in which the game listed its containers.
	var orders := {}
	var destinations: Dictionary[Card, CardContainer] = {}
	for key in _containers:
		var container := _containers[key]
		var order: Array[Card] = []
		for entry in snapshot[key]:
			var card: Card
			if entry == null:
				card = container.get_card_at(order.size())
				if not card is CardBack:
					card = CardBack.new()
			else:
				card = existing.get(entry.id)
				if not card:
					card = Card.new()
					card.card_id = entry.id
			order.append(card)
			destinations[card] = container
		orders[key] = order

	for key in _containers:
		var container := _containers[key]
		for card in container.get_cards():
			if destinations.get(card) == container:
				continue
			container._stop_card_idle(card)
			container._raw_unregister(card)
			if not destinations.has(card):
				card.hide()
				card.queue_free()

	for key in _containers:
		var container := _containers[key]
		var order: Array[Card] = orders[key]
		for index in order.size():
			var card := order[index]
			var entry = snapshot[key][index]
			_restore_card(card, container, entry)
		container.cards.assign(order)
		container._finish_snapshot_restore(duration)
	return true


func _restore_card(card: Card, container: CardContainer, entry: Variant) -> void:
	var data: CardResource
	if entry != null and not entry.definition.is_empty():
		data = _definitions[entry.definition].duplicate(true)
		data.definition_id = entry.definition
		data.apply_snapshot_data(entry.data.duplicate(true))
	if data or card.card_data:
		card.card_data = data

	var face_up: bool = entry != null and entry.face_up
	var front: StringName = entry.front if entry != null else CardGlobal.def_front_layout
	var back: StringName = entry.back if entry != null else hidden_back_layout
	if back.is_empty():
		back = CardGlobal.def_back_layout
	var entering := card.get_parent() != container
	var had_parent := card.get_parent() != null
	var from_center := card.get_global_transform() * card.pivot_offset
	var from_rot := card._get_global_rotation_degrees()
	var from_scale := card.scale
	if not had_parent:
		card.front_layout_name = front
		card.back_layout_name = back
		card.is_front_face = face_up
		container.add_child(card)
	elif entering:
		card._reparent_to(container)
	# New cards resolve resource defaults on ready. Reapply per-card overrides.
	var old_layout := card.front_layout_name if card.is_front_face else card.back_layout_name
	var layout := front if face_up else back
	card.front_layout_name = front
	card.back_layout_name = back
	if card.is_front_face != face_up:
		card.is_front_face = face_up
	elif old_layout != layout:
		card.layout_name = layout
	if entering:
		container._raw_register(card)
		if had_parent:
			card._set_global_rotation_degrees(from_rot)
			card.scale = from_scale
			card.global_position = from_center - card.get_global_transform().basis_xform(card.pivot_offset)


func _can_apply(snapshot: Dictionary) -> bool:
	if snapshot.size() != _containers.size():
		return false
	var seen := {}
	var containers := {}
	for key in _containers:
		var container := _containers[key]
		if not is_instance_valid(container) or not container.is_inside_tree() or not snapshot.get(key) is Array:
			return false
		if containers.has(container):
			return false
		containers[container] = true
		if container.max_cards >= 0 and snapshot[key].size() > container.max_cards:
			return false
		for entry in snapshot[key]:
			if entry == null:
				continue
			if not entry is Dictionary or not _is_id(entry.get("id")) or entry.id.is_empty() or seen.has(entry.id):
				return false
			seen[entry.id] = true
			if not _is_id(entry.get("definition")) or not entry.get("data") is Dictionary:
				return false
			if not entry.definition.is_empty() and not _definitions.has(entry.definition):
				return false
			if not entry.get("face_up") is bool or not _is_id(entry.get("front")) or not _is_id(entry.get("back")):
				return false
	return true


func _is_id(value: Variant) -> bool:
	return value is StringName or value is String
