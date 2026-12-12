# Multiplayer and snapshots

[Documentation](../README.md#documentation) · [API reference](API.md#cardtable-experimental)

All card operations run locally. Your game decides which actions are legal,
who sees each card and how to send updates. The optional **experimental**
`CardTable` helper converts a set of containers to a dictionary and restores it
on another table. You can use it in a scene with no multiplayer connection.

## Capture a view

Give each container a name meaningful to your game. Use matching names on both
sides. Their scene paths and container types can differ. For example, the host
can store a player's hand in a `CardPile` while that player displays a `CardHand`.

```gdscript
func view_for(hand: CardContainer) -> Dictionary:
    var table := CardTable.new({
        &"draw": draw_pile,
        &"discard": discard_pile,
        &"hand": hand,
    })
    return table.get_snapshot(func(card: Card):
        return card.get_parent() != draw_pile
    )
```

Each key maps to an array of cards in container order, with the top card last.
A visible entry contains the card's instance ID, definition key, stored data,
front and back layout IDs and current face. The callback replaces each hidden
card with `null`, preserving only its position. The example sends the draw pile
as an array of anonymous backs. Other hands are omitted entirely.

**Without a visibility callback, all known cards are included.** A face-down
card still contains its data. `set_local_face_override()` only changes how a card
looks on the current machine. Build a separate view for each recipient before
sending anything. Keep private fields out of visible card data by overriding
`CardResource.to_snapshot_data()`.

## Restore the table

Supply the receiver with the definitions it can display. For a standard deck,
pass `deck.cards`. The receiver looks up definitions locally and makes a separate
resource copy for each visible card. It never loads a path from the incoming state.

```gdscript
@export var deck: CardDeck
@onready var table := CardTable.new({
    &"draw": %DrawPile,
    &"discard": %DiscardPile,
    &"hand": %PlayerHand,
}, deck.cards)

func show_table(snapshot: Dictionary) -> void:
    if not table.apply_snapshot(snapshot, 0.2):
        push_warning("Table and snapshot do not match.")
        return
    # Update local input, counts and turn indicators here.
```

- `Card.card_id` identifies one live card and stays with it between containers.
  The first read generates an ID unless you assigned one yourself.
- `CardResource.definition_id` identifies the template. Two copies of the same
  card share a definition key. Saved resources default to their resource path.
  Give runtime templates an explicit key on both sides.
- The default serializer copies stored values, skipping object references,
  callables, signals, RIDs and collections containing them. Override
  `to_snapshot_data()` and `apply_snapshot_data(data)` together for custom formats.
- `table.hidden_back_layout` selects the local layout for anonymous backs.
  It defaults to the built-in back unless you changed the global default.
  Hidden entries carry no ID, so a reveal creates a newly identified card.

A snapshot replaces the contents of every listed container. Cards missing from
the snapshot are freed. Unlisted containers are untouched. A positive duration
animates the arrangement. Use zero for an immediate restore. The return value
reports whether restoration succeeded, independently of animation completion.

Restoration checks the container set, capacity, visible IDs and available
templates. It bypasses placement rules and does not emit gameplay transfer
signals such as `card_added` and `card_removed`. Apply state only after your game
has accepted it. The game handles ordering, rejection, retries, turns and scores.

## Try Macau

Run [macau.tscn](../examples/multiplayer/macau.tscn) in two to six instances.
Press **Host** in one instance, **Join** in the others, then **Start** on the
host. The example connects to localhost on UDP port 24455 by default.

The [game script](../examples/multiplayer/macau.gd) shows how the pieces fit together.

1. A player clicks a card or draws. The client sends a card ID or draw request.
2. The host checks the sender, turn, hand membership and game rules. It applies
   accepted actions using ordinary local card methods.
3. The host sends each player a snapshot together with the turn, penalty and
   opponent counts. Each client restores its own hand, the discard and a masked
   draw pile. The host has the complete deck and all hands.
4. **Snapshot** requests a fresh view. Disconnecting ends the current match and
   returns the host to the lobby. Players can rejoin for a new match.

Two or three players use one deck. Four to six use two. Match suit or value to
play. Aces skip a turn. Jacks and queens add two and three cards respectively
to a draw penalty. Respond with another jack or queen, cancel with a king, or
draw the penalty. The initial discard has no special effect. Empty your hand to win.

## Migrating from 2.14

Remove the network manager node and any `CardGlobal` manager calls. Replace
container network IDs with keys in the table dictionary. Replace ownership and
visibility settings with your game's checks and snapshot callback. Move sends
and requests to the game controller. A call such as `card.move_to(hand)` always
changes the local table if accepted.

Replace `network_id` on cards with `card_id`, and `network_resource_id` on
definitions with `definition_id`. Rename custom serialization overrides to
`to_snapshot_data()` and `apply_snapshot_data(data)`. The old command and
snapshot formats have been removed.
