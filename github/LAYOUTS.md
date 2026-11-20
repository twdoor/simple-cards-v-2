# Card layouts

[Documentation](../README.md#documentation) · [First card tutorial](GETTING_STARTED.md) · [API reference](API.md)

Use `CardLayout` for card faces. The [viewport layout example](../examples/cards/viewport_layout) extends it for shaders that need a texture of the complete face, including its child Controls.

## Create a layout

Layouts define how cards look. Open **Card Layouts** and click **New**. Choose **CardLayout** or a custom named subclass from your project. Projects containing the viewport example can also choose **CardViewportLayout**.

Direct layouts contain ordinary Controls. Viewport layouts put those Controls inside `SubViewport`. Both use `card_size` and the same resource and animation APIs.

![Photo of layout creation window](https://github.com/twdoor/simple-cards-v-2/blob/main/github/assets/create_layout_part2.png)

![Photo of default layout](https://github.com/twdoor/simple-cards-v-2/blob/main/github/assets/default_layout.png)

Extend the layout script to update visuals. Add `@tool` if you want live data preview in the editor:

```gdscript
# my_layout.gd
@tool  # Optional: enables live data preview in the editor
extends CardLayout

@onready var name_label: Label = %NameLabel
@onready var image: TextureRect = %CardImage

func _update_display() -> void:
    var data = card_resource as MyCardResource
    if data:
        name_label.text = data.card_name
        image.texture = data.card_image
    display_updated.emit()
```


To offer a reusable custom type in the creation dialog, give its script a `class_name` and extend `CardLayout` or a layout subclass. Use `@tool` for editor previews, and a constructor with no required arguments. The picker refreshes whenever you click **New**.

```gdscript
@tool
class_name FoilCardLayout extends CardViewportLayout

# Optional: provide a scene with your shader and required child nodes.
# This runs before _ready(), so avoid @onready references here.
func get_layout_template() -> PackedScene:
    return load("res://cards/foil_template.tscn")
```

Without an override, the type inherits its base's starter scene. The template root must be a `CardLayout`; the created scene receives your selected script, a new layout ID, and its tags.

To use the viewport example in another project, copy `examples/cards/viewport_layout` into the project at the same path. For viewport effects, add ShaderMaterials to the layout's **Shader Stack** and give
each material a unique **Resource Name**, such as `Foil`. Entries run top to bottom.
Access live materials, shaders, and uniforms by name or index:

```gdscript
var face := card.get_layout() as CardViewportLayout
if face:
    face.set_shader_parameter(&"Foil", &"strength", 0.6)
    var foil := face.get_shader_material(&"Foil")
    create_tween().tween_property(foil, "shader_parameter/strength", 1.0, 0.3)
```

Materials are isolated per card at runtime. For static faces, turn off **Live Source**;
call `request_render()` after changing child visuals. Premultiplied shaders avoid
alpha-conversion passes. See [CardViewportLayout](API.md#cardviewportlayout)
for alpha conventions, caching, and rendering costs.


## Card Layouts Panel

The **Card Layouts** panel manages your layouts in a movable editor dock. Use the dock tab menu to move it to either side, the bottom, or a floating window. Godot remembers its position. Reopen a closed panel from **Editor → Editor Docks → Card Layouts**.

The list and details sit side by side in wide docks and stack vertically in narrow docks. Drag the divider to resize them; search, tag filters, and scene shortcuts stay available in either layout.

### Features

- **View All Layouts** - See every layout in your project at a glance
- **Search & Filter** - Find layouts by name or filter by tags
- **Create New Layouts** - Click **New**, choose a built-in or custom layout type, and set its unique ID and optional tags
- **Edit Layout Properties** - Select a layout to edit its ID and tags in the details panel
- **Enable/Disable Layouts** - Toggle the checkbox to control which layouts are loaded at runtime
- **Delete Layouts** - Remove layouts you no longer need (deletes the scene file)
- **Open Scene** - Click the open icon to jump directly to the layout scene

### How It Works

The panel reads layout metadata from saved scene files and caches the results without instantiating the scenes.

Layouts are identified by metadata on the root node:

- `metadata/is_layout = true`
- `metadata/layout_id = "your_unique_id"`
- `metadata/tags = ["optional", "tags"]`

When you create or modify layouts through the panel, it automatically:

1. Updates the scene file metadata
2. Regenerates the `LayoutID` constants file for autocomplete

---

## Export layouts

Keep the plugin enabled and use **Export all resources**. The export plugin includes the layout-cache JSON. For selected-resource exports, explicitly include every layout scene and card resource used at runtime.

Commit `addons/simple_cards/editor/layout_cache.json`: it stores enabled/disabled choices as well as discovered layouts. Do not edit the generated `layout_ids.gd` by hand. See [Architecture](ARCHITECTURE.md) for cache ownership and validation.
