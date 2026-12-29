extends Node

signal deferred_calls_finished

var failures: Array[String] = []


func _ready() -> void:
	_run.call_deferred()


func expect(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


func _run() -> void:
	_geometry_cache_and_orientations()
	await _coalescing_dedup_and_materials()
	await _duplicate_during_bake()
	await _mesh_reentry()
	await _bake_cancellation()
	await _bounded_captures()
	await _oversized_faces()
	await _multi_page_and_refresh()
	await _cache_lru_and_reuse()
	await _cache_live_materials()
	await _teardown_and_deck_prebake()
	for failure in failures:
		push_error(failure)
	if failures.is_empty():
		print("Card 3D regression tests passed.")
	get_tree().quit(0 if failures.is_empty() else 1)


func _geometry_cache_and_orientations() -> void:
	CardMeshGeometry.clear_cache()
	var size := Vector2(0.63, 0.88)
	var v1 := CardMeshGeometry.get_or_build(size, 0.012, 0.05, 4, CardMeshGeometry.CardOrientation.VERTICAL)
	var v2 := CardMeshGeometry.get_or_build(size, 0.012, 0.05, 4, CardMeshGeometry.CardOrientation.VERTICAL)
	expect(v1 == v2, "Identical card geometry parameters should return the cached ArrayMesh.")

	var h := CardMeshGeometry.get_or_build(size, 0.012, 0.05, 4, CardMeshGeometry.CardOrientation.HORIZONTAL)
	expect(h != v1, "Horizontal orientation should produce a distinct cached mesh.")
	var v_aabb := v1.get_aabb()
	var h_aabb := h.get_aabb()
	expect(v_aabb.size.y > v_aabb.size.z * 10.0, "Vertical card mesh should stand upright in XY (+Z normal).")
	expect(h_aabb.size.z > h_aabb.size.y * 10.0, "Horizontal card mesh should lie flat in XZ (+Y normal).")

	var flat := CardMeshGeometry.get_or_build(size, 0.0, 0.0, 1, CardMeshGeometry.CardOrientation.VERTICAL)
	expect(is_zero_approx(flat.get_aabb().size.z), "Zero-thickness card mesh should have zero Z depth.")

	# Verify diagonal corner-radius detection and edge-padding extrusion on synthetic images.
	var rounded := Image.create_empty(160, 224, false, Image.FORMAT_RGBA8)
	var r_px := 16.0
	for y in 224:
		for x in 160:
			var cx := clampf(float(x) + 0.5, r_px, 160.0 - r_px)
			var cy := clampf(float(y) + 0.5, r_px, 224.0 - r_px)
			var dist := Vector2(float(x) + 0.5 - cx, float(y) + 0.5 - cy).length()
			if dist <= r_px:
				rounded.set_pixel(x, y, Color(0.2, 0.2, 0.2, 1.0))
	var detected := CardAtlasBaker.detect_corner_radius_ratio(rounded, Rect2i(0, 0, 160, 224))
	expect(absf(detected - 0.10) < 0.015, "Corner radius ratio should detect ~0.10 for 16px/160px corners (got %.4f)." % detected)

	var padded := Image.create_empty(12, 12, false, Image.FORMAT_RGBA8)
	padded.fill_rect(Rect2i(2, 2, 8, 8), Color(1.0, 0.0, 0.0, 1.0))
	CardAtlasBaker.extrude_cell_padding(padded, Rect2i(2, 2, 8, 8), 2)
	expect(padded.get_pixel(0, 0) == Color(1.0, 0.0, 0.0, 1.0) and padded.get_pixel(11, 11) == Color(1.0, 0.0, 0.0, 1.0),
		"extrude_cell_padding should fill the full padding gutter from cell edge pixels.")


func _coalescing_dedup_and_materials() -> void:
	var root := Node3D.new()
	add_child(root)

	var baker := CardAtlasBaker.new()
	root.add_child(baker)

	var batches := [0]
	baker.batch_baked.connect(func(_count: int, _ms: float) -> void:
		batches[0] += 1
	)

	var ace := StandardCardResource.new()
	ace.definition_id = &"test_ace_spade"
	ace.value = 14
	ace.card_suit = StandardCardResource.Suit.SPADE

	var king := StandardCardResource.new()
	king.definition_id = &"test_king_heart"
	king.value = 13
	king.card_suit = StandardCardResource.Suit.HEART

	# Spawn 10 cards in one frame: 5 identical Aces + 5 identical Kings, all sharing one back.
	var meshes: Array[CardMesh3D] = []
	for i in 10:
		var cm := CardMesh3D.new(ace if i < 5 else king)
		cm.atlas_baker = baker
		cm.front_layout_name = LayoutID.STANDARD_LAYOUT
		cm.back_layout_name = LayoutID.STANDARD_BACK_LAYOUT
		root.add_child(cm)
		meshes.append(cm)

	await baker.batch_baked
	expect(batches[0] == 1, "Same-frame CardMesh3D spawns should coalesce into 1 batch bake (got %d)." % batches[0])
	expect(baker.get_cached_face_count() == 3, "10 cards with 2 unique fronts + 1 shared back should bake 3 slots (got %d)." % baker.get_cached_face_count())
	expect(baker.get_page_count() == 1, "3 faces should fit on 1 atlas page.")

	for cm in meshes:
		expect(cm.is_baked(), "CardMesh3D should be marked baked after batch_baked.")
		expect(cm.get_child_count(true) == 0, "Runtime CardMesh3D must hold zero child nodes.")
	expect(baker.get_child_count(true) == 0, "CardAtlasBaker must free temporary SubViewports after baking.")

	expect(meshes[0].get_card_material() == meshes[1].get_card_material(),
		"Duplicate cards should share the exact same ShaderMaterial.")
	expect(meshes[0].get_card_material() != meshes[5].get_card_material(),
		"Cards with different fronts should use distinct ShaderMaterials.")
	expect(meshes[0].mesh == meshes[5].mesh,
		"Cards with the same dimensions should share one ArrayMesh.")

	# Texture filter switch updates material shader cleanly.
	var nearest_shader := meshes[0].get_card_material().shader
	meshes[0].texture_filter = CardMesh3D.TextureFilterMode.LINEAR_MIPMAP
	var linear_shader := meshes[0].get_card_material().shader
	expect(linear_shader != nearest_shader, "Switching texture_filter should switch to the linear shader variant.")

	# Custom material duplicates per card and receives atlas textures + UV rects.
	var custom_template := ShaderMaterial.new()
	custom_template.shader = CardAtlasBaker.SHADER_LINEAR
	meshes[1].custom_material = custom_template
	meshes[2].custom_material = custom_template
	expect(meshes[1].get_card_material() != custom_template, "Custom material should be duplicated per card instance.")
	expect(meshes[1].get_card_material() != meshes[2].get_card_material(), "Two cards with custom_material should get separate instances.")
	expect(meshes[1].get_card_material().get_shader_parameter("front_uv_rect") == meshes[1].get_front_uv_rect(),
		"Custom material should receive front_uv_rect automatically.")

	root.queue_free()
	await get_tree().process_frame


func _duplicate_during_bake() -> void:
	var baker := CardAtlasBaker.new()
	add_child(baker)
	var first := CardMesh3D.new()
	first.atlas_baker = baker
	baker.add_child(first)

	# Run after the deferred flush starts, while it waits for the render frame.
	var second := CardMesh3D.new()
	second.atlas_baker = baker
	var spawn_duplicate := func() -> void:
		baker.add_child(second)
		expect(baker.get_cached_face_count() == 0, "Unfinished faces must stay out of the cache.")
		expect(not second.is_baked(), "A duplicate must wait for the in-flight atlas upload.")
	spawn_duplicate.call_deferred()

	await baker.batch_baked
	expect(first.is_baked() and second.is_baked(), "Both cards should finish in the original batch.")
	expect(baker.get_cached_face_count() == 2, "Duplicates should reuse both face slots.")
	var material := first.get_card_material()
	expect(material != null and material == second.get_card_material(), "Both cards should share a material.")
	if material:
		expect(material.get_shader_parameter("front_atlas_texture") != null, "Missing front atlas after upload.")
		expect(material.get_shader_parameter("back_atlas_texture") != null, "Missing back atlas after upload.")

	baker.queue_free()
	await get_tree().process_frame


func _mesh_reentry() -> void:
	var baker := CardAtlasBaker.new()
	add_child(baker)
	var card := CardMesh3D.new()
	card.atlas_baker = baker
	var completed := [0]
	card.faces_baked.connect(func(): completed[0] += 1)
	baker.add_child(card)
	baker.remove_child(card)
	baker.add_child(card)
	await baker.batch_baked
	expect(card.is_baked() and card.get_card_material() != null and completed[0] == 1,
		"Re-entering before the first bake must apply the faces exactly once.")

	# Finish a replacement bake while the mesh is detached, then reuse the cache.
	card.render_scale = 1.0
	baker.remove_child(card)
	await baker.batch_baked
	expect(not card.is_baked(), "A detached card should ignore the old callback.")
	baker.add_child(card)
	expect(card.is_baked() and completed[0] == 2, "Re-entry should immediately use the finished replacement.")
	baker.remove_child(card)
	card.render_scale = 2.0
	baker.add_child(card)
	expect(card.is_baked() and completed[0] == 3, "Changes made off-tree must take effect on re-entry.")
	baker.remove_child(card)
	baker.add_child(card)
	expect(completed[0] == 3, "Reparenting an unchanged, finished mesh should not emit faces_baked again.")
	expect(baker.cache_cleared.get_connections().is_empty(), "Finished meshes must stop watching for cancellation.")
	baker.queue_free()
	await get_tree().process_frame


func _watch_prewarm(baker: CardAtlasBaker, results: Array, deck: CardDeck = null) -> void:
	if deck:
		results.append(await baker.bake_deck(deck))
	else:
		results.append(await baker.bake_faces([{"layout_id": LayoutID.DEFAULT}]))


func _bake_cancellation() -> void:
	var baker := CardAtlasBaker.new()
	add_child(baker)
	var results := []
	_watch_prewarm(baker, results)
	baker.clear_cache()
	expect(results == [false], "Clearing queued work must resume bake_faces().")

	var deck := CardDeck.new()
	deck.cards.append(StandardCardResource.new())
	_watch_prewarm(baker, results, deck)
	_watch_prewarm(baker, results, deck)
	await _wait_for_deferred_calls()
	expect(baker.get_child_count(true) > 0, "Cancellation test must interrupt an active capture.")
	baker.clear_cache()
	expect(results == [false, false, false], "Clearing an in-flight batch must wake both deck callers.")
	expect(baker.get_cached_face_count() == 0, "Cancelled entries must stay out of the cache.")

	_watch_prewarm(baker, results)
	await baker.batch_baked
	expect(results == [false, false, false, true] and baker.get_cached_face_count() == 1,
		"Fresh requests must succeed independently of the cancelled capture.")
	expect(baker.get_child_count(true) == 0, "Cancelled captures must release their viewports.")
	expect(await baker.bake_faces([{"layout_id": LayoutID.DEFAULT}]), "A cache hit should report success.")

	var card := CardMesh3D.new()
	card.atlas_baker = baker
	baker.add_child(card)
	await _wait_for_deferred_calls()
	baker.clear_cache()
	expect(baker.get_child_count(true) == 1, "Only the live mesh should remain after clearing the capture.")
	for i in 8:
		if card.is_baked():
			break
		await get_tree().process_frame
	expect(card.is_baked() and baker.get_cached_face_count() == 2,
		"A live card with one cached face should retry both faces after cancellation.")
	expect(baker.cache_cleared.get_connections().is_empty(), "Retries must release their cancellation handlers.")

	# Force a second size bucket to leave a layout waiting outside the tree.
	baker.clear_cache()
	baker.request_face(LayoutID.DEFAULT_BACK, null, 1.0)
	_watch_prewarm(baker, results)
	await _wait_for_deferred_calls()
	baker.free()
	expect(results == [false, false, false, true, false], "Freeing the baker must resume outstanding calls.")
	await get_tree().process_frame


func _bounded_captures() -> void:
	var baker := CardAtlasBaker.new()
	baker.max_texture_size = 256
	baker.page_columns = 16
	baker.page_rows = 16
	baker.cell_padding = 4
	add_child(baker)
	var sizes: Array[Vector2i] = []
	var batches: Array[int] = []
	baker.child_entered_tree.connect(func(node: Node):
		if node is SubViewport:
			sizes.append(node.size)
			expect(baker.get_cached_face_count() == 0, "Partial captures must stay private until the batch finishes.")
	)
	baker.batch_baked.connect(func(count: int, _duration: float): batches.append(count))

	# Each 80x112 face occupies 88x120 pixels with padding, so only 2x2 fit.
	var requests: Array[Dictionary] = []
	for i in 9:
		var data := StandardCardResource.new()
		data.value = 2 + i
		requests.append({"layout_id": LayoutID.DEFAULT, "resource": data, "render_scale": 1.0})
	expect(await baker.bake_faces(requests), "A batch spanning several captures should finish successfully.")
	await _wait_for_deferred_calls()
	expect(sizes == [Vector2i(176, 240), Vector2i(176, 240), Vector2i(88, 120)],
		"Capture dimensions should include padding and shrink for the last face: %s" % [sizes])
	expect(batches == [9] and baker.get_page_count() == 3, "Nine unique faces should finish as one batch on three pages.")
	var slots := {}
	for req in requests:
		var entry := baker.get_cached_face(req.layout_id, req.resource, req.render_scale)
		expect(entry != null and entry.page.texture != null, "Every capture should publish a textured entry.")
		if not entry:
			continue
		var page := entry.page
		expect(page.atlas_size == Vector2i(176, 240) and page.cell_px == Vector2i(80, 112),
			"Fit fewer cells before reducing face quality.")
		slots["%d:%d" % [page.get_instance_id(), entry.slot]] = true
		if DisplayServer.get_name() != "headless":
			expect(page.image.get_pixelv(page.slot_pixels[entry.slot].get_center()).a > 0.0,
				"Rendered pixels should reach every slot, including the final partial grid.")
	expect(slots.size() == 9, "Each unique face should have a distinct slot.")
	expect(baker.get_child_count(true) == 0, "All temporary capture grids should be released.")

	# Abort after the first page. No partially completed pages should become cached.
	baker.clear_cache()
	var results := []
	var start := func(): results.append(await baker.bake_faces(requests))
	start.call()
	await baker.child_entered_tree
	await baker.child_entered_tree
	await _wait_for_deferred_calls()
	baker.clear_cache()
	expect(results == [false] and batches == [9], "Cancelled captures should not signal a successful batch.")
	expect(baker.get_page_count() == 0 and baker.get_child_count(true) == 0, "Cancellation should release all pages and grids.")
	baker.queue_free()
	await get_tree().process_frame


func _oversized_faces() -> void:
	var wide := CardAtlasBaker.AtlasPage.new("wide", Vector2i(24000, 8000), 4.0, 16, 16, 8, 256)
	expect(wide.cell_px == Vector2i(240, 80) and wide.atlas_size == Vector2i(256, 192),
		"Fit wide faces before allocating the page, even below the usual minimum scale.")
	var baker := CardAtlasBaker.new()
	baker.max_texture_size = 96
	baker.cell_padding = 6
	add_child(baker)
	var card := CardMesh3D.new(StandardCardResource.new())
	card.atlas_baker = baker
	card.render_scale = 4.0
	add_child(card)
	await baker.batch_baked
	var face := baker.get_cached_face(LayoutID.STANDARD_LAYOUT, card.card_data, 4.0)
	expect(card.is_baked() and face != null, "An oversized face should still resolve by its requested scale.")
	if face:
		expect(face.page.cell_px == Vector2i(60, 84) and face.page.atlas_size == Vector2i(72, 96),
			"Uniformly reduce oversized faces and reserve space for both gutters.")
		expect(face.logical_size == Vector2i(80, 112) and card.get_card_size_3d().is_equal_approx(Vector2(0.63, 0.882)),
			"Fitting a face must not resize the physical mesh.")
		var old_texture := weakref(face.page.texture) as WeakRef
		baker.max_texture_size = 256
		card.refresh_layout(true)
		await baker.batch_baked
		await _wait_for_deferred_calls()
		expect(baker.get_page_count() == 3 and old_texture.get_ref() != null,
			"Keep a replaced page while an external reference uses its face.")
		face = null
		expect(baker.get_page_count() == 2 and old_texture.get_ref() == null,
			"Release the old texture when the last user of its face goes away.")
	card.queue_free()
	baker.queue_free()
	await get_tree().process_frame


func _multi_page_and_refresh() -> void:
	var root := Node3D.new()
	add_child(root)

	var baker := CardAtlasBaker.new()
	baker.page_columns = 2
	baker.page_rows = 2 # 4 slots per page to exercise multi-page overflow.
	root.add_child(baker)

	var cards: Array[CardMesh3D] = []
	var resources: Array[StandardCardResource] = []
	for i in 5:
		var res := StandardCardResource.new()
		res.definition_id = StringName("mp_card_%d" % i)
		res.value = i + 2
		res.card_suit = StandardCardResource.Suit.DIAMOND
		resources.append(res)

		var cm := CardMesh3D.new(res)
		cm.atlas_baker = baker
		cm.front_layout_name = LayoutID.DEFAULT
		cm.back_layout_name = LayoutID.DEFAULT_BACK
		root.add_child(cm)
		cards.append(cm)

	await baker.batch_baked
	# 5 unique fronts + 1 shared back = 6 slots across 4-slot pages -> 2 pages.
	expect(baker.get_page_count() == 2, "6 faces on 2x2 pages should allocate 2 atlas pages (got %d)." % baker.get_page_count())
	for cm in cards:
		expect(cm.is_baked() and cm.get_card_material() != null, "Cards spanning multiple atlas pages should apply materials cleanly.")

	# Mutate card 0 in place and refresh_layout() -> should bake a new slot without changing card 1.
	var old_uv := cards[0].get_front_uv_rect()
	var card1_uv := cards[1].get_front_uv_rect()
	resources[0].current_modifier = StandardCardResource.Modifier.GOLD
	cards[0].refresh_layout()
	await baker.batch_baked
	expect(cards[0].get_front_uv_rect() != old_uv, "Mutating card_data + refresh_layout() should assign a new baked slot.")
	expect(cards[1].get_front_uv_rect() == card1_uv, "Rebaking card 0 must not disturb card 1.")

	root.queue_free()
	await get_tree().process_frame


# The renderer can emit batch_baked after the frame's deferred calls have run.
func _wait_for_deferred_calls() -> void:
	deferred_calls_finished.emit.call_deferred()
	await deferred_calls_finished


func _cache_lru_and_reuse() -> void:
	var baker := CardAtlasBaker.new()
	baker.page_columns = 2
	baker.page_rows = 1
	baker.max_cached_faces = 3
	add_child(baker)
	var resources: Array[StandardCardResource] = []
	for i in 5:
		var data := StandardCardResource.new()
		data.definition_id = StringName("cache_%d" % i)
		resources.append(data)
		if i < 3:
			baker.request_face(LayoutID.DEFAULT, data)
	await baker.batch_baked
	await _wait_for_deferred_calls()

	# Touch C and A, making B (the second slot on the first page) oldest.
	var old_page := baker.get_cached_face(LayoutID.DEFAULT, resources[1]).page
	baker.get_cached_face(LayoutID.DEFAULT, resources[2])
	baker.request_face(LayoutID.DEFAULT, resources[0])
	baker.request_face(LayoutID.DEFAULT, resources[3])
	await baker.batch_baked
	await _wait_for_deferred_calls()
	expect(baker.get_cached_face_count() == 3, "Automatic trimming should enforce the face budget.")
	expect(baker.get_cached_face(LayoutID.DEFAULT, resources[1]) == null, "The least recently used face should be evicted.")
	expect(baker.get_cached_face(LayoutID.DEFAULT, resources[0]) != null, "A cache hit should refresh recency.")

	baker.max_cached_faces = 0
	baker.request_face(LayoutID.DEFAULT, resources[4])
	await baker.batch_baked
	await _wait_for_deferred_calls()
	var held := baker.get_cached_face(LayoutID.DEFAULT, resources[4])
	expect(held.page == old_page and held.slot == 1, "Reuse holes on earlier pages before allocating a new page.")
	expect(baker.get_page_count() == 2 and baker.get_cached_face_count() == 4, "Zero should disable automatic trimming.")
	expect(baker.trim_cache() == 3 and baker.get_page_count() == 1, "Manual trimming should preserve an externally held entry.")
	held = null
	expect(baker.trim_cache() == 1 and baker.get_page_count() == 0, "Empty pages should leave the cache.")
	baker.queue_free()
	await get_tree().process_frame


func _cache_live_materials() -> void:
	var baker := CardAtlasBaker.new()
	baker.page_columns = 2
	baker.page_rows = 2
	baker.max_cached_faces = 2
	add_child(baker)
	var fixed := CardMesh3D.new()
	fixed.atlas_baker = baker
	fixed.custom_material = ShaderMaterial.new()
	fixed.custom_material.shader = CardAtlasBaker.SHADER_LINEAR
	baker.add_child(fixed)
	var data := StandardCardResource.new()
	var changing := CardMesh3D.new(data)
	changing.atlas_baker = baker
	changing.front_layout_name = LayoutID.DEFAULT
	changing.back_layout_name = LayoutID.DEFAULT_BACK
	baker.add_child(changing)
	await baker.batch_baked
	var fixed_uv := fixed.get_front_uv_rect()
	for i in 10:
		data.value = i + 3
		changing.refresh_layout()
		await baker.batch_baked
		await _wait_for_deferred_calls()
		expect(baker.get_cached_face_count() == 3, "Keep two live fronts and the shared back above budget.")
		expect(baker.get_page_count() == 1, "Refreshing one card should reuse released slots.")
		expect(fixed.get_front_uv_rect() == fixed_uv and changing.get_front_uv_rect() != fixed_uv,
			"Eviction must leave another card's UVs intact.")

	var custom := fixed.get_card_material()
	var shared := changing.get_card_material()
	var texture := weakref(shared.get_shader_parameter("front_atlas_texture")) as WeakRef
	fixed.free()
	changing.free()
	expect(baker.trim_cache() == 0, "Materials retained outside a mesh should protect their faces.")
	custom = null
	await _wait_for_deferred_calls()
	expect(baker.get_cached_face_count() == 2, "Cleanup after mesh removal should free only the unused front.")
	shared = null
	expect(baker.trim_cache() == 2 and baker.get_page_count() == 0, "The shared material cache must not pin textures.")
	expect(texture.get_ref() == null, "Releasing the final slot should free the atlas texture.")
	baker.queue_free()
	await get_tree().process_frame


func _teardown_and_deck_prebake() -> void:
	var root := Node3D.new()
	add_child(root)

	var baker := CardAtlasBaker.new()
	root.add_child(baker)

	# Freeing a card while a bake is queued must not error.
	var doomed := CardMesh3D.new()
	doomed.atlas_baker = baker
	root.add_child(doomed)
	doomed.queue_free()
	await baker.batch_baked
	expect(baker.get_child_count(true) == 0, "Baker should finish cleanly even if requester was freed.")

	# bake_deck() pre-warms the cache so subsequent CardMesh3D nodes resolve immediately.
	var deck := CardDeck.new()
	for v in [2, 3, 4]:
		var res := StandardCardResource.new()
		res.definition_id = StringName("prebake_%d" % v)
		res.value = v
		deck.cards.append(res)

	await baker.bake_deck(deck)
	var prewarmed := CardMesh3D.new(deck.cards[0])
	prewarmed.atlas_baker = baker
	root.add_child(prewarmed)
	expect(prewarmed.is_baked(), "Pre-warmed deck cards should resolve synchronously from cache in _ready().")

	# Packing a CardMesh3D must not serialize its generated mesh or material_override.
	var packed := PackedScene.new()
	packed.pack(prewarmed)
	var state := packed.get_state()
	var serialized_props: Array[String] = []
	for p_i in state.get_node_property_count(0):
		serialized_props.append(state.get_node_property_name(0, p_i))
	expect("mesh" not in serialized_props and "material_override" not in serialized_props,
		"CardMesh3D must not serialize generated mesh or material_override into scenes.")

	root.queue_free()
	await get_tree().process_frame
