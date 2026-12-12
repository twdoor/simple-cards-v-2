# Create your first card

[Documentation](../README.md#documentation) · [Card layouts](LAYOUTS.md) · [API reference](API.md)

This tutorial creates a card with a custom title, displays it in a scene, and moves it into a hand. Start with the addon installed and enabled in Godot 4.7.2+; see [installation](../README.md#install-in-your-project).

## 1. Define the card data

Create `res://cards/my_card_resource.gd`:

```gdscript
@tool
class_name MyCardResource
extends CardResource

@export var card_title: String = "First card"
@export var attack: int = 3
```

`CardResource` is abstract, so create your own subclass. `@tool` enables its layout dropdowns in the Inspector. Resources describe cards; `Card` nodes are the instances you interact with during play.

Save the script. In the FileSystem dock, create a new **MyCardResource** resource and save it as `res://cards/my_card.tres`.

## 2. Build the face

In the **Card Layouts** dock, click **New**, choose **CardLayout**, and give the layout the unique ID `my_card_front`. Save its scene in `res://cards/`.

Open the created scene. Set the root's **Card Size** to `160 × 224`. Add a `Label` child named `NameLabel`, and mark it **Access as Unique Name** so `%NameLabel` resolves in the script. Size the label to fit the face.

Attach this script to the layout root, preserving its layout metadata:

```gdscript
@tool
extends CardLayout

@onready var name_label: Label = %NameLabel

func _update_display() -> void:
    var data := card_resource as MyCardResource
    name_label.text = data.card_title if data else "No card data"
    display_updated.emit()
```

`_update_display()` receives data through `card_resource`. Keep it safe when no resource is assigned: editor previews can render an empty face. Add more Controls and exported resource fields as your design grows.

Save the scene and refresh the Card Layouts dock. Make sure the layout is enabled.

## 3. Assign the face to the resource

Open `my_card.tres` in the Inspector. Set **Front Layout Name** to `my_card_front`. Leave **Back Layout Name** empty to use the default back.

This assignment connects your data to your custom face. Creating a layout alone does not assign it to cards. Empty or unavailable IDs fall back to the built-in faces.

## 4. Display a card

Create a scene with a `Control` root and attach this script:

```gdscript
extends Control

func _ready() -> void:
    var data := preload("res://cards/my_card.tres")
    var card := Card.new(data)
    add_child(card)
    card.position = Vector2(200, 150)
    card.card_clicked.connect(_on_card_clicked)

func _on_card_clicked(card: Card) -> void:
    card.flip()
```

Save the scene and press **F6**. You should see “First card.” Drag it to move it; click without dragging to flip it.

## 5. Move the card into a hand

Add a `CardHand` child named `Hand` to the game scene. Give it a visible rectangle, for example position `(100, 300)` and size `(600, 224)`, and assign a `LineShape` resource to its **Shape** property.

Replace the game script with:

```gdscript
extends Control

@onready var hand: CardHand = $Hand

func _ready() -> void:
    var data := preload("res://cards/my_card.tres")
    var card := Card.new(data)
    add_child(card)
    card.position = Vector2(200, 150)
    await card.move_to(hand)
```

The card joins the hand immediately. `await card.move_to(hand)` returns `true` when the card reaches its position, even if another card joins during the animation. It returns `false` if the move is rejected or interrupted. Leave out `await` to start several moves together.

Loaded resources can be shared by multiple cards. If you plan to change data independently per card, duplicate the resource before passing it to `Card.new()`:

```gdscript
var data := preload("res://cards/my_card.tres").duplicate() as MyCardResource
```

## Troubleshooting

| Symptom | Check |
| --- | --- |
| Card Layouts dock is missing | Enable the plugin; reopen a closed dock from **Editor → Editor Docks → Card Layouts**. |
| The card shows the default face | Save and refresh the layout, enable it, and select its ID on the card resource. |
| `%NameLabel` is missing | Name the Label `NameLabel` and enable **Access as Unique Name**. |
| The custom face is blank | Assign the expected resource type and check the Output panel for script errors. |
| Preview does not show resource data | Add `@tool` to the layout script and assign card data to the previewed card. |
| Layout works in the editor but not in an export | Follow the [export requirements](LAYOUTS.md#export-layouts). |

## Next steps

Use the [Balatro example](../examples/balatro/BalatroExample.tscn) to explore selection, decks, and draw/discard. Read [Card layouts](LAYOUTS.md) for custom layout types and shader effects, or the [API reference](API.md) for container acceptance, transfer options, and signals.
