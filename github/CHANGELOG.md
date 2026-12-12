# Changelog

## Version 2.15

### Changes

- **Deck Setup**. `CardDeckManager.starting_face` sets the face of newly created cards and defaults to face down.
- **Pile Previews**. In the Balatro example, clicking the top card of the draw or discard pile opens its preview.
- **Solitaire Stock**. Click the top stock card to draw or the empty stock pile to recycle the waste.
- **Solitaire Undo**. Tableau cards reveal correctly when a layout update interrupts an undo animation.
- **Bulk Transfers**. Deals select their cards at the start. Staggered transfers settle each card as it arrives, so other moves can settle normally during the delay.
- **Movement**. `await card.move_to(target)` returns `true` on arrival and `false` on rejection or cancellation. Rearranging the container during a move preserves its wait and emits `move_completed` once at the updated destination.
- **Card Lifecycle**. Clickable bounds and pivots follow the active face as it grows, shrinks or changes after a transfer. Focus animations skip layouts that have left the scene.

### Breaking Changes

- **Custom Movement**. Return the animation's `Tween` from `Card.MoveConfig.position_callable` or `null` for an instant move. Remove manual `move_completed` emissions. The card now handles completion.
- **Multiplayer**. Replaced built-in network managers, automatic RPC routing and ownership settings with [CardTable snapshots](MULTIPLAYER.md). Card operations always run locally. Games supply named containers, visibility rules and local resource definitions. The renamed `macau.tscn` example handles its own ENet connection and host decisions.
- **Move Configuration**. `Card.MoveConfig.new()` accepts duration and insertion index. Pass stagger and batching to the bulk operation, for example `source.deal_to(target, count, config, 0.1)`.
- **Stack Drops**. `CardMat.card_dropped` now supplies the source container and the full dragged group. Drop handlers can use `source.move_group_to(group, target)` to accept or reject the full group. `CardHand` no longer moves followers after a lead-card transfer.
- **Viewport Layout**. `CardViewportLayout`, its starter scene, and the alpha conversion shader moved to `examples/cards/viewport_layout`. Copy that folder into projects that use viewport layouts and update references to the old resource paths. The editor discovers the class like any other `CardLayout` subclass.
- **Card Faces During Transfers**. Removed `CardPile.face_up`. Cards keep their current face when transferred to any container. Set `Card.MoveConfig.face` to `Card.MoveFace.FRONT` or `Card.MoveFace.BACK` when a deal or transfer should change the face.

## Version 2.14

### Changes

- **Direct Card Layouts** — `CardLayout` renders ordinary child Controls directly. `CardViewportLayout` composes a face into a texture for whole-card shader effects.
- **Shader Stacks** — `CardViewportLayout.shader_stack` applies ordered ShaderMaterials with per-card material instances, effect bypass, padding, and capture resolution control. The final effect draws directly in the canvas; premultiplied stacks skip alpha-conversion passes.
- **Shader Access And Capture Caching** — Access materials, shaders, and uniforms by index or Resource Name. `live_source` and `live_effects` control capture updates; uniform changes refresh only affected effect captures and their dependents. `request_shader_render()` refreshes cached effects after direct material edits.
- **Movable Card Layouts Dock** — The layout editor supports side, bottom, and floating placements, with responsive list/details arrangements for narrow and wide panels.
- **Custom Layout Templates** — New Layout discovers named `CardLayout` subclasses and uses their `get_layout_template()` starter scenes.
- **Layout Metadata Validation** — Layout discovery and editing use root-node metadata. Invalid IDs, duplicate IDs, generated-constant collisions, missing scenes, and invalid template roots are reported before updating the cache and generated constants.
- **StackShape Randomization** — Added per-axis position limits, rotation limits, and a seed. Variation stays stable per card during rearrangement; disabling randomization restores a straight stack.
- **Animation Cleanup** — Interrupted scale, fade, and bob animations finish pending waits during layout teardown. Idle restarts disconnect when cards leave containers, and overlapping focus animations avoid duplicate signal connections.
- **Bobbing Position Stability** — Bobbing restores the layout's resting position when reparented and animates its position without changing face sizing.
- **Card Interaction And Movement** — Pressed cards keep drag detection active after pointer exit. Instant arrangements cancel previous movement tweens instead of leaving them active.
- **Slot Swap Notifications** — Slot-to-slot swaps respect both slots' placement conditions and emit normal remove/add notifications.
- **Network Lifecycle Safety** — Server-authoritative requests resolve when peers disconnect or the manager is removed. Offline cleanup avoids querying an absent multiplayer peer.
- **Network Resource Isolation** — Network-applied card data is isolated per card, preserving resource IDs and source paths without mutating shared templates.
- **Editor Preview Lifecycle** — Card and container previews are restored on tree re-entry. Tool-mode slots no longer run runtime drop detection in the editor.
- **Autoload Registration** — Fresh addon installs resolve card dependencies correctly, and the autoload persists across editor shutdown. Disabling the plugin removes its own autoload.
- **Layout Cache Export** — The export plugin includes the layout-cache JSON, and unchanged generated layout IDs are no longer rewritten.

### Breaking Changes

- **Godot 4.7.2 Required** — The addon now requires Godot 4.7.2 or newer. Limited testing on 4.5.2 showed that core gameplay and shaders can run, but the editor plugin fails because `EditorDock`, `add_dock()`, and `remove_dock()` are unavailable, preventing automatic autoload registration. Newer Control corner transforms also render incorrectly. Disabling the plugin and registering `CardGlobal` manually allows basic runtime use, but 4.5 remains unsupported; multiplayer connections and exports were not tested.
- **Runtime Autoload Renamed** — `CG` is now `CardGlobal`. The separate `CardGlobal` script class and `get_instance()` lookup were removed; access the autoload directly.
- **Layout Scene Structure** — `CardLayout` uses a `Container` root with visual Controls as direct children. Texture-based faces use `CardViewportLayout` with their Controls inside a child `SubViewport`.

## Version 2.13

### Multiplayer (Experimental)

- **Built-In Multiplayer Layer** — Added scene-local card network nodes for opt-in, server-authoritative card synchronization. Existing APIs such as `Card.move_to()`, `CardContainer.deal_to()`, `move_cards_to()`, `CardPile.shuffle()`, `Card.flip()`, hand reorder, and slot drop/swap now route through the active `CardNetworkManager` when a multiplayer scene node is registered on `CG`.
- **Peer-To-Peer Multiplayer Manager** — Added `CardPeerToPeerNetwork`, a trusted peer-to-peer implementation of `CardNetworkManager`. Local owners apply card actions and broadcast peer-specific snapshots with animation durations.
- **Network Identity** — `Card` and `CardContainer` now expose `network_id` and `network_owner_peer_id`. `CardDeckManager.network_spawn_cards` assigns opaque server-side IDs to spawned cards so duplicate resources still produce distinct runtime cards.
- **Network Visibility Policies** — `CardContainer` now exposes `network_visibility_policy` and `allow_remote_commands`. Supported policies are `PUBLIC`, `OWNER_ONLY`, `FACE_UP_PUBLIC`, and `HIDDEN`, allowing private hands and hidden piles without serializing card resources to every peer.
- **CardResource Network Serialization** — `CardResource` now has `network_resource_id`, `get_network_resource_id()`, `to_network_data()`, and `apply_network_data()`. Default serialization sends only Variant-safe exported primitive data and skips `Object`, `Resource`, `RID`, `Callable`, `Signal`, and unsafe nested values.
- **Snapshot And Late Join Support** — `CardServerAuthoritativeNetwork` can build peer-specific snapshots, create missing client card nodes, apply container orders, and request full snapshots through `_request_full_snapshot.rpc_id(1)`.
- **Network Animation Durations** — Authoritative card state broadcasts now carry an animation duration so clients tween remote moves instead of snapping cards instantly.
- **Network Idle Animation Restart** — Network-applied card order changes now stop idle animations on source cards and restart idle animations after cards settle into the target container, keeping peer hand animations such as bobbing active after snapshots.
- **Local Face Override** — `Card.set_local_face_override()` allows one peer to display a card as front or back without changing authoritative `is_front_face`. This is useful for host-as-player views, spectator views, and private-hand presentation.
- **Multiplayer Documentation** — Added a consolidated `github/MULTIPLAYER.md` guide and a `github/CUSTOM_MULTIPLAYER.md` implementation guide, plus README/API coverage for the new scene-local multiplayer surface.
- **Macau Multiplayer Example** — Added `examples/multiplayer/p2p_macau.tscn`, a 2-6 player trusted peer-to-peer sample with host-coordinated Macau rules, private-hand UI masking, one visible local hand, on-demand background network containers, active draw chains, animated updates, and snapshot refresh.
- **Concealed Identity Rotation** — Hidden cards now use per-peer, per-snapshot wire IDs so revealed cards cannot be tracked through hidden piles or shuffles by canonical ID.
- **Authoritative Snapshot Reconciliation** — Applying a full-state payload now frees cards absent from the authoritative snapshot, preventing stale and duplicate client cards after resets.
- **Authoritative Command Results** — Routed bulk moves and slot swaps now return server-approved results when awaited, with command rejection and timeout handling.
- **Hardened Server Defaults And Sample Validation** — Containers deny remote commands and card-data mutation by default; the Macau sample keeps generic remote commands disabled and validates game actions through host-coordinated RPCs.

### General

- **Shape Offsets Preserved** — `ContainerShape.compute_layout()` no longer normalizes every shape to the content bounding box. Shape-defined positions are preserved, so custom offsets and built-in options like `LineShape.alignment` work correctly.
- **Explicit Built-In Shape Bounds** — Built-in shapes now handle their own bounds fitting where appropriate. `LineShape` fits its full `max_width` region while preserving begin/center/end alignment, `GridShape` and `ArcShape` fit their generated content to the container origin, and `StackShape` uses each card's `pivot_offset` to keep top-left stack placement.
- **Tool-Mode Shapes** — `ContainerShape`, built-in shapes, and the solitaire `FanTailShape` are now `@tool`, allowing editor-time shape previews to call layout code without placeholder-resource errors.
- **Editor Shape Preview** — `CardContainer` now has an editor-only Preview export group. Containers can display their computed shape footprint in the editor using a selectable reference layout, preview card count, container bounds, and shape bounds.
- **Cleaner Card Base Class** — `Card` now extends `BaseButton` instead of `Button`, keeping press, disabled, focus, and hover behavior while leaving visuals entirely to card layouts.
- **Cross-Container Tween Stability** — Default card movement now tweens in global space while temporarily detached from parent layout transforms, preventing first cards from snapping to an empty target container's anchor before moving into position.
- **Drag Release Focus Stability** — `Card` now reconciles hover/focus state after drag release and `move_to()` instead of forcing exit/enter events immediately. This prevents duplicate focus animations and ensures cards moved into non-focusable containers emit focus loss correctly.

## Version 2.12

- **Layout-Aware Focus Navigation** — `ContainerShape` now exposes `get_focus_neighbor(index, direction, card_count) -> int` so each shape defines its own controller/keyboard navigation topology. Default returns 1D sequence (left/right). `CardContainer._update_focus_chain()` queries the shape, so every container (Hand, Pile, Slot, custom) gets consistent directional input that matches the visible layout — no more hardcoded left/right.
- **LineShape Rotation Awareness** — `LineShape.get_focus_neighbor()` derives the forward direction from `line_rotation`. A vertical hand (90°) navigates with up/down; a reversed line (180°) flips left/right.
- **ArcShape Orientation Awareness** — `ArcShape.get_focus_neighbor()` uses the tangent at `arc_orientation` to pick the dominant axis. An arc on the right edge of the screen (orientation 0°) navigates with up/down; the default bottom arc (270°) navigates with left/right.
- **GridShape 2D Navigation** — `GridShape.get_focus_neighbor()` returns proper row/column neighbors in all four directions, respecting `arrange_by_rows` and partial last rows.
- **Per-Container Focus Toggle** — `CardContainer` exposes a new `cards_focusable: bool = true` export. When `false`, all cards in the container get `focus_behavior_recursive = FOCUS_BEHAVIOR_DISABLED` regardless of shape, and controller/keyboard input passes through to surrounding Controls (e.g. buttons placed on top of a discard pile). Replaces the earlier shape-based `ContainerShape.cards_focusable()` which forced all stack-shaped containers — including solitaire foundations — to lose focus.
- **No Focus Wraparound in CardHand** — Pressing left on the first card or right on the last card no longer loops back to the opposite end. Empty neighbors let Godot's automatic neighbor detection hand focus off to action buttons outside the hand.
- **Layout Resolution with Fallbacks** — `CardGlobal.create_layout()` now accepts a second `fallback_id` argument and resolves through requested → fallback → `def_front_layout` → built-in default. New helpers `has_layout()`, `get_layout_path()`, and `resolve_layout_id()` expose the resolution logic. `Card` records the resolved ID on a new `current_layout_name` property and emits `layout_changed` with the resolved ID instead of the requested one, so callers can tell when a fallback kicked in.
- **StringName Layout IDs** — `Card.layout_name`, `front_layout_name`, and `back_layout_name` are now `StringName` instead of `String`. Matches the rest of the layout API and avoids per-frame string allocation when layouts switch.
- **Rotation-Aware Container Bounds** — `ContainerShape.compute_layout()` and `CardContainer._get_minimum_size()` both compute the bounding box using rotated card corners. Arc and other rotated shapes are now correctly centered inside their container instead of being offset by the rotated extent of the end cards.
- **Container Idle Stopped on Cleanup** — `CardContainer._exit_tree()` and the `NOTIFICATION_PREDELETE` handler now call `_stop_idle()`, and `CardHand`/`CardSlot` do the same in their own `_exit_tree`. Looping idle tweens no longer leak when a container is freed mid-animation.
- **BobCardAnimation Cleanup** — `BobCardAnimation` listens for `CardLayout.tree_exiting` and kills/erases the per-layout tween, fixing a leak when cards are freed while the bob loop is active.
- **CardHand Focus Signal Tracking** — `CardHand` now stores its `bind()`-ed focus callables in dictionaries so `_disconnect_card_signals()` can actually disconnect them. Previously the bound callables were rebuilt on disconnect and the original connections were left dangling.
- **CardPile Auto-Registers Children** — `CardPile._container_ready()` now picks up `Card` children placed under the pile in the editor and registers them, matching `CardSlot`'s existing behavior.
- **CardSlot Drop Rejection Reasons** — `CardSlot._handle_drop()` separately emits `card_rejected` with `"slot_locked"`, `"failed_conditions"`, or `"slot_full"` instead of a single generic rejection. `can_accept_card()` no longer special-cases full slots with `allow_swap`; swap handling lives entirely in `_handle_drop`.
- **CardSlot Swap Preserves Source Index** — `_swap_cards()` records the incoming card's index in its source container and re-registers the displaced card at the same index, so swaps from a hand keep the existing card order. The source container also receives matching `card_removed`/`card_added` signals.
- **Layout Cache Hardening** — `LayoutCache` normalizes layout IDs and tags (trimmed, deduped, sorted), validates IDs with `is_valid_identifier()`, sanitizes generated `LayoutID` constant names for non-identifier characters, errors on collisions, and writes the cache file with stable sorted ordering. New `_upsert_layout_metadata()` inserts `metadata/is_layout`, `metadata/layout_id`, and `metadata/tags` if they are missing instead of silently no-oping.
- **Layout Panel Path Validation** — The create dialog now rejects paths outside `res://` and paths that aren't `.tscn`. The preview thumbnail renders the layout in-place (positioned offscreen with mouse filter disabled) instead of detaching the `SubViewport`, fixing edit-mode crashes when SubViewports were reparented.
- **Shape Edge-Case Guards** — `ArcShape` clamps `arc_radius` away from zero, `GridShape` clamps `num_of_rows`/`num_of_cols` to at least 1, and `LineShape` clamps computed spacing to non-negative. Prevents divide-by-zero and overlap glitches when these are set to zero in the inspector.
- **Safer Autoload Registration** — `SimpleCards._enter_tree()` skips `add_autoload_singleton()` if `autoload/CardGlobal` is already registered, and `_exit_tree()` only removes it if this plugin registered it. Avoids clobbering an existing autoload of the same name.

### Breaking Changes

- `Card.layout_name`, `Card.front_layout_name`, and `Card.back_layout_name` are now `StringName` instead of `String`. Code reading these as `String` should still work via implicit conversion; code writing with `String` literals continues to work but prefer `&"id"` for clarity.
- `CardGlobal.create_layout(layout_id)` → `CardGlobal.create_layout(layout_id, fallback_id = &"")`. Adding the optional second argument is non-breaking, but the fallback chain now prefers `def_front_layout` over the hardcoded default — set `def_front_layout` explicitly if you relied on the old fallback.

## Version 2.11

- **`Card.MoveConfig`** — New inner class that bundles movement parameters (`duration`, `index`, `stagger`, `batch`, `position_callable`) into a reusable object. Pass to `move_to()`, `deal_to()`, `move_cards_to()`, and `move_all_to()`.
- **Custom Movement via `position_callable`** — `MoveConfig.position_callable` allows overriding the default tween-based movement with custom logic (arcs, bezier curves, physics-based motion, etc.). Signature: `(card: Card, target_pos: Vector2, duration: float) -> void`.
- **Idle Container Animations** — `CardContainer` now has an `idle_animation` export. Assign a looping `CardAnimationResource` to play an ambient animation on all cards while they sit in the container. Idle is started automatically when cards are added and stopped per-card when dragging begins.
- **BobCardAnimation** — New built-in `CardAnimationResource` that makes cards bob up and down with configurable `amplitude`, `frequency`, and `phase_variance` for a wave effect across the hand. Animates `CardLayout` offsets so it never conflicts with the layout system or dragging.
- **Dynamic Card Sizing** — `CardLayout` now exposes an `@export var card_size: Vector2i` property. Changing it at runtime updates the SubViewport, the parent Card's size, and triggers container re-layout automatically.
- **CardLayout is `@tool`** — The base `CardLayout` class is now `@tool` so the `card_size` setter runs in the editor. Changing `card_size` in the inspector immediately updates the SubViewport and Card preview.
- **CardHand Input Order Fix** — `CardHand` now syncs its child node order to the internal `cards` array during layout/reordering. This keeps hover, mouse enter/exit, and focus behavior aligned with the visible card stacking order when cards overlap.

### Breaking Changes

- `Card.move_to(target, duration, index)` → `Card.move_to(target, config)` — positional parameters replaced by `Card.MoveConfig`. Use `Card.MoveConfig.new(duration, index)` for the same behavior.
- `deal_to(target, count, duration, stagger, batch)` → `deal_to(target, count, config)` — same for `move_cards_to()` and `move_all_to()`. Use `Card.MoveConfig.new(duration, -1, stagger, batch)`.

## Version 2.10

- **Editor Layout Preview** — `Card` is now `@tool`. Cards placed in the editor show their actual layout template (panels, borders, textures) at the correct size instead of a blank rectangle. Card size is read from the layout's SubViewport.
- **Live Data Preview** — Layout scripts marked `@tool` get full data-driven preview in the editor. Changing card_data, value, suit, or modifier updates the card visually in real time. `standard_layout.gd` ships with `@tool` as a reference.
- **Layout Name Enum Dropdowns** — `Card` and `CardResource` now use `_validate_property` to show `front_layout_name` and `back_layout_name` as enum dropdowns populated from `LayoutID.get_all()` instead of plain text fields.
- **CardResource is `@tool`** — Required for the layout enum dropdown. Pure data container, no side effects. Subclasses need their own `@tool` annotation for the enum to appear (GDScript does not inherit `@tool`).
- **Consistent Callback Naming** — `CardContainer` virtual callbacks renamed: `_on_card_added` → `_handle_card_added`, `_on_card_removed` → `_handle_card_removed`, `_on_container_empty` → `_handle_container_empty`, `_on_container_full` → `_handle_container_full`. All user-facing extension points now use the `_handle_*` prefix; `_on_*` is reserved for internal signal handlers.
- **`_clamp_max_cards()` Virtual** — New virtual method on `CardContainer` called by the `max_cards` setter. `CardSlot` overrides it to always return `1`, preventing accidental misconfiguration from code or inspector.
- **CardSlot Swap Callbacks** — `_swap_cards()` now fires `_handle_card_removed` / `_handle_card_added` callbacks and signals for both the outgoing and incoming card, matching the behavior of normal card transfers.
- **Layout Panel Preview** — Selecting a layout in the Card Layouts panel now shows a scene preview thumbnail in the details panel.
- Fixed typos in `CardLayout` documentation (`Refrence` → `Reference`, `Emited` → `Emitted`, `Overwrite` → `Override`).

### Breaking Changes

- `CardContainer`: Virtual callbacks renamed — `_on_card_added` → `_handle_card_added`, `_on_card_removed` → `_handle_card_removed`, `_on_container_empty` → `_handle_container_empty`, `_on_container_full` → `_handle_container_full`. Subclasses overriding the old names must rename.

## Version 2.9

- **Animation Resource Safety** — `FadeCardAnimation` and `ScaleCardAnimation` no longer store tween references as instance variables. This fixes a bug where shared `.tres` animation resources would overwrite each other's tweens when used by multiple cards simultaneously.
- **Layout Switching Guard** — `Card._setup_layout()` now has a `_layout_switching` guard to prevent overlapping layout transitions when `flip()` is called rapidly.
- **Focus Await Safety** — `_on_focus_entered` and `_on_focus_exited` now check `is_inside_tree()` after awaiting animations, preventing state updates on freed cards.
- **`get_cards()` Returns Duplicate** — `CardContainer.get_cards()` now returns a copy of the internal array (matching `CardDeck.get_cards()` behavior) so callers can't accidentally mutate internal state.
- **Typed `LayoutResult`** — `ContainerShape.compute_layout()` and `_compute_raw_cards()` now return a typed `ContainerShape.LayoutResult` inner class instead of an untyped Dictionary. Custom shapes must update their return type accordingly.
- **Unified Validation** — `CardSlot.check_conditions()` renamed to `_check_conditions()` to match the parent `CardContainer` pattern. All container subclasses now override the same method.
- **Explicit Batch Mode** — `deal_to()`, `move_cards_to()`, and `move_all_to()` now accept a `batch: bool = false` parameter to explicitly defer layout computation. Still auto-enabled when `duration = 0` for backward compatibility.
- **Reorder Optimization** — `CardHand._update_card_reordering()` skips the insertion index search when the cursor has moved less than 2px, reducing unnecessary computation during drag.
- **Deprecated API Removed** — Replaced `get_editor_interface()` with the `EditorInterface` singleton (Godot 4.5+).
- **Scan Performance** — Layout cache scan now skips `.tscn` files whose modified time matches the cache, avoiding unnecessary file reads on large projects.
- **RegEx Caching** — `LayoutCache` now compiles regex patterns once at init instead of per-file during scans.
- **Debug Prints Cleaned** — Runtime `print()` calls in `CardGlobal` replaced with `push_warning` or removed. Editor prints in `LayoutCache` gated behind a `DEBUG_LOG` constant.
- **Return Type Annotations** — Added `-> void` to all async layout animation methods (`_flip_in`, `_flip_out`, `_focus_in`, `_focus_out`, `play_animation`).
- **Signal Cleanup** — `CardMat._exit_tree()` now properly disconnects mouse signals.
- **Internal Renames** — `CardGlobal._layouts` → `_layout_paths`, `_layouts_by_id` → `_layout_tags` for clarity.
- Removed `tween_started` and `tween_completed` signals from `Card`.
- Fixed typo in layout panel validation message.

### Breaking Changes

- `ContainerShape`: `compute_layout()` and `_compute_raw_cards()` now return `ContainerShape.LayoutResult` instead of `Dictionary`. Custom shapes must update their return type and use `LayoutResult.new(positions, rotations)`.
- `CardSlot`: `check_conditions()` renamed to `_check_conditions()`. Subclasses overriding `check_conditions()` must rename to `_check_conditions()`.
- `Card`: `tween_started` and `tween_completed` signals removed. Remove any connections to these signals.
- `Card`: `_check_for_hold()` return type changed from `bool` to `void`.

### Version 2.8

- Integrated the multicard dragging from the solitaire example into the main hand script with extra functionality.
- Added a lot of virtual methods for all containers, the `_handle_...` functions trigger at the same time with their respective signal to give more flexibility when making subclasses of containers.
- CardGlobal now has a 'rng' variable to control random events (only pile shuffle for now)

## Version 2.7

- **CardContainer Base Class** — New `Panel`-based base class for `CardHand`, `CardPile`, and `CardSlot`. Shared logic (card array, layout computation, signals, queries, bulk operations, clear/free) lives here once instead of being duplicated across three files.
- **`Card.move_to()`** — New single-call API for moving cards between containers. Handles reparenting, registration, and animated tweening. Replaces the old `add_card()` / `draw_card()` / `remove_card()` pattern. Supports custom duration (`0` for instant) and insertion index.
- **Bulk Operations** — `deal_to()`, `move_cards_to()`, and `move_all_to()` on `CardContainer` for batch card transfers with optional stagger animation. Instant moves (`duration = 0`) use batch mode for efficient layout computation.
- **ContainerShape** — Renamed from `CardHandShape`. Shapes now only compute positions and rotations (pure data) — they no longer tween cards. All built-in shapes renamed: `LineShape`, `ArcShape`, `GridShape`, `StackShape`. The `shape` export now lives on `CardContainer`, so all container types can use shapes.
- **CardResource Layouts** — `custom_layout_name` replaced with `front_layout_name` and `back_layout_name`, allowing per-card override of both faces. !this have priority over default layouts!
- **CardSlot** — Now extends `CardContainer` with `max_cards = 1`. Simplified API — use `card.move_to(slot)` to place and `slot.get_card().move_to(target)` to transfer. Swap logic, abandon, and lock all preserved.
- **CardPile** — Now extends `CardContainer`. `draw_card()` / `draw_cards()` removed — use `pile.peek_top().move_to(target)` or `pile.deal_to(target, count)` instead. `peek_top()` remains for single-card access. `peek_top_cards()` replaced by `peek_cards(count, index)` which takes a 1-based directional index (positive = from top, negative = from bottom).
- **CardHand** — Now extends `CardContainer`. Reordering, focus chain, and z-index management preserved. All shared methods moved to base class.
- **Signal Consolidation** — `hand_empty`, `pile_emptied`, `slot_emptied` → `container_empty`. `hand_full` → `container_full`. `slot_filled` → `card_added`. `pile_changed` removed (use `card_added`/`card_removed` + `get_card_count()`).
- **`move_completed` Signal** — New signal on `Card`, emitted when `move_to()` finishes (after tween or instant snap).
- Fixed LayoutID/LayoutCache not properly saving on MacOS.

### Breaking Changes

- `CardHand`, `CardPile`, `CardSlot` now extend `CardContainer` (which extends `Panel`) instead of `Control`/`Panel` directly. !!This will break every scene that has Hands or Piles unless replaced or changed to Panel instead of Control in the .tscn code (open .tscn file with code editor)!!
- `add_card()`, `add_cards()`, `remove_card()`, `draw_card()`, `draw_cards()`, `draw_card_at()`, `add_card_at()` removed from all containers. Use `card.move_to(target)` and bulk methods instead.
- `clear_hand()`, `clear_pile()`, `clear_slot()` removed. Use `clear_and_free()` to free all cards, or `move_all_to()` to transfer them to another container.
- `arrange_cards()` → `arrange()`.
- `max_hand_size` → `max_cards`.
- `is_hand_full()` → `is_full()`.
- `held_card` on `CardSlot` → `get_card()`.
- `pop_card()`, `transfer_to_hand()` removed from `CardSlot` — use `move_to()` directly. `swap_with()` retained.
- `hand_empty`, `hand_full`, `hand_cleared`, `pile_emptied`, `pile_changed`, `slot_filled`, `slot_emptied` signals removed — use `container_empty`, `container_full`, `card_added`, `card_removed`.
- `CardHandShape` → `ContainerShape`. `LineHandShape` → `LineShape`, `ArcHandShape` → `ArcShape`, `GridHandShape` → `GridShape`, `StackHandShape` → `StackShape`.
- `apply_layout()` removed from `ContainerShape` — shapes only compute, containers handle animation.
- `CardResource`: `custom_layout_name` → `front_layout_name` + `back_layout_name`.

## Version 2.6

- **CardPile** — New `Control` node that acts as a container for cards. Supports draw, add, shuffle, peek, and arrangement operations. Can use any `CardHandShape` for visual layout or stack cards invisibly. This is now the building block for deck systems.
- **CardDeck Simplified** — `CardDeck` is now a pure data resource. It defines _what cards_ a deck contains (`cards` array) and nothing else. All runtime pile state, signals, serialization, and the `Pile` enum have been removed. Use `CardPile` nodes for runtime state instead.
- **CardDeckManager Simplified** — The manager now only creates `Card` instances from a `CardDeck` and populates a `CardPile`. All draw/discard/shuffle/preview/save-load logic has been removed — interact with `CardPile` nodes directly. Override `_create_card()` to customize card instantiation.
- **Reparenting Overhaul** — `CardHand`, `CardSlot`, and `CardPile` now track cards via `child_exiting_tree`. When a card is reparented away (e.g., via `reparent()` or moving to another container), the source container automatically cleans up its internal state and emits the appropriate signals. Manual `_release_card()` is no longer needed.
- **CardHand** — Added `clear_and_free()`, `has_card()`, `_on_card_added()`, and `_on_card_removed()` virtual callbacks. `remove_card()` now returns the card instead of void and no longer takes a `new_parent` parameter. Removed `_release_card()`.
- **CardSlot** — `remove_card()` now takes a `card: Card` parameter instead of `new_parent: Node`. Added `pop_card()` for removing the held card without specifying which card. Swap logic simplified using the new `_take_card()` helper.
- **CardHandShape** — `compute_layout()` and `_compute_raw_cards()` no longer require a `hand: CardHand` parameter, allowing shapes to be reused by both `CardHand` and `CardPile`.
- **StackHandShape** — New built-in shape that stacks all cards at the same position. Useful for draw/discard pile visuals.
- **Card** — Added early-exit guard on `is_front_face` setter to avoid redundant flips.
- **Check Exports** - Exports like arrays or assigned nodes on the deck and manager might need to be remade/reassigned.

### Breaking Changes

- `CardDeck`: No longer contains runtime pile state. The `Pile` enum, all signals, `card_list` (now `cards`), `piles`, `reset_to_draw()`, `draw_from_pile()`, `add_to_pile()`, `move_card()`, `shuffle_pile()`, `save_state()`, `load_state()`, and all related methods have been removed. It is now a pure data resource.
- `CardDeckManager`: All draw/discard/add/remove/shuffle/preview/save-load methods have been removed. Use `CardPile` methods directly instead. `pile_nodes` and `front_face_in_pile` exports removed. `shuffle_on_ready` renamed to `shuffle_on_setup`. The manager now takes a `starting_pile: CardPile` export instead.
- `CardHand`: `remove_card()` signature changed from `(card, new_parent)` to `(card)` returning `Card`. `_release_card()` removed — use `_on_card_removed()` instead.
- `CardSlot`: `remove_card()` signature changed from `(new_parent)` to `(card)`. Use `pop_card()` for the old behavior of removing whatever card is held.
- `CardHandShape`: `compute_layout()` and `_compute_raw_cards()` no longer take a `hand: CardHand` parameter. Update custom shapes accordingly.

## Version 2.5.2

- **CardHandShape Refactor** - Split layout into `compute_layout()` and `apply_layout()` phases. Subclasses now only override `_compute_raw_cards()` — bounding box adjustment, tween application, and sizing are handled by the base class automatically.
- **Card Placement Fix** - All built-in shapes (Line, Arc, Grid) now correctly place cards inside the hand's bounding rect instead of centering around origin.
- **`_release_card()` Virtual Method** - New overridable method for cleanup when a card leaves the hand by any path (remove, transfer, drag out). Subclasses should override this instead of `remove_card()` for cleanup logic.
- **Drag Reordering** - `_find_insertion_index()` now uses 2D slot-based distance instead of x-axis only, fixing reordering for arc and grid shapes.
- **Minimum Size** - Hand respects `custom_minimum_size` set in the editor; `_get_minimum_size()` returns `Vector2.ZERO` when empty.

### Breaking Changes

- `CardHandShape`: `arrange_cards()` replaced by `compute_layout()` + `apply_layout()`. Custom shapes must now override `_compute_raw_cards()` instead of `arrange_cards()`.
- `CardHand`: `_release_card()` is now the recommended override point for card removal cleanup instead of `remove_card()`.

## Version 2.5.1

- **Solitaire**: new example scene, fully playable game of soliaire
- Added some comments to the examples to explain some functions
- Updated Balatro example a bit to reflect some changes made over time
- **ScaleCardAnimation**: now tweens the layout instead of the card to fix some animation order bug
- **LineHandShape**: minor improvements; now has align option (begin/center/end)

## Version 2.5

- **Signal System Expansion** - Added comprehensive signals across all classes for better event-driven programming
  - **Card**: Added 11 new signals including hover events, drag events, flip events, focus events, and tween events
  - **CardLayout**: Added 10 new signals for animation lifecycle events (flip in/out, focus in/out)
  - **CardGlobal**: Added 3 new signals for layout management events
  - **CardDeck**: Added 8 new signals for pile management and card operations
  - **CardDeckManager**: Added 10 new signals for deck operations and card instance lifecycle
  - **CardHand**: Added 9 new signals for hand management and card positioning
  - **CardMat**: Added 2 new signals for hover events
  - **CardSlot**: Added 7 new signals for slot state changes and validation
  - **CardSlot/CardMat**: process function is now disabled while not holding a card (for optimization purpuses)

## Version 2.4

- **Deck Refactoring** - the CardDeck and CardDeckManager got a major changes; moved the main logic into the CardDeck, generalized the pile system for expandability and started on a save/load system.
- Cleaned CardHand logic to remove the duplicated `_cards` array
- New premade hand shape: **GridHandShape**.

### Breaking Changes

- `CardDeck`/`CardDeckManager`: All methods using `is_discard: bool` now use `pile: CardDeck.Pile` enum

- `CardDeckManager`: Removed `add_card_to_pile_from_top_at()` - use `add_card_to_pile_at()` with negative numbers

- `CardHand`: `refresh_arrangement()` was removed, `arrange_cards()` is now a public method instead (does the same thing)

## Version 2.3.3

- **CardAnimationResource System** - New reusable animation system for card layouts
- Fixed cards not changing face when added to deck pile (Thanks to Davidy22)
- Fixed cards drag bug when trying to move already dropped card (Thanks to iant72)
- Optimized cards and hands processes to be disabled when not used.

## Version 2.3.2

- Fixed bugs and typos

## Version 2.3.1

- **CardMat** - New simple panel that checks for cards dropped inside of the area
- Added customizable condion fuction for card slots for better functionality

## Version 2.3

- **CardSlot Improved** - expended the slot to fit in better with the other containers
- Fixed card always snapping back to slot when dragged out
- Fixed error when dropping a card on its own slot while hovering
- Fixed signal connection leak in CardSlot
- Fixed Card Layouts panel being too small on first open

## Version 2.2

- **Card Layouts Panel** - New editor panel to view, create, edit, and delete layouts
- **LayoutID Constants** - Auto-generated constants for type-safe layout references with autocomplete
- **Improved Layout Discovery** - Layouts are now parsed from scene files without instantiation (faster startup)
- **Layout Enable/Disable** - Control which layouts are loaded at runtime via the panel

## Version 2.1.5

- Refactored the deck functions to be compatible with both draw and discard piles
- Added documentation

## Version 2.1

- **CardSlot** - Container for single cards with swap functionality
- **CardHandShape** - Moved shape logic to resources for easier customization
- Reworked layout discovery using metadata for better flexibility
- Deck manager functions for inserting cards at specific positions
- Pile preview using CardHand

## Version 2.0

- Complete rewrite with improved architecture
- Separated data (resources) from visuals (layouts)
- Improved drag and drop system
- Added CardHand and CardDeckManager
