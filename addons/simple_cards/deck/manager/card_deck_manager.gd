## Manages a [CardDeck] by populating [CardPile] nodes with [Card] instances.
##
## CardDeckManager is intentionally minimal. It initializes piles from a deck definition
## and provides convenience methods for common operations. For game-specific logic
## (solitaire dealing, hand limits, turn structure), extend this class.
## [br][br]
## You normally add [CardPile] nodes in the scene tree and assign [member starting_pile]
## via exports or code. If none is assigned when [method setup] runs, a child [CardPile]
## is created automatically.
@tool @icon("uid://u56pws80lkxh")
class_name CardDeckManager extends Node


#region Signals

## Emitted after [method setup] completes.
signal deck_initialized()
## Emitted when a card instance is created during setup.
signal card_created(card: Card, resource: CardResource)

#endregion


#region Exports

## The deck definition to use.
@export var deck: CardDeck

## The pile to populate on setup. If [code]null[/code], a child CardPile is created automatically.
@export var starting_pile: CardPile

## Face of newly created cards. Defaults to face down.
@export var starting_face: CardMoveStyle.Face = CardMoveStyle.Face.BACK

## If [code]true[/code], calls [method setup] automatically on ready.
@export var auto_setup: bool = false

## If [code]true[/code], shuffles the starting pile after populating it.
@export var shuffle_on_setup: bool = true

#endregion


func _validate_property(property: Dictionary) -> void:
	if property.name == "starting_face":
		property.hint = PROPERTY_HINT_ENUM
		property.hint_string = "Keep:0,Front:1,Back:2"


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	if auto_setup:
		setup.call_deferred()


## Populates the starting pile with [Card] instances created from the deck definition.
## [br][br]
## If [param source_deck] is provided, it overrides the exported [member deck].
## If [param target_pile] is provided, it overrides the exported [member starting_pile].
## [br][br]
## Override [method _create_card] to customize card instantiation.
func setup(source_deck: CardDeck = deck, target_pile: CardPile = starting_pile) -> void:
	if source_deck:
		deck = source_deck
	if target_pile:
		starting_pile = target_pile

	if not starting_pile:
		starting_pile = CardPile.new()
		starting_pile.name = "GenPile"
		add_child(starting_pile)

	if not deck:
		push_warning("CardDeckManager: No deck assigned.")
		return

	starting_pile.clear_and_free()

	var created: Array[Card] = []
	for card_resource in deck.cards:
		created.append(_create_card(card_resource))

	var style := CardMoveStyle.instant().with_face(starting_face)
	starting_pile.add_cards(created, -1, 0.0, style)
	for i in created.size():
		card_created.emit(created[i], deck.cards[i])

	if shuffle_on_setup:
		starting_pile.shuffle()

	deck_initialized.emit()


## Creates a [Card] node from a [CardResource]. Override to customize card creation
## (e.g., connecting signals, setting properties, using a custom Card subclass).
func _create_card(card_resource: CardResource) -> Card:
	return Card.new(card_resource)
