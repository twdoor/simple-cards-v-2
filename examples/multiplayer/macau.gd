## Macau for two to six players. Only this game script talks to Godot multiplayer.
## The host runs the rules and sends each player a separate view of the table.
extends CanvasLayer


const DEFAULT_ADDRESS := "127.0.0.1"
const HOST_PEER_ID := 1
const MAX_PLAYERS := 6
const ONE_DECK_MAX_PLAYERS := 3
const STARTING_HAND_SIZE := 5
const DEAL_DURATION := 0.16
const PLAY_DURATION := 0.16
const DRAW_DURATION := 0.12
const DISCARD_REFILL_DURATION := 0.08

const VALUE_JACK := 11
const VALUE_QUEEN := 12
const VALUE_KING := 13
const VALUE_ACE := 14


enum Phase { WAITING, PLAYING, GAME_OVER }


@export var deck: CardDeck
@export var opponent_scene: PackedScene
@export var port := 24455

@onready var deck_manager: CardDeckManager = $CardDeckManager
@onready var player_hand: CardHand = %PlayerHand
@onready var opponents_box: HBoxContainer = %OpponentsBox
@onready var host_button: Button = %HostButton
@onready var join_button: Button = %JoinButton
@onready var start_button: Button = %StartButton
@onready var draw_button: Button = %DrawButton
@onready var snapshot_button: Button = %SnapshotButton
@onready var status_label: Label = %StatusLabel
@onready var turn_label: Label = %TurnLabel
@onready var draw_state_label: Label = %DrawStateLabel
@onready var draw_pile: CardPile = %DrawPile
@onready var play_pile: CardPile = %PlayPile

var phase: Phase = Phase.WAITING
var player_peer_ids: Array[int] = [HOST_PEER_ID]
var current_turn_index: int = 0
var draw_active: bool = false
var draw_amount: int = 0
var last_message: String = "Host or join, then start a Macau match."
var hand_counts: Array[int] = []
var winner_peer_id: int = 0
var _pending_local_action: bool = false
var _peer: ENetMultiplayerPeer

# Only the host needs nodes for other players' hands. Clients receive counts.
var _hands: Dictionary[int, CardContainer] = {}


func _ready() -> void:
	draw_pile.show_cards = true
	play_pile.show_cards = true
	player_hand.enable_reordering = false
	_hands[HOST_PEER_ID] = player_hand
	host_button.pressed.connect(_host_game)
	join_button.pressed.connect(_join_game)
	start_button.pressed.connect(_start_match)
	draw_button.pressed.connect(_draw_or_take_penalty)
	snapshot_button.pressed.connect(_request_snapshot)

	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)
	_refresh_ui()


func _host_game() -> void:
	var peer := ENetMultiplayerPeer.new()
	var error := peer.create_server(port, MAX_PLAYERS - 1)
	if error != OK:
		status_label.text = "Host failed: %s" % error_string(error)
		return
	# All traffic goes through the host. Clients never send each other RPCs.
	(multiplayer as SceneMultiplayer).server_relay = false
	_peer = peer
	multiplayer.multiplayer_peer = peer
	_broadcast_game_state("Hosting on UDP %d. Waiting for players." % port)


func _join_game() -> void:
	var peer := ENetMultiplayerPeer.new()
	var error := peer.create_client(DEFAULT_ADDRESS, port)
	if error != OK:
		status_label.text = "Join failed: %s" % error_string(error)
		return
	_peer = peer
	multiplayer.multiplayer_peer = peer
	last_message = "Joining %s:%d..." % [DEFAULT_ADDRESS, port]
	_refresh_ui()


func _start_match() -> void:
	if not _has_active_network_peer() or not multiplayer.is_server() or phase == Phase.PLAYING:
		return
	if not deck:
		_broadcast_game_state("No standard deck assigned.")
		return
	if player_peer_ids.size() < 2:
		_broadcast_game_state("Need at least 2 players to start.")
		return

	_clear_table()
	deck_manager.setup(_build_macau_deck(player_peer_ids.size()), draw_pile)
	await _deal_starting_hands()
	var discard_config := Card.MoveConfig.new(DEAL_DURATION)
	discard_config.face = Card.MoveFace.FRONT
	await draw_pile.deal_to(play_pile, 1, discard_config)

	phase = Phase.PLAYING
	current_turn_index = 0
	draw_active = false
	draw_amount = 0
	winner_peer_id = 0

	_broadcast_game_state("New Macau match. Starting %s; %s begins." % [
		_card_label(play_pile.peek_top()),
		_player_name(_current_turn_peer_id()),
	], DEAL_DURATION)


func _build_macau_deck(player_count: int) -> CardDeck:
	var macau_deck := CardDeck.new()
	var deck_count := 1 if player_count <= ONE_DECK_MAX_PLAYERS else 2
	macau_deck.deck_name = StringName("Macau %d deck%s" % [deck_count, "" if deck_count == 1 else "s"])

	for _copy_index in deck_count:
		for card_resource in deck.cards:
			macau_deck.cards.append(card_resource)

	return macau_deck


func _deal_starting_hands() -> void:
	var config := Card.MoveConfig.new(DEAL_DURATION)
	config.face = Card.MoveFace.FRONT
	for _round_index in STARTING_HAND_SIZE:
		for peer_id in player_peer_ids:
			var hand := _hand_for_peer(peer_id)
			if hand:
				await draw_pile.deal_to(hand, 1, config)


func _clear_table() -> void:
	for container in [draw_pile, play_pile]:
		container.clear_and_free()
	for hand in _hands.values():
		hand.clear_and_free()


func _on_card_clicked(card: Card) -> void:
	if not _can_play() or not player_hand.has_card(card):
		return
	if not _is_card_playable(card):
		status_label.text = "%s is not playable on %s." % [_card_label(card), _card_label(play_pile.peek_top())]
		return

	if multiplayer.is_server():
		_play_card_on_host(card.card_id, HOST_PEER_ID)
	else:
		_pending_local_action = true
		_refresh_ui()
		_request_play_card.rpc_id(HOST_PEER_ID, card.card_id)


@rpc("any_peer", "reliable")
func _request_play_card(card_id: StringName) -> void:
	if multiplayer.is_server():
		_play_card_on_host(card_id, multiplayer.get_remote_sender_id())


func _play_card_on_host(card_id: StringName, peer_id: int) -> void:
	if phase != Phase.PLAYING or peer_id != _current_turn_peer_id():
		_broadcast_game_state("It is %s's turn." % _player_name(_current_turn_peer_id()))
		return

	var hand := _hand_for_peer(peer_id)
	var card: Card
	for candidate in hand.cards:
		if candidate.card_id == card_id:
			card = candidate
			break
	if not card or not _is_card_playable(card):
		_broadcast_game_state("That card cannot be played.")
		return

	card.move_to(play_pile, Card.MoveConfig.new(PLAY_DURATION))
	var message := _apply_play_effect(card, peer_id)
	if hand.is_empty():
		phase = Phase.GAME_OVER
		winner_peer_id = peer_id
		draw_active = false
		draw_amount = 0
		message = "%s played %s and wins." % [_player_name(peer_id), _card_label(card)]

	_broadcast_game_state(message, PLAY_DURATION)


func _apply_play_effect(card: Card, peer_id: int) -> String:
	var value := _card_value(card)
	var card_label := _card_label(card)

	if draw_active:
		match value:
			VALUE_JACK:
				draw_amount += 2
				_advance_turn()
				return "%s stacked %s. Draw is now %d." % [_player_name(peer_id), card_label, draw_amount]
			VALUE_QUEEN:
				draw_amount += 3
				_advance_turn()
				return "%s stacked %s. Draw is now %d." % [_player_name(peer_id), card_label, draw_amount]
			VALUE_KING:
				draw_active = false
				draw_amount = 0
				_advance_turn()
				return "%s denied the draw with %s." % [_player_name(peer_id), card_label]

	if value == VALUE_JACK:
		draw_active = true
		draw_amount = 2
		_advance_turn()
		return "%s played %s. Draw 2 is active." % [_player_name(peer_id), card_label]
	if value == VALUE_QUEEN:
		draw_active = true
		draw_amount = 3
		_advance_turn()
		return "%s played %s. Draw 3 is active." % [_player_name(peer_id), card_label]
	if value == VALUE_ACE:
		var skipped_peer_id := _next_peer_id(1)
		_advance_turn(2)
		return "%s played %s and skipped %s." % [
			_player_name(peer_id),
			card_label,
			_player_name(skipped_peer_id),
		]

	_advance_turn()
	return "%s played %s." % [_player_name(peer_id), card_label]


func _draw_or_take_penalty() -> void:
	if not _can_play():
		return
	if multiplayer.is_server():
		_draw_for_player_on_host(HOST_PEER_ID)
	else:
		_pending_local_action = true
		_refresh_ui()
		_request_draw.rpc_id(HOST_PEER_ID)


@rpc("any_peer", "reliable")
func _request_draw() -> void:
	if multiplayer.is_server():
		_draw_for_player_on_host(multiplayer.get_remote_sender_id())


func _draw_for_player_on_host(peer_id: int) -> void:
	if phase != Phase.PLAYING or peer_id != _current_turn_peer_id():
		_broadcast_game_state("It is %s's turn." % _player_name(_current_turn_peer_id()))
		return

	var requested := draw_amount if draw_active else 1
	var was_penalty := draw_active
	var drawn := await _draw_cards_for_peer(peer_id, requested)

	if was_penalty:
		draw_active = false
		draw_amount = 0

	_advance_turn()

	var message := "%s drew %d card%s." % [
		_player_name(peer_id),
		drawn,
		"" if drawn == 1 else "s",
	]
	if was_penalty:
		message = "%s took the draw penalty and drew %d card%s." % [
			_player_name(peer_id),
			drawn,
			"" if drawn == 1 else "s",
		]
	if drawn < requested:
		message += " The deck ran out."

	_broadcast_game_state(message, DRAW_DURATION)


func _draw_cards_for_peer(peer_id: int, count: int) -> int:
	var hand := _hand_for_peer(peer_id)
	if not hand:
		return 0

	var config := Card.MoveConfig.new(DRAW_DURATION)
	config.face = Card.MoveFace.FRONT
	var drawn := 0
	for _i in count:
		if draw_pile.is_empty():
			await _refill_draw_pile_from_discard()
		if draw_pile.is_empty():
			break
		await draw_pile.deal_to(hand, 1, config)
		drawn += 1

	return drawn


func _refill_draw_pile_from_discard() -> void:
	if play_pile.get_card_count() <= 1:
		return

	var top_card := play_pile.peek_top()
	var refill_cards: Array[Card] = []
	for card in play_pile.cards:
		if card != top_card:
			refill_cards.append(card)

	var config := Card.MoveConfig.new(DISCARD_REFILL_DURATION)
	config.face = Card.MoveFace.BACK
	await play_pile.move_cards_to(refill_cards, draw_pile, config, 0.0, true)
	draw_pile.shuffle()


func _is_card_playable(card: Card) -> bool:
	if not card:
		return false

	var value := _card_value(card)
	if draw_active:
		return value == VALUE_JACK or value == VALUE_QUEEN or value == VALUE_KING

	var top_card := play_pile.peek_top()
	if not top_card:
		return true

	return _card_suit(card) == _card_suit(top_card) or value == _card_value(top_card)


# The same three keys describe each recipient's view, even though their local
# hand is a CardHand and the host stores it in a background CardPile.
func _send_state_to(peer_id: int, duration: float = 0.0) -> void:
	var hand := _hand_for_peer(peer_id)
	if not hand:
		return
	var table := CardTable.new({&"draw": draw_pile, &"discard": play_pile, &"hand": hand})
	var snapshot := table.get_snapshot(func(card: Card): return card.get_parent() != draw_pile)
	var state := {
		"phase": phase,
		"players": player_peer_ids,
		"turn_index": current_turn_index,
		"draw_amount": draw_amount,
		"hand_counts": hand_counts,
		"winner_peer": winner_peer_id,
		"message": last_message,
	}
	_receive_state.rpc_id(peer_id, state, snapshot, duration)


func _broadcast_game_state(message: String, duration: float = 0.0) -> void:
	last_message = message
	hand_counts = _current_hand_counts()
	_refresh_ui()
	for peer_id in player_peer_ids:
		if peer_id != HOST_PEER_ID:
			_send_state_to(peer_id, duration)


@rpc("authority", "reliable")
func _receive_state(state: Dictionary, snapshot: Dictionary, duration: float) -> void:
	var table := CardTable.new({&"draw": draw_pile, &"discard": play_pile, &"hand": player_hand}, deck.cards)
	table.hidden_back_layout = LayoutID.STANDARD_BACK_LAYOUT
	if not table.apply_snapshot(snapshot, duration):
		push_error("Macau received a table that doesn't match its deck or containers.")
		return

	_pending_local_action = false
	phase = state.phase
	player_peer_ids.assign(state.players)
	current_turn_index = state.turn_index
	draw_amount = state.draw_amount
	draw_active = draw_amount > 0
	hand_counts.assign(state.hand_counts)
	winner_peer_id = state.winner_peer
	last_message = state.message
	_refresh_ui()


func _request_snapshot() -> void:
	if multiplayer.is_server():
		_broadcast_game_state(last_message)
	else:
		_request_game_state.rpc_id(HOST_PEER_ID)


@rpc("any_peer", "reliable")
func _request_game_state() -> void:
	if multiplayer.is_server():
		_send_state_to(multiplayer.get_remote_sender_id())


func _on_peer_connected(peer_id: int) -> void:
	if not multiplayer.is_server():
		return
	if phase != Phase.WAITING or player_peer_ids.size() >= MAX_PLAYERS:
		multiplayer.multiplayer_peer.disconnect_peer(peer_id)
		return

	var hand := CardPile.new()
	hand.visible = false
	hand.cards_focusable = false
	add_child(hand)
	_hands[peer_id] = hand
	player_peer_ids.append(peer_id)
	_broadcast_game_state("Peer %d connected. %d/%d players in lobby." % [peer_id, player_peer_ids.size(), MAX_PLAYERS])


func _on_peer_disconnected(peer_id: int) -> void:
	if not multiplayer.is_server() or not _hands.has(peer_id):
		return
	var match_ended := phase != Phase.WAITING
	_reset_match()
	_hands[peer_id].queue_free()
	_hands.erase(peer_id)
	player_peer_ids.erase(peer_id)
	var message := "Peer %d disconnected. %d/%d players in lobby." % [peer_id, player_peer_ids.size(), MAX_PLAYERS]
	if match_ended:
		message += " Match ended. Players can rejoin before a new match."
	# Several clients may have left in the same ENet poll.
	_broadcast_game_state.call_deferred(message)


func _reset_match() -> void:
	phase = Phase.WAITING
	winner_peer_id = 0
	current_turn_index = 0
	draw_amount = 0
	draw_active = false
	_pending_local_action = false
	_clear_table()


func _on_connected_to_server() -> void:
	_request_snapshot()


func _on_connection_failed() -> void:
	_leave_game("Connection failed. Host or join again.")


func _on_server_disconnected() -> void:
	_leave_game("Server disconnected.")


func _leave_game(message: String) -> void:
	multiplayer.multiplayer_peer = null
	_peer = null
	_reset_match()
	player_peer_ids = [HOST_PEER_ID]
	hand_counts = [0]
	last_message = message
	_refresh_ui()


func _exit_tree() -> void:
	# Stop receiving game RPCs before their target scene disappears.
	if _peer and multiplayer.multiplayer_peer == _peer:
		_peer.close()
		multiplayer.multiplayer_peer = null


func _can_play() -> bool:
	return not _pending_local_action and phase == Phase.PLAYING and _local_view_peer_id() == _current_turn_peer_id()


func _refresh_ui() -> void:
	status_label.text = last_message
	turn_label.text = _turn_text()
	draw_state_label.text = _draw_state_text(draw_pile.get_card_count(), play_pile.get_card_count())

	var active := _has_active_network_peer()
	host_button.disabled = active
	join_button.disabled = active
	start_button.disabled = not active or not multiplayer.is_server() or phase == Phase.PLAYING
	draw_button.disabled = not _can_play()
	snapshot_button.disabled = not active or multiplayer.multiplayer_peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED

	for card in player_hand.cards:
		if not card.card_clicked.is_connected(_on_card_clicked):
			card.card_clicked.connect(_on_card_clicked)
		card.disabled = not _can_play()
		card.undraggable = true
	_update_opponent_views()


func _turn_text() -> String:
	if phase == Phase.WAITING:
		return "Lobby: %d/%d players" % [player_peer_ids.size(), MAX_PLAYERS]
	if phase == Phase.GAME_OVER:
		if winner_peer_id != 0:
			return "Winner: %s" % _relative_player_name(winner_peer_id, _local_view_peer_id())
		return "Match ended."

	var turn_peer_id := _current_turn_peer_id()
	var turn_owner := _relative_player_name(turn_peer_id, _local_view_peer_id())
	if draw_active:
		return "%s to respond to draw %d" % [turn_owner, draw_amount]
	return "%s to play" % turn_owner


func _draw_state_text(draw_count: int, discard_count: int) -> String:
	var active_text := "active draw %d" % draw_amount if draw_active else "no active draw"
	var deck_text := "1 deck" if player_peer_ids.size() <= ONE_DECK_MAX_PLAYERS else "2 decks"
	return "%s | draw %d | discard %d | %s" % [deck_text, draw_count, discard_count, active_text]


func _update_opponent_views() -> void:
	for child in opponents_box.get_children():
		opponents_box.remove_child(child)
		child.queue_free()

	var viewer_peer_id := _local_view_peer_id()
	for peer_id in player_peer_ids:
		if peer_id == viewer_peer_id:
			continue

		var view := _create_opponent_view(peer_id)
		opponents_box.add_child(view)


func _create_opponent_view(peer_id: int) -> Control:
	var view: Control = null
	if opponent_scene:
		view = opponent_scene.instantiate() as Control
	if not view:
		var label := Label.new()
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		view = label

	var count := _hand_count_for_peer(peer_id)
	var is_turn := phase == Phase.PLAYING and peer_id == _current_turn_peer_id()
	var player_label := _relative_player_name(peer_id, _local_view_peer_id())
	if view.has_method("set_player_info"):
		view.call("set_player_info", player_label, count, is_turn)
	elif view is Label:
		(view as Label).text = "%s\n%d cards" % [player_label, count]

	return view


func _advance_turn(steps: int = 1) -> void:
	if player_peer_ids.is_empty():
		current_turn_index = 0
		return
	current_turn_index = (current_turn_index + steps) % player_peer_ids.size()


func _current_turn_peer_id() -> int:
	if player_peer_ids.is_empty():
		return HOST_PEER_ID
	current_turn_index = clampi(current_turn_index, 0, player_peer_ids.size() - 1)
	return player_peer_ids[current_turn_index]


func _next_peer_id(steps: int = 1) -> int:
	if player_peer_ids.is_empty():
		return HOST_PEER_ID
	var index := (current_turn_index + steps) % player_peer_ids.size()
	return player_peer_ids[index]


func _hand_for_peer(peer_id: int) -> CardContainer:
	return _hands.get(peer_id)


func _current_hand_counts() -> Array[int]:
	var counts: Array[int] = []
	for peer_id in player_peer_ids:
		var hand := _hand_for_peer(peer_id)
		counts.append(hand.get_card_count() if hand else 0)
	return counts


func _hand_count_for_peer(peer_id: int) -> int:
	var index := player_peer_ids.find(peer_id)
	if index >= 0 and index < hand_counts.size():
		return hand_counts[index]

	var hand := _hand_for_peer(peer_id)
	return hand.get_card_count() if hand else 0


func _local_view_peer_id() -> int:
	if not _peer or _peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return HOST_PEER_ID
	return _peer.get_unique_id()


func _has_active_network_peer() -> bool:
	return _peer != null and _peer.get_connection_status() != MultiplayerPeer.CONNECTION_DISCONNECTED


func _player_name(peer_id: int) -> String:
	if peer_id == HOST_PEER_ID:
		return "Host"
	return "Peer %d" % peer_id


func _relative_player_name(peer_id: int, viewer_peer_id: int) -> String:
	if peer_id == viewer_peer_id:
		return "You"
	return _player_name(peer_id)


func _card_value(card: Card) -> int:
	if not card or not card.card_data:
		return -1
	var standard := card.card_data as StandardCardResource
	return standard.value if standard else -1


func _card_suit(card: Card) -> int:
	if not card or not card.card_data:
		return -1
	var standard := card.card_data as StandardCardResource
	return int(standard.card_suit) if standard else -1


func _card_label(card: Card) -> String:
	if not card:
		return "no card"
	return "%s of %s" % [_value_label(_card_value(card)), _suit_label(_card_suit(card))]


func _value_label(value: int) -> String:
	match value:
		VALUE_JACK:
			return "J"
		VALUE_QUEEN:
			return "Q"
		VALUE_KING:
			return "K"
		VALUE_ACE:
			return "A"
		_:
			return str(value)


func _suit_label(suit: int) -> String:
	match suit:
		StandardCardResource.Suit.CLUBS:
			return "Clubs"
		StandardCardResource.Suit.DIAMOND:
			return "Diamonds"
		StandardCardResource.Suit.HEART:
			return "Hearts"
		StandardCardResource.Suit.SPADE:
			return "Spades"
		_:
			return "Unknown"
