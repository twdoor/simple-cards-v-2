extends Node3D

const STANDARD_DECK := preload("res://examples/cards/standard_deck/standard_deck.tres")
const PHYSICS_CARD := preload("res://examples/card_3d/PhysicsCard.tscn")
const GRID_SPACING := Vector2(0.74, 1.0)

@onready var hand: Node3D = $Showcase/Hand
@onready var drops: Node3D = $Showcase/Drops
@onready var grid: Node3D = $StressGrid
@onready var deck := STANDARD_DECK.get_cards()

var texture_mode := CardMesh3D.TextureFilterMode.LINEAR_MIPMAP
var stats_timer := 0.0
var grid_size := Vector2.ZERO


func _ready() -> void:
	get_viewport().size_changed.connect(_fit_grid)
	%Show.pressed.connect(_show_grid.bind(0))
	%Deck.pressed.connect(_show_grid.bind(52))
	%Stress.pressed.connect(_show_grid.bind(200))
	%Drop.pressed.connect(_drop_card)
	%Filter.pressed.connect(_toggle_filter)
	%Reset.pressed.connect(_reset)


func _reset() -> void:
	_clear(drops)
	for area in hand.get_children():
		area.reset()


func _drop_card() -> void:
	var body := PHYSICS_CARD.instantiate() as RigidBody3D
	body.position = Vector3(randf_range(-1.3, 1.3), 2.8, 1.0)
	body.rotation = Vector3(randf_range(-0.5, 0.5), randf_range(0, TAU), randf_range(-0.5, 0.5))
	body.get_node("Card").card_data = deck[drops.get_child_count() % deck.size()]
	body.get_node("Card").texture_filter = texture_mode
	drops.add_child(body)


func _clear(parent: Node) -> void:
	for child in parent.get_children():
		parent.remove_child(child)
		child.queue_free()


func _show_grid(count: int) -> void:
	_clear(grid)
	_clear(drops)
	$Showcase.visible = count == 0
	%Hint.visible = count == 0
	%Drop.visible = count == 0
	%Reset.visible = count == 0
	if count == 0:
		$TableCamera.make_current()
		return

	var columns := 13 if count == 52 else 20
	var rows := ceili(float(count) / columns)
	grid_size = Vector2(columns, rows) * GRID_SPACING
	_fit_grid()
	$GridCamera.make_current()
	for i in count:
		var card := CardMesh3D.new(deck[i % deck.size()])
		card.front_layout_name = LayoutID.STANDARD_LAYOUT
		card.back_layout_name = LayoutID.STANDARD_BACK_LAYOUT
		card.texture_filter = texture_mode
		var row := floori(float(i) / columns)
		card.position.x = (i % columns - (columns - 1) * 0.5) * GRID_SPACING.x
		card.position.y = ((rows - 1) * 0.5 - row) * GRID_SPACING.y
		card.rotation.y = (i % 8) * PI * 0.25
		grid.add_child(card)


func _fit_grid() -> void:
	var viewport_size := get_viewport().get_visible_rect().size
	if grid_size == Vector2.ZERO or viewport_size.x <= 0 or viewport_size.y <= 0:
		return
	# The orthographic camera keeps its vertical span on narrow windows.
	$GridCamera.size = maxf(grid_size.y * 1.25 + 0.8, (grid_size.x + 0.4) / viewport_size.aspect())


func _toggle_filter() -> void:
	if texture_mode == CardMesh3D.TextureFilterMode.LINEAR_MIPMAP:
		texture_mode = CardMesh3D.TextureFilterMode.NEAREST_MIPMAP
		%Filter.text = "Filter: Nearest"
	else:
		texture_mode = CardMesh3D.TextureFilterMode.LINEAR_MIPMAP
		%Filter.text = "Filter: Linear"
	for mesh in find_children("*", "MeshInstance3D", true, false):
		if mesh is CardMesh3D:
			mesh.texture_filter = texture_mode


func _process(delta: float) -> void:
	for card in grid.get_children():
		card.rotate_y(delta * (0.9 + float(card.get_index() % 5) * 0.12))
	stats_timer -= delta
	if stats_timer > 0:
		return
	stats_timer = 0.4
	var baker := CardGlobal.get_atlas_baker()
	var count := grid.get_child_count()
	if count == 0:
		count = hand.get_child_count() + drops.get_child_count()
	%Stats.text = "%d cards    ·    %d FPS    ·    %d draws    ·    %d cached faces" % [
		count, Engine.get_frames_per_second(), Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		baker.get_cached_face_count()]
	%Stats.tooltip_text = "%d atlas pages, %.1f ms last bake, %.1f MiB VRAM" % [
		baker.get_page_count(), baker.last_bake_ms, Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0]
