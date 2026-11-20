# API Reference

[Documentation](../README.md#documentation) · [Getting started](GETTING_STARTED.md)

> **Experimental:** The multiplayer API is available for testing, but its class names, command payloads, visibility rules, and helper methods may change before it is considered stable.

### <img src="assets/icon_card.png"> Card

A draggable button control that represents a single card.

#### Properties

| Property | Type | Description |
| --- | --- | --- |
| `card_data` | `CardResource` | The resource containing card data |
| `undraggable` | `bool` | If `true`, disables dragging (click still works) |
| `network_id` | `StringName` | **Experimental multiplayer.** Stable ID used by `CardNetworkManager`; scene cards use deterministic path IDs and runtime cards use opaque session IDs |
| `network_owner_peer_id` | `int` | **Experimental multiplayer.** Peer allowed to command this card in network mode. `0` means no card-specific owner |
| `holding` | `bool` | `true` when card is being dragged |
| `focused` | `bool` | `true` when card has focus |
| `hovered` | `bool` | `true` when card is hovered |
| `is_front_face` | `bool` | `true` shows front layout, `false` shows back |
| `front_layout_name` | `StringName` | ID of the front layout |
| `back_layout_name` | `StringName` | ID of the back layout |
| `current_layout_name` | `StringName` | Resolved layout ID currently displayed after fallback rules are applied |
| `position_offset` | `Vector2` | Custom offset used by CardHand |
| `rotation_offset` | `float` | Custom rotation offset used by CardHand |
| `drag_coef` | `float` | Coefficient used for the drag function |
| `max_card_rotation_deg` | `float` | Max angle the card will rotate while being dragged |
| `drag_threshold` | `float` | Custom distance in px for the drag action to trigger |

#### Signals

| Signal | Parameters | Description |
| --- | --- | --- |
| `card_clicked` | `card: Card` | Emitted when card is clicked (not dragged) |
| `card_hovered` | - | Emitted when mouse enters card area |
| `card_unhovered` | - | Emitted when mouse exits card area |
| `drag_started` | `card: Card` | Emitted when drag threshold exceeded |
| `drag_ended` | `card: Card` | Emitted when drag completes |
| `card_flipped` | `is_front_face: bool` | Emitted when flip() is called |
| `card_focused` | - | Emitted when card gains focus |
| `card_unfocused` | - | Emitted when card loses focus |
| `layout_changed` | `layout_name: StringName` | Emitted when layout switches |
| `card_data_changed` | `new_data: CardResource` | Emitted when card_data is set |
| `move_completed` | `card: Card` | Emitted when `move_to()` finishes |

#### Methods

```gdscript
# Move this card to a CardContainer (hand, pile, or slot)
# Handles reparenting, registration, and animation in one call.
func move_to(target: CardContainer, config: Card.MoveConfig = null) -> void

# Flip the card between front and back
func flip() -> void

# Change layouts
func set_layout(new_layout_name: String, is_front: bool = true) -> void

# Get current used layout
func get_layout() -> CardLayout

# Refresh the current layout display
func refresh_layout() -> void

# Override this peer's displayed face without changing authoritative is_front_face.
# -1 = real face, 0 = back, 1 = front.
func set_local_face_override(face_override: int = -1) -> void

# Experimental multiplayer state helpers
func set_network_id(id: StringName) -> void
func get_network_state(for_peer_id: int = 0) -> Dictionary
func apply_network_state(state: Dictionary, config: Card.MoveConfig = null) -> void

# Animated transforms
func tween_scale(desired_scale: Vector2 = Vector2.ONE, duration: float = 0.2) -> void
func tween_rotation(desired_rotation: float = 0, duration: float = 0.2) -> void
func tween_position(desired_position: Vector2, duration: float = 0.3, global: bool = false) -> void

# Stop all animations
func kill_all_tweens() -> void
```

#### Virtual Methods

```gdscript
#Triggers at the end of the _ready() function of the card. Override if needed
func _card_ready() -> void
  
```


#### Example

```gdscript
var card = Card.new(my_resource)

# Move a card to a hand (animated)
card.move_to(hand)

# Move instantly (setup/dealing)
card.move_to(pile, Card.MoveConfig.new(0))

# Using MoveConfig for more control
var config = Card.MoveConfig.new()
config.duration = 0.5
config.index = 0
card.move_to(hand, config)

# Custom movement (e.g. arc, bezier)
var arc_config = Card.MoveConfig.new()
arc_config.position_callable = func(card: Card, target_pos: Vector2, dur: float):
    var tween = card.create_tween()
    var mid = card.position.lerp(target_pos, 0.5) + Vector2(0, -100)
    tween.tween_method(func(t):
        var a = card.position.lerp(mid, t)
        var b = mid.lerp(target_pos, t)
        card.position = a.lerp(b, t)
    , 0.0, 1.0, dur)
    tween.finished.connect(func(): card.move_completed.emit(card))
card.move_to(hand, arc_config)

# Listen for clicks
card.card_clicked.connect(func(c): print("Clicked: ", c.card_data))

# Flip the card
card.flip()

# Disable dragging but allow clicking
card.undraggable = true

# To disable clicking, use the inherited BaseButton disabled property
card.disabled = true
```

---

### Card.MoveConfig

Inner class of `Card`. Bundles movement parameters into a reusable configuration object for `move_to()` and bulk operations.

#### Properties

| Property | Type | Default | Description |
| --- | --- | --- | --- |
| `duration` | `float` | `-1` | Tween duration. `-1` uses target container's default. `0` snaps instantly. |
| `index` | `int` | `-1` | Insertion index. `-1` appends to end. |
| `stagger` | `float` | `0.0` | Delay between cards in bulk operations. |
| `batch` | `bool` | `false` | Defer layout computation until all cards are placed. |
| `face` | `Card.MoveFace` | `KEEP` | Keep the current face, or set `FRONT` or `BACK` on entry. |
| `position_callable` | `Callable` | empty | Custom movement function. Signature: `(card: Card, target_pos: Vector2, duration: float) -> void`. When set, responsible for emitting `move_completed`. |

The target checks acceptance against the card's current state. For an accepted card, the requested face is set before layout and `card_added`. `Card.flip()` independently toggles the current face.

#### Constructor

```gdscript
Card.MoveConfig.new(duration: float = -1, index: int = -1, stagger: float = 0.0, batch: bool = false)
```

---

### <img src="assets/icon_card_resource.png"> CardResource

Abstract base class for storing card data. **Extend this class** to add your own properties. `CardResource` is `@tool` so the layout name enum dropdown works in the inspector.

#### Properties

| Property | Type | Description |
| --- | --- | --- |
| `front_layout_name` | `StringName` | Override the default front layout for this card (shown as enum dropdown) |
| `back_layout_name` | `StringName` | Override the default back layout for this card (shown as enum dropdown) |
| `network_resource_id` | `StringName` | **Experimental multiplayer.** Stable resource ID for multiplayer serialization. If empty, `resource_path` is used |

#### Network Methods

```gdscript
# Returns network_resource_id if set, otherwise resource_path.
func get_network_resource_id() -> StringName

# Serializes Variant-safe exported primitive data.
# Object, Resource, RID, Callable, Signal, and unsafe nested values are skipped.
func to_network_data(for_peer_id: int = 0) -> Dictionary

# Applies data produced by to_network_data().
func apply_network_data(data: Dictionary) -> void
```

#### Example

```gdscript
@tool  # Required for layout name enum dropdown in inspector
class_name PlayingCardResource extends CardResource

enum Suit { HEARTS, DIAMONDS, CLUBS, SPADES }

@export var suit: Suit
@export var value: int  # 1-13
@export var face_image: Texture2D
```

> **Note:** `@tool` is not inherited in GDScript. Subclasses need their own `@tool` annotation for the layout name enum to appear in the inspector. This is safe for pure data resources.

---

### <img src="assets/icon_card_layout.png"> CardLayout

Base class for card visuals. A `@tool` `Container` that renders ordinary child Controls directly. Its direct child Controls fill the face; use nested containers or a child Control for custom arrangements.

#### Properties

| Property | Type | Description |
| --- | --- | --- |
| `card_size` | `Vector2i` | Card size in pixels. Sizes the layout and notifies the parent Card reactively. Zero initializes from the scene size, falling back to 80 × 112 |
| `card_resource` | `CardResource` | Reference to the card's data |
| `card_instance` | `Card` | Reference to the parent Card node |
| `focus_in_animation` | `CardAnimationResource` | Animation to play when card gains focus |
| `focus_out_animation` | `CardAnimationResource` | Animation to play when card loses focus |
| `flip_in_animation` | `CardAnimationResource` | Animation to play when layout is added |
| `flip_out_animation` | `CardAnimationResource` | Animation to play when layout is removed |

#### Signals

| Signal | Description |
| --- | --- |
| `card_size_changed` | Emitted when `card_size` changes. Connected by Card to reactively update its size |
| `layout_ready` | Emitted from `_layout_ready()` after the layout finishes its own `_ready()`-time initialization |
| `layout_initialized` | Emitted when layout is initialized |
| `setup_completed` | Emitted at the end of `setup()` after the card/resource references and initial display are applied |
| `display_updated` | Emitted after display is updated |
| `flip_in_started` | Emitted when flip in animation starts |
| `flip_in_completed` | Emitted when flip in animation completes |
| `flip_out_started` | Emitted when flip out animation starts |
| `flip_out_completed` | Emitted when flip out animation completes |
| `focus_in_started` | Emitted when focus in animation starts |
| `focus_in_completed` | Emitted when focus in animation completes |
| `focus_out_started` | Emitted when focus out animation starts |
| `focus_out_completed` | Emitted when focus out animation completes |

#### Virtual Methods (Override These)

```gdscript
# Called when resource changes - update your visuals here
func _update_display() -> void

# Called when layout is added to card
# Uses flip_in_animation if set, otherwise override for custom behavior
func _flip_in() -> void

# Called when layout is removed
# Uses flip_out_animation if set, otherwise override for custom behavior
func _flip_out() -> void

# Called when card gains focus
# Uses focus_in_animation if set, otherwise override for custom behavior
func _focus_in() -> void

# Called when card loses focus
# Uses focus_out_animation if set, otherwise override for custom behavior
func _focus_out() -> void

# Called at the end of CardLayout._ready()
# Override this instead of _ready() for layout-specific setup
func _layout_ready() -> void

# Starter scene for this type in the New Layout dialog (called before _ready)
func get_layout_template() -> PackedScene
```

**IMPORTANT!!** Overriding any of the flip/focus/update functions will also will override the signals emission. In this case you will need to implement the stared and completed signals yourself.

`CardLayout` already uses `_ready()` internally to initialize `card_size`. If you need custom ready-time logic in a layout script, override `_layout_ready()` instead of `_ready()`.
Use `setup_completed` if you need to react after `setup(card, resource)` has finished.

```gdscript
# Override example
func _flip_in() -> void:
	flip_in_started.emit()
	# Add custom code here...
	flip_in_completed.emit()
	
```


#### Creating a Layout

1. Open the **Card Layouts** panel at the bottom of the editor
2. Click **New**
3. Enter a unique **Layout ID** (e.g., `my_card_front`)
4. Optionally add tags for organization
5. Choose a save location and click **Create**
6. Customize the visuals in the opened scene

#### Example Layout Script

```gdscript
@tool  # Optional: enables live data preview in the editor
extends CardLayout

@onready var title: Label = %TitleLabel
@onready var image: TextureRect = %CardImage
@onready var stats: Label = %StatsLabel

func _update_display() -> void:
    var data = card_resource as MyCardResource
    if not data:
        return
    
    title.text = data.card_name
    image.texture = data.card_image
    stats.text = "ATK: %d  DEF: %d" % [data.attack, data.defense]

func _layout_ready() -> void:
    # Safe place for layout-specific ready logic
    pass

# Option 1: Use CardAnimationResource (set in inspector)
# Just assign a ScaleCardAnimation or FadeCardAnimation resource to
# focus_in_animation, focus_out_animation, etc. in the inspector

# Option 2: Override methods for custom animations
func _flip_in() -> void:
    # Custom fade in animation
    modulate.a = 0
    var tween = create_tween()
    tween.tween_property(self, "modulate:a", 1.0, 0.2)

func _focus_in() -> void:
    # Custom hover effect (only if focus_in_animation is not set)
    if not focus_in_animation:
        card_instance.tween_scale(Vector2(1.1, 1.1))
    else:
        # Call the animation resource
        super._focus_in()
```

> **Tip:** Without `@tool`, layouts still render their baked-in scene visuals (panels, borders, default textures) in the editor — you just won't see data-driven content (suit, value, etc.) until runtime. Add `@tool` to opt into full live preview.

**Notes**:

- Set `card_size` to change the face dimensions at runtime. The Card and its container update automatically. A zero size initializes from the scene size.
- Assign materials to individual visual Controls, or use the viewport layout example for shaders that need the whole face.

---

### CardViewportLayout

The [viewport layout example](../examples/cards/viewport_layout) composes Controls inside a child named `SubViewport`, then applies `shader_stack`
from top to bottom. Each entry is a `ShaderMaterial` receiving the previous result
as `TEXTURE`. Empty entries and non-canvas shaders are skipped. The root remains a
`Container`; card sizing, interaction, resource setup, and animations use the same
APIs as `CardLayout`.

Expand each material's **Shader Parameters** in the Inspector to configure it.
Set its **Resource Name** to a unique name for script access. At runtime, the
layout copies materials per card, while sharing shader code and texture resources.
Use the accessors below to change live instances; `shader_stack` holds the source
materials. Reassign the array after adding, removing, or reordering entries.

| Property | Behavior |
| --- | --- |
| `shader_stack: Array[ShaderMaterial]` | Ordered effect materials. An empty stack displays the composed face. |
| `shader_alpha_mode` | `ShaderAlphaMode.STRAIGHT` (default) or `PREMULTIPLIED`, for the entire stack. |
| `effect_padding: int = 0` | Transparent logical pixels around the face for outlines/displacement. Does not enlarge card layout or hit bounds. |
| `render_scale: float = 1.0` | Capture resolution multiplier, from 0.25 to 2.0. Lower values reduce texture area and detail. |
| `live_source: bool = true` | Refresh the face capture while used. Disable for static child visuals. |
| `live_effects: bool = true` | Refresh intermediate shader captures while used. Disable when intermediate effects are static. |

All effect selectors below accept an array index or a unique Resource Name
(`String` or `StringName`). Missing or ambiguous names return null/false; indices
include empty and disabled entries.

| Method | Result |
| --- | --- |
| `get_shader_material(effect) -> ShaderMaterial` | Live material, suitable for `tween_property(material, "shader_parameter/strength", ...)`. |
| `get_shader(effect) -> Shader` | Shader resource assigned to that material. Shader code is shared. |
| `get_shader_parameter(effect, parameter) -> Variant` | Current uniform value. |
| `get_shader_parameters(effect) -> Dictionary[StringName, Variant]` | Exposed uniform names and current values, including shader defaults. |
| `set_shader_parameter(effect, parameter, value) -> bool` | Changes a known uniform and refreshes only that effect's output and downstream captures. Source/upstream captures stay cached; targets are retained. |
| `set_shader_enabled(effect, enabled) -> bool` | Bypasses/restores an effect, releasing/rebuilding its capture stages and retaining its parameters. |
| `request_render()` | Refreshes face and intermediate captures once when caching is enabled. |
| `request_shader_render(effect) -> bool` | Refreshes only the selected effect's output and downstream captures after a direct material edit. Does not recapture source content. |
| `get_source_texture() -> Texture2D` | Padded, unshaded composed face texture. |
| `get_rendered_rect() -> Rect2` | Local drawing bounds including padding. |

**Alpha and shader coordinates**

`STRAIGHT` supports ordinary `canvas_item` texture-processing shaders using
`blend_mix`. The layout converts premultiplied viewport pixels to straight RGB
before each shader, preventing repeated darkening of translucent edges.
`PREMULTIPLIED` skips those conversions: every shader must consume and preserve
premultiplied RGB and use `render_mode blend_premul_alpha`. Alpha changes must
also adjust RGB. Mixing these conventions, additive blending, and `blend_disabled`
outputs are outside this stack's supported alpha contract.

UVs cover the padded image; `TEXTURE_PIXEL_SIZE` describes the scaled capture.
Shader authors must account for padding when positioning effects against the
original face. Geometry expansion in intermediate passes is clipped to the capture
bounds; increase padding when needed. The final shader can expand its drawing
geometry without another capture. Screen-reading shaders see their intermediate
viewport, or the game's canvas for the final shader. They are not interchangeable
with texture-processing shaders. Shaders should apply vertex tint/modulation as
appropriate for their alpha convention.

**Cost and caching**

The last effect draws directly on an internal TextureRect in the main canvas.
There is no extra capture of the final shaded result. For N active effects,
`PREMULTIPLIED` uses N capture targets; `STRAIGHT` uses 2N. An empty stack uses
one source target. Disabled effects allocate no passes. Parameter edits retain
existing targets; stack, shader, padding, and resolution changes rebuild them.
Hidden layouts disable all captures. Live captures use `UPDATE_WHEN_VISIBLE`.

For a static face with an animated final shader, disable **Live Source**; with
one premultiplied effect this leaves one cached face target and a canvas draw.
Disable **Live Effects** only when intermediate shaders are static. The final
shader still runs in the main canvas, including its `TIME` uniform and vertex
stage. Lower `render_scale` reduces capture area quadratically, subject to pixel
rounding. Combining effects into a single shader further reduces captures; the
layout does not merge arbitrary shader source automatically.

`setup()` and `display_updated` request fresh captures. When changing child
Controls yourself, call `request_render()` or emit `display_updated`. Direct
material edits/tweens need `request_shader_render(effect)` while **Live Effects**
is off; `set_shader_parameter()` does this automatically. A uniform change on
the final canvas shader needs no capture update. Parameter changes never refresh
the source capture, so hover animation can run over cached face artwork.

`get_layout_template()` returns the viewport starter scene. Custom named subclasses can override this method to supply a scene containing their required nodes and materials. Registered, concrete descendants of `CardLayout` appear in **Card Layouts → New**; constructors must have no required arguments. Use `@tool` for live editor previews. Templates must have a `CardLayout` root, and the selected type's script is attached to the newly saved scene.

### <img src="assets/icon_card_animation.png"> CardAnimationResource

Abstract base class for creating reusable card animations. Assign these to CardLayout properties or to `CardContainer.idle_animation` for plug-and-play animations.

#### Properties

| Property | Type | Default | Description |
| --- | --- | --- | --- |
| `looping` | `bool` | `false` | If `true`, the animation loops until `stop_animation()` is called. Required for idle animations |

#### Methods

```gdscript
# Override this method to define animation behavior
func play_animation(layout: CardLayout) -> void:
    pass

# Override to stop a looping animation. Called by the container when needed (e.g. drag start, clear)
func stop_animation(layout: CardLayout) -> void:
    pass
```

#### Built-In Animations

##### BobCardAnimation

A looping idle animation that makes cards bob up and down. Moves the `CardLayout` relative to its resting position without changing its size. Stopping or reparenting restores that resting position, so bobbing does not leave an offset in the next container. Phase variance creates a wave effect across the hand.

- `amplitude: float` - Max vertical offset in pixels (default: 5.0)
- `frequency: float` - Bobs per second in Hz (default: 1.5)
- `phase_variance: float` - Per-card phase spread; `TAU / N` = full wave across N cards (default: `TAU / 7.0`)

##### ScaleCardAnimation

- `scale_value: Vector2` - Target scale (default: Vector2.ONE)
- `custom_z_index: int` - Z-index to set during animation (default: 0)
- `duration: float` - Animation duration in seconds (default: 0.2)

##### FadeCardAnimation

- `fade_type: Fade` - Either `Fade.IN` or `Fade.OUT`
- `fade_duration: float` - Animation duration in seconds (default: 0.5)

---

### <img src="assets/icon_card_container.png"> CardContainer

Base class for all card containers (`CardHand`, `CardPile`, `CardSlot`). Extends `Panel`. Manages the internal card array, layout computation via `ContainerShape`, and the registration interface used by `Card.move_to()`.

#### Properties

| Property | Type | Description |
| --- | --- | --- |
| `shape` | `ContainerShape` | Layout shape. If `null`, cards stack at the origin |
| `max_cards` | `int` | Maximum cards allowed (`-1` for unlimited) |
| `card_move_duration` | `float` | Default tween duration for cards settling into position |
| `cards_focusable` | `bool` | If `false`, all cards in this container have keyboard/controller focus disabled. Default `true` |
| `idle_animation` | `CardAnimationResource` | Looping animation played on all cards while in this container (e.g. bobbing). Stopped per-card during drag |
| `network_id` | `StringName` | **Experimental multiplayer.** Stable ID used by `CardNetworkManager`; empty IDs are assigned from the scene path |
| `network_owner_peer_id` | `int` | **Experimental multiplayer.** Peer allowed to command this container in network mode. `0` means shared/public |
| `network_visibility_policy` | `int` | **Experimental multiplayer.** Visibility policy: `PUBLIC`, `OWNER_ONLY`, `FACE_UP_PUBLIC`, or `HIDDEN` |
| `allow_remote_commands` | `bool` | **Experimental multiplayer.** If `false`, non-server peers cannot command this container. Defaults to `false`; opt in deliberately |
| `cards` | `Array[Card]` | Internal card array |

#### Editor Preview Properties

These properties are editor-only. They show layout-card previews and bounds to help tune `ContainerShape` settings and detect overflow. They do not create runtime cards or affect gameplay. Custom shape scripts and custom container subclasses must use `@tool` for their editor preview code to run; non-tool custom shapes fall back to a simple stacked preview.

| Property | Type | Description |
| --- | --- | --- |
| `preview_enabled` | `bool` | Editor-only shape preview group toggle |
| `preview_layout_name` | `StringName` | Layout ID used to determine preview card size and visuals |
| `preview_card_count` | `int` | Editor preview count; `0` auto-uses `max_cards` or the default preview count |
| `preview_draw_container_bounds` | `bool` | Draws the panel/container rect in the editor preview |
| `preview_draw_shape_bounds` | `bool` | Draws computed shape bounds in the editor preview |

#### Signals

| Signal | Parameters | Description |
| --- | --- | --- |
| `card_added` | `card: Card, index: int` | Emitted when a card is added |
| `card_removed` | `card: Card, index: int` | Emitted when a card is removed |
| `container_empty` | - | Emitted when the last card is removed |
| `container_full` | - | Emitted when `max_cards` is reached |

#### Methods

```gdscript
# Queries
func get_card_count() -> int
func is_empty() -> bool
func is_full() -> bool
func has_card(card: Card) -> bool
func get_card_at(index: int) -> Card       # Negative indices count from end
func get_cards() -> Array[Card]
func get_card_index(card: Card) -> int
func get_remaining_space() -> int           # -1 if unlimited

# Acceptance (called by Card.move_to)
func can_accept_card(card: Card) -> bool

# Layout
func get_card_target_position(card: Card) -> Vector2
func get_card_target_rotation(card: Card) -> float
func arrange(duration: float = -1) -> void

# Bulk operations — batch defers layout to one arrange() call at the end (auto-enabled when duration = 0)
func deal_to(target: CardContainer, count: int, config: Card.MoveConfig = null) -> int
func move_cards_to(card_array: Array[Card], target: CardContainer, config: Card.MoveConfig = null) -> int
func move_all_to(target: CardContainer, config: Card.MoveConfig = null) -> int
func sort_cards(compare_func: Callable) -> void

# Experimental multiplayer order helpers
func get_network_card_order() -> PackedStringArray
func apply_network_card_order(card_ids: PackedStringArray, duration: float = 0.0) -> void

# Clear
func clear_and_free() -> void       # Frees all cards
```

In experimental server-authoritative network mode, await bulk methods to receive the accepted moved-card count. Rejected or timed-out requests return `0`.

#### Virtual Methods

```gdscript
# Override for subclass-specific setup (called at end of _ready)
func _container_ready() -> void

# Called when a card is added/removed
func _handle_card_added(card: Card, index: int) -> void
func _handle_card_removed(card: Card, index: int) -> void

## Called if container becomes empty/full
func _handle_container_empty() -> void
func _handle_container_full() -> void

# Override to constrain max_cards (called by the setter)
# CardSlot overrides this to always return 1
func _clamp_max_cards(value: int) -> int

# Override to apply/restore container-specific state
func _apply_card_state(card: Card) -> void
func _restore_card_state(card: Card) -> void

# Override to add custom acceptance rules
func _check_conditions(card: Card) -> bool

# Override for custom signal connections
func _connect_card_signals(card: Card) -> void
func _disconnect_card_signals(card: Card) -> void
```

#### Example

```gdscript
@onready var hand: CardHand = $CardHand
@onready var pile: CardPile = $DrawPile

func deal():
    var config = Card.MoveConfig.new(0.3, -1, 0.1)
    config.face = Card.MoveFace.FRONT
    await pile.deal_to(hand, 5, config)

func discard(card: Card):
    # Move a single card
    card.move_to(pile)

func discard_selected(selected: Array[Card]):
    # Move multiple cards
    hand.move_cards_to(selected, pile)

func reshuffle():
    # Instant bulk move + shuffle
    var config = Card.MoveConfig.new(0)
    config.face = Card.MoveFace.BACK
    await discard.move_all_to(pile, config)
    pile.shuffle()
```

---

### <img src="assets/icon_card_hand_shape.png"> ContainerShape

Abstract resource class that defines how cards are arranged in a `CardContainer`. Subclasses only need to implement `_compute_raw_cards()` and return card center positions in the container's local coordinate space.

Shapes only compute positions — they do not move or tween cards. The container's `arrange()` method handles animation. `ContainerShape` preserves the positions returned by the shape, so custom offsets remain meaningful.

#### Inner Classes

```gdscript
# Holds the computed positions and rotations for a set of cards.
class LayoutResult:
    var positions: Array[Vector2]
    var rotations: Array[float]
```

#### Methods

```gdscript
# Computes final card positions and rotations (does NOT move cards)
func compute_layout(cards: Array[Card]) -> LayoutResult

# Returns the layout footprint used for minimum size and editor preview bounds.
# Override when the logical shape region is larger than the current cards.
func get_layout_bounds(cards: Array[Card], result: LayoutResult) -> Rect2

# Returns the index of the focus neighbor for [index] in [direction]
# ("left", "right", "up", "down"), or -1 if there is no neighbor.
# Default implementation: 1D sequence — left = previous, right = next.
# Override for 2D or rotated layouts.
func get_focus_neighbor(index: int, direction: String, card_count: int) -> int
```

#### Creating Custom Shapes

Override `_compute_raw_cards()` to return a `LayoutResult` with card center positions and rotations. The base class preserves the returned positions. Shapes that want top-left placement should return centers offset by each card's `pivot_offset`; shapes that want centered layouts can return positions around `Vector2.ZERO`.

Optionally override `get_layout_bounds()` when the shape has a logical footprint larger than the currently occupied cards. `LineShape` uses this to report the full `max_width` region so `BEGIN`, `CENTER`, and `END` alignment share the same bounds.

Optionally override `get_focus_neighbor()` if your shape is 2D or has a non-default orientation, so controller/keyboard navigation matches the visible layout.

If your shape should fit its generated content to the container origin, call `_get_bounds_offset(cards, positions, rotations)` and add the returned offset to each position before returning.

```gdscript
class_name MyCustomShape extends ContainerShape

func _compute_raw_cards(cards: Array[Card]) -> LayoutResult:
    var positions: Array[Vector2] = []
    var rotations: Array[float] = []
    
    for i in cards.size():
        positions.append(Vector2(i * 100.0, 0.0))
        rotations.append(0.0)
    
    return LayoutResult.new(positions, rotations)
```

#### Built-in Shapes

**LineShape**

```gdscript
var line = LineShape.new()
line.line_rotation = 0.0          # Rotation of the line in degrees
line.max_width = 600.0            # Maximum spread width
line.card_spacing = 50.0          # Space between cards
line.alignment = Alignment.CENTER # BEGIN, CENTER, or END alignment
line.card_rotation_angle = 0.0    # Rotation of individual cards in degrees
```

Focus navigation follows `line_rotation`: a horizontal line uses left/right, a vertical line (90°) uses up/down.

**ArcShape**

```gdscript
var arc = ArcShape.new()
arc.arc_radius = 400.0        # Circle radius
arc.arc_angle = 60.0          # Total arc angle (degrees)
arc.arc_orientation = 270.0   # Where the arc points (270 = up)
arc.card_spacing = 50.0       # Space between cards
```

Focus navigation follows the tangent at `arc_orientation`: a bottom arc (270°) uses left/right, a side arc (0° or 180°) uses up/down.

**GridShape**

```gdscript
var grid = GridShape.new()
grid.num_of_cols = 3          # Number of columns
grid.num_of_rows = 3          # Number of rows
grid.col_offset = 120.0       # Horizontal spacing
grid.row_offset = 150.0       # Vertical spacing
grid.arrange_by_rows = true   # Fill rows first (true) or columns first (false)
```

Focus navigation is 2D — all four directions move within the grid, respecting `arrange_by_rows`.

**StackShape**

Places all cards at the same position by default. Enable the **Randomization** group in the Inspector for a naturally uneven draw/discard pile.

```gdscript
var stack = StackShape.new()
stack.randomization_enabled = true
stack.max_position_offset = Vector2(3, 3) # Up to ±3 pixels on each axis
stack.max_rotation_degrees = 3.0         # Up to ±3 degrees
stack.random_seed = 0                   # Change to choose another pattern
```

Variation remains stable for each card instance when the stack rearranges, gains/loses cards, or changes order. New card instances receive new variation. Inspector changes update the stack immediately; disabling the group restores exact alignment.

`StackShape` leaves directional focus navigation to Godot. Use the container's `cards_focusable` setting to control whether cards can receive keyboard or controller focus.

Features:

- Auto-expansion to fit all cards
- Auto-centering for incomplete last row/column
- Configurable row-first or column-first arrangement
- Built-in shapes fit their default content to the container origin
- Custom shape-defined positions are preserved unless the shape explicitly applies its own bounds offset

---

### <img src="assets/icon_card_hand.png"> CardHand

A card container that arranges cards in a visual hand layout. Adds drag-based reordering, focus chain management, and z-index stacking on top of `CardContainer`.

#### Properties

| Property | Type | Description |
| --- | --- | --- |
| `enable_reordering` | `bool` | Allow drag-reordering within the hand |
|`enable_pile_drag`| `bool` | Allow dragging of multiple cards |

*Inherits `shape`, `max_cards`, `card_move_duration`, `cards` from `CardContainer`.*

#### Signals

| Signal | Parameters | Description |
| --- | --- | --- |
| `cards_reordered` | `new_order: Array[Card]` | Emitted after cards are reordered |
| `card_position_changed` | `card: Card, old_index: int, new_index: int` | Emitted when a card changes position in hand |

*Inherits `card_added`, `card_removed`, `container_empty`, `container_full` from `CardContainer`.*

#### Virtual Methods

```gdscript
# Override to handle card clicks (selection, play, etc.)
func _handle_clicked_card(card: Card) -> void

## Called after cards are reordered. Override to custom behavior.
func _handle_reordered_cards(cards: Array[Card]) -> void

## If [enable_pile_drag] is true will drag multiple cards

## Override this to customize the way cards are picked
func _get_drag_companions(card: Card) -> Array[Card]

## Override this to customize the arangement of dragged cards
func _get_companion_offsets(dragged_card: Card, companions: Array[Card]) -> Array[Vector2]

## Returns the held card plus all active followers.
func get_drag_stack() -> Array[Card]
```

*Inherits `_handle_card_added`, `_handle_card_removed`, `_apply_card_state`, `_restore_card_state`, `_check_conditions` from `CardContainer`.*

#### Example

```gdscript
@onready var hand: CardHand = $CardHand

func _ready():
    hand.shape = ArcShape.new(500, 45, 270, 60)
    hand.max_cards = 7

# Custom click handling
class_name MyHand extends CardHand

func _handle_clicked_card(card: Card) -> void:
    card.move_to(play_area)
```

---

### <img src="assets/icon_card_pile.png"> CardPile

A card container for invisible holders or visual piles. Extends `CardContainer`. Cards are disabled by default and can be hidden. The Balatro example enables its top card and uses that card's `card_clicked` signal for both draw and discard previews.

#### Properties

| Property | Type | Description |
| --- | --- | --- |
| `show_cards` | `bool` | If `true`, card nodes are visible in the pile |

*Inherits `shape`, `max_cards`, `card_move_duration`, `cards` from `CardContainer`.*

#### Signals

| Signal | Parameters | Description |
| --- | --- | --- |
| `pile_shuffled` | - | Emitted when the pile is shuffled |

*Inherits `card_added`, `card_removed`, `container_empty`, `container_full` from `CardContainer`.*

#### Methods

```gdscript
# Pile operations
func shuffle() -> void
func peek_top() -> Card
func peek_cards(count: int, index: int = 1) -> Array[Card]  # Positive index = from top, negative = from bottom
```

*Inherits all query, bulk, and clear methods from `CardContainer`.*

#### Virtual Methods

```gdscript
## Called after the pile is shuffled. Override for custom behavior.
func _handle_shuffled_pile() -> void
```



*Inherits `_handle_card_added`, `_handle_card_removed`, `_apply_card_state`, `_restore_card_state`, `_check_conditions` from `CardContainer`.*

#### Example

```gdscript
@onready var draw_pile: CardPile = $DrawPile
@onready var discard_pile: CardPile = $DiscardPile
@onready var hand: CardHand = $Hand

func deal():
    var config = Card.MoveConfig.new(0.3, -1, 0.1)
    config.face = Card.MoveFace.FRONT
    await draw_pile.deal_to(hand, 5, config)

func discard(card: Card):
    card.move_to(discard_pile)

func reshuffle():
    var config = Card.MoveConfig.new(0)
    config.face = Card.MoveFace.BACK
    await discard_pile.move_all_to(draw_pile, config)
    draw_pile.shuffle()
```

---

### <img src="assets/icon_card_slot.png"> CardSlot

A single-card container that detects when a held card is dropped on it. Extends `CardContainer` with `max_cards = 1`.

#### Signals

| Signal | Parameters | Description |
| --- | --- | --- |
| `card_entered` | `card: Card` | Card started hovering over slot |
| `card_exited` | `card: Card` | Card stopped hovering |
| `card_dropped_on` | `card: Card` | Card was dropped on slot |
| `card_abandoned` | `card: Card` | Card was removed via abandon (dropped on empty space) |
| `slot_lock_changed` | `is_locked: bool` | Slot lock state changed |
| `slot_hovered` | - | Emitted when mouse enters slot area |
| `slot_unhovered` | - | Emitted when mouse exits slot area |
| `slot_swapped` | `old_card: Card, new_card: Card` | Emitted when cards are swapped |
| `card_rejected` | `card: Card, reason: String` | Emitted when a card is rejected |

*Inherits `card_added`, `card_removed`, `container_empty`, `container_full` from `CardContainer`.*

#### Properties

| Property | Type | Default | Description |
| --- | --- | --- | --- |
| `slot_locked` | `bool` | `false` | Prevents cards from being placed or removed |
| `allow_swap` | `bool` | `true`  | When `false`, occupied slots reject incoming cards |
| `abandon_on_empty_space` | `bool` | `false` | Cards dropped on empty space are removed from slot |
| `abandon_reparent_target` | `Node` | `null`  | Where abandoned cards go (defaults to slot's parent) |

#### Methods

```gdscript
# Get the held card without removing it
func get_card() -> Card

# Swap cards with another slot (fails if either is locked or empty)
func swap_with(other_slot: CardSlot) -> bool

# Lock/unlock helpers
func lock() -> void
func unlock() -> void
func is_locked() -> bool
```

*Inherits all query, bulk, and clear methods from `CardContainer`. Use `card.move_to(slot)` to place cards and `slot.get_card().move_to(target)` to transfer them.*

#### Virtual Methods

```gdscript
# Override to handle clicks on the slotted card
func _on_card_clicked(card: Card) -> void
    
# Override to implement specific conditions on placing a card (checked after slot lock)
func _check_conditions(card: Card) -> bool

## Called after a card occupies the slot
func _handle_card_entered(card: Card) -> void

## Called after a card leaves the slot
func _handle_card_exited(card: Card) -> void

## Called after a card is dropped
func _handle_card_dropped_on(card: Card) -> void

## Called after the lock state changes
func _handle_slot_lock_changed(is_locked: bool) -> void

## Called after the mouse entered the slot
func _handle_slot_hovered() -> void

## Called after the mouse exited the mat
func _handle_slot_unhovered() -> void

## Called after the card is swapped
func _handle_slot_swapped(old_card: Card, new_card: Card) -> void

## Called if the card is rejected
func _handle_card_rejected(card: Card, reason: String) -> void

## Called if the card is abandoned
func _handle_card_abandoned(card: Card) -> void
```

**Swapping Cards Between Slots:** When dropping a card on an occupied slot, the cards automatically swap positions (unless `allow_swap` is `false`).

---

### <img src="assets/icon_card_mat.png"> CardMat

A panel that detects dropped cards.

#### Signals

| Signal | Parameters | Description |
| --- | --- | --- |
| `card_entered` | `card: Card` | Card started hovering over mat |
| `card_exited` | `card: Card` | Card stopped hovering |
| `card_dropped` | `card: Card` | Card was dropped on mat |
| `mat_hovered` | - | Emitted when mouse enters mat area |
| `mat_unhovered` | - | Emitted when mouse exits mat area |

#### Virtual Methods

```gdscript
# Override to handle action when card is dropped
func handle_dropped_card(card: Card) -> void

## Called after a card entered the mat
func _handle_card_entered(card: Card) -> void

## Called after a card exited the mat
func _handle_card_exited(card: Card) -> void

## Called after the mouse entered the mat
func _handle_mat_hovered() -> void

## Called after the mouse exited the mat 
func _handle_mat_unhovered() -> void
```

---


### <img src="assets/icon_card_deck.png"> CardDeck

A pure data resource that defines what cards make up a deck. CardDeck does **not** manage runtime state — use `CardPile` or `CardDeckManager` for that.

#### Properties

| Property | Type | Description |
| --- | --- | --- |
| `deck_name` | `StringName` | Optional name for the deck |
| `cards` | `Array[CardResource]` | The cards that make up this deck |

#### Methods

```gdscript
# Returns a duplicate of the card list (safe to mutate)
func get_cards() -> Array[CardResource]

# Returns the number of cards in the deck definition
func get_size() -> int

# Returns true if the deck definition has no cards
func is_empty() -> bool
```

---

### <img src="assets/icon_card_deck.png"> CardDeckManager

Manages a `CardDeck` by populating `CardPile` nodes with `Card` instances. The manager is intentionally minimal — it initializes piles from a deck definition and provides a hook for card creation. For game-specific logic (solitaire dealing, hand limits, turn structure), extend this class.

The manager does **not** own or create piles — you add `CardPile` nodes in the scene tree and assign them via exports or code.

#### Properties

| Property | Type | Description |
| --- | --- | --- |
| `deck` | `CardDeck` | The deck definition to use |
| `starting_pile` | `CardPile` | The pile to populate on setup (auto-created if null) |
| `starting_face` | `Card.MoveFace` | Face of newly created cards. Defaults to `BACK`. |
| `auto_setup` | `bool` | If `true`, calls `setup()` on ready |
| `shuffle_on_setup` | `bool` | If `true`, shuffles the starting pile after populating it |
| `network_spawn_cards` | `bool` | **Experimental multiplayer.** If `true`, server-created cards receive opaque network IDs when an active card network manager is enabled |

#### Signals

| Signal | Parameters | Description |
| --- | --- | --- |
| `deck_initialized` | - | Emitted after `setup()` completes |
| `card_created` | `card: Card, resource: CardResource` | Emitted when a card instance is created during setup |

#### Methods

```gdscript
# Populates the starting pile with Card instances from the deck definition.
# Override _create_card() to customize card instantiation.
func setup(source_deck: CardDeck = deck, target_pile: CardPile = starting_pile) -> void
```

#### Virtual Methods

```gdscript
# Override to customize card creation (e.g., connect signals, set properties, use a subclass)
func _create_card(card_resource: CardResource) -> Card
```

#### Example

```gdscript
@onready var deck_manager: CardDeckManager = $CardDeckManager
@onready var draw_pile: CardPile = $DrawPile
@onready var discard_pile: CardPile = $DiscardPile
@onready var hand: CardHand = $Hand

func _ready():
    deck_manager.starting_pile = draw_pile
    deck_manager.setup()
    draw_starting_hand()

func draw_starting_hand():
    var deal = Card.MoveConfig.new(0.3, -1, 0.1)
    deal.face = Card.MoveFace.FRONT
    await draw_pile.deal_to(hand, 5, deal)

func discard_card(card: Card):
    card.move_to(discard_pile)

func reshuffle():
    var config = Card.MoveConfig.new(0)
    config.face = Card.MoveFace.BACK
    await discard_pile.move_all_to(draw_pile, config)
    draw_pile.shuffle()
```

---

### CardNetworkManager (Experimental)

Experimental abstract base class for scene-local card network managers. Add a concrete subclass node, such as `CardServerAuthoritativeNetwork`, to a multiplayer scene. The node registers itself on `CardGlobal`; offline scenes without a network node keep local-only behavior.

Use [Multiplayer](MULTIPLAYER.md) for the built-in managers and [Custom Multiplayer](CUSTOM_MULTIPLAYER.md) when implementing your own `CardNetworkManager`.

#### Enums

```gdscript
enum PredictionMode { NONE, LOCAL_VISUAL_ONLY, OPTIMISTIC }
enum VisibilityPolicy { PUBLIC, OWNER_ONLY, FACE_UP_PUBLIC, HIDDEN }
```

#### Properties

| Property | Type | Default | Description |
| --- | --- | --- | --- |
| `enabled` | `bool` | `true` | Enables card networking for this scene node |
| `prediction_mode` | `PredictionMode` | `LOCAL_VISUAL_ONLY` | Client prediction behavior for requested moves |
| `default_move_duration` | `float` | `-1.0` | Default duration used when network commands do not include one |
| `command_timeout` | `float` | `10.0` | Seconds to wait for an authoritative command result |
| `state_revision` | `int` | `0` | Authoritative state revision |

#### Signals

| Signal | Parameters | Description |
| --- | --- | --- |
| `command_rejected` | `command: Dictionary, reason: String` | Emitted when the server rejects a command |
| `state_revision_applied` | `revision: int` | Emitted after a state revision is applied or broadcast |
| `snapshot_applied` | - | Emitted after a full snapshot or delta payload is applied locally |

#### Common Methods

```gdscript
func is_server_peer() -> bool
func is_applying_remote_state() -> bool

func register_container(container: CardContainer) -> void
func unregister_container(container: CardContainer) -> void
func register_card(card: Card) -> void
func unregister_card(card: Card) -> void
func register_resource(resource: CardResource) -> void

func get_card(card_id: StringName) -> Card
func get_container(container_id: StringName) -> CardContainer
func get_resource(resource_id: StringName) -> CardResource

func ensure_card_id(card: Card) -> StringName
func assign_card_id(card: Card) -> StringName
func ensure_container_id(container: CardContainer) -> StringName

func bump_revision_and_broadcast(animation_duration: float = 0.0) -> void
func broadcast_state(animation_duration: float = 0.0) -> void
func build_snapshot_for_peer(peer_id: int = 0, animation_duration: float = 0.0) -> Dictionary
func can_peer_see_card(card: Card, peer_id: int) -> bool
func resolve_resource_from_payload(payload: Dictionary) -> CardResource
```

Most methods on `CardNetworkManager` are abstract so custom networking implementations must provide the command routing, registries, snapshots, visibility checks, and RPC behavior they support.

#### RPC Entry Points

These are exposed for the networking layer and late-join snapshot requests:

```gdscript
@rpc("any_peer", "reliable")
func _request_card_command(command: Dictionary) -> void

@rpc("authority", "reliable")
func _apply_card_delta(delta: Dictionary) -> void

@rpc("authority", "reliable")
func _apply_full_snapshot(snapshot: Dictionary) -> void

@rpc("any_peer", "reliable")
func _request_full_snapshot() -> void
```

---

### CardServerAuthoritativeNetwork (Experimental)

Experimental multiplayer implementation. Extends `CardNetworkManager` and routes client card commands through the server.

Add it to the multiplayer scene as a node named `CardNetwork` and make it unique in owner so scripts can use:

```gdscript
@onready var card_network: CardServerAuthoritativeNetwork = %CardNetwork
```

This class owns the server-authoritative RPC surface, command validation, snapshot broadcast, rejection handling, and late-join snapshot requests.

| Property | Type | Default | Description |
| --- | --- | --- | --- |
| `allow_remote_card_data_updates` | `bool` | `false` | **Experimental multiplayer.** Allows clients to submit `SET_CARD_DATA`; enable only with game-specific validation |

---

### CardPeerToPeerNetwork (Experimental)

Experimental trusted peer-to-peer implementation. Extends `CardNetworkManager` and lets each peer apply local card actions, then broadcast peer-specific snapshots to the other peers.

Add it to a multiplayer scene as a node named `CardNetwork` and make it unique in owner so scripts can use:

```gdscript
@onready var card_network: CardPeerToPeerNetwork = %CardNetwork
```

Use this for trusted/local games where every peer is allowed to author its owned cards and containers. It is not cheat-resistant; use `CardServerAuthoritativeNetwork` when one peer must validate all actions.

The P2P manager still uses stable network IDs, ownership fields, visibility policies, resource-safe card data serialization, and animated snapshot application.

---

### CardGlobal

The runtime autoload providing shared state and utilities. Access it directly via
`CardGlobal`; its script has no `class_name` and is not an instantiable public type.

#### Properties

| Property | Type | Description |
| --- | --- | --- |
| `def_front_layout` | `StringName` | Default front layout ID |
| `def_back_layout` | `StringName` | Default back layout ID |
| `current_held_item` | `Card` | Currently dragged card |
| `card_index` | `int` | Auto-incrementing card counter |
| `current_net` | `CardNetworkManager` | **Experimental multiplayer.** Active scene-local card network manager, if one is registered |
|`rng`|`RandomNumberGenerator`|Responsible for random events of in the addon|

#### Signals

| Signal | Parameters | Description |
| --- | --- | --- |
| `holding_card`   | `card: Card` | Card started being dragged |
| `dropped_card`   | - | Card was released |
| `layouts_loaded` | - | Layouts have been loaded from cache |
| `layout_registered` | `layout_id: StringName` | Emitted when a layout is registered |
| `layout_unregistered` | `layout_id: StringName` | Emitted when a layout is unregistered |
| `layouts_refreshed` | - | Emitted when layouts are refreshed |

#### Methods

```gdscript
# Get cursor position
func get_cursor_position() -> Vector2
func get_local_cursor_position(node: Node) -> Vector2
# Return mouse global/local position. TOBE used on controller support

# Experimental scene-local card networking
func set_network_manager(net: CardNetworkManager) -> void
func clear_network_manager(net: CardNetworkManager) -> void
func get_network_manager() -> CardNetworkManager

# Layout management
func get_available_layouts() -> Array[StringName]
func has_layout(layout_id: StringName) -> bool
func get_layouts_by_tag(tag: String) -> Array[StringName]
func get_all_layout_tags() -> Array[String]
func get_layout_tags(layout_id: StringName) -> Array
func get_layout_path(layout_id: StringName = &"", fallback_id: StringName = &"") -> String
func resolve_layout_id(layout_id: StringName = &"", fallback_id: StringName = &"") -> StringName
func create_layout(layout_id: StringName = &"", fallback_id: StringName = &"") -> CardLayout
func refresh_layouts() -> void
```

#### Example

```gdscript
func _ready():
    # Set default layouts using LayoutID constants
    CardGlobal.def_front_layout = LayoutID.MY_CARD_FRONT
    CardGlobal.def_back_layout = LayoutID.CARD_BACK
    
    # Listen for drag events
    CardGlobal.holding_card.connect(_on_card_pickup)
    CardGlobal.dropped_card.connect(_on_card_drop)

func _on_card_pickup(card: Card):
    # Highlight valid drop zones
    for slot in get_tree().get_nodes_in_group("drop_zones"):
        slot.highlight()

func _on_card_drop():
    # Remove highlights
    for slot in get_tree().get_nodes_in_group("drop_zones"):
        slot.unhighlight()
```

---

### LayoutID

Auto-generated class containing constants for all enabled layout IDs. This file is regenerated whenever you modify layouts in the Card Layouts panel.

Layout IDs must be valid GDScript identifiers. The generated constants are normalized from those IDs, sorted for stable output, and should not be edited manually.

#### Usage

```gdscript
# Instead of error-prone strings:
card.front_layout_name = "my_card_front"  # Could have typos!

# Use type-safe constants with autocomplete:
card.front_layout_name = LayoutID.MY_CARD_FRONT  # Autocomplete and compile-time checking!

# Set default layouts
CardGlobal.def_front_layout = LayoutID.STANDARD_LAYOUT
CardGlobal.def_back_layout = LayoutID.STANDARD_BACK_LAYOUT

# Check if a layout exists
if LayoutID.is_valid(some_layout_id):
    card.set_layout(some_layout_id)

# Get all available layouts
var all_layouts = LayoutID.get_all()
```

#### Generated File Location

```
res://addons/simple_cards/layout_ids.gd
```

**Note:** This file is auto-generated. Do not edit it manually as your changes will be overwritten when layouts are modified.
