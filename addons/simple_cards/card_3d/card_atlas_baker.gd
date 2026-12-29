## Shared offscreen baker and multi-page texture atlas for [CardMesh3D].
##
## Renders existing [CardLayout] scenes in a temporary grid [SubViewport], packs the
## results into shared [ImageTexture] atlas pages, and immediately frees all temporary
## viewports and layout nodes. Requests made in the same frame are automatically
## coalesced into a single batch bake.
class_name CardAtlasBaker extends Node

## Emitted after a queued batch finishes baking.
signal batch_baked(baked_count: int, duration_ms: float)
## Emitted after [method clear_cache] discards queued and in-flight requests.
signal cache_cleared

const SHADER_NEAREST := preload("res://addons/simple_cards/card_3d/shaders/card_face_3d_nearest.gdshader")
const SHADER_LINEAR := preload("res://addons/simple_cards/card_3d/shaders/card_face_3d_linear.gdshader")
const DEFAULT_LOGICAL_SIZE := Vector2i(80, 112)
const DEFAULT_MAX_TEXTURE_SIZE := 2048
const MAX_TEXTURE_SIZE := 4096


## Fit a single face inside the usable pixels without changing its logical aspect ratio.
static func _fit_render_scale(logical_size: Vector2i, requested: float, available: Vector2i) -> float:
	return minf(requested, minf(
		float(available.x) / maxi(1, logical_size.x),
		float(available.y) / maxi(1, logical_size.y)))


## One atlas texture page holding a grid of uniformly sized baked card faces.
class AtlasPage extends RefCounted:
	var bucket_key: String
	var logical_size: Vector2i
	var render_scale: float
	var cols: int
	var rows: int
	var capacity: int
	var cell_px: Vector2i
	var padding: int
	var stride_px: Vector2i
	var atlas_size: Vector2i
	var used_slots: int = 0
	var image: Image
	var texture: ImageTexture
	var slot_pixels: Array[Rect2i] = []
	var slot_uvs: Array[Vector4] = []
	var _free_slots: Array[int] = []

	func _init(
		p_bucket_key: String,
		p_logical_size: Vector2i,
		p_render_scale: float,
		p_cols: int,
		p_rows: int,
		p_padding: int,
		p_max_size: int = DEFAULT_MAX_TEXTURE_SIZE
	) -> void:
		bucket_key = p_bucket_key
		logical_size = p_logical_size
		var limit := clampi(p_max_size, 64, MAX_TEXTURE_SIZE)
		padding = clampi(p_padding, 0, 16)
		var available := Vector2i.ONE * (limit - 2 * padding)
		render_scale = CardAtlasBaker._fit_render_scale(logical_size, p_render_scale, available)
		cell_px = Vector2i((Vector2(logical_size) * render_scale).round()).max(Vector2i(2, 2))
		stride_px = cell_px + Vector2i(padding * 2, padding * 2)
		cols = mini(clampi(p_cols, 1, 16), limit / stride_px.x)
		rows = mini(clampi(p_rows, 1, 16), limit / stride_px.y)
		capacity = cols * rows
		atlas_size = Vector2i(cols * stride_px.x, rows * stride_px.y)
		image = Image.create_empty(atlas_size.x, atlas_size.y, false, Image.FORMAT_RGBA8)

		for slot in capacity:
			var col := slot % cols
			var row := slot / cols
			var px_rect := Rect2i(
				col * stride_px.x + padding,
				row * stride_px.y + padding,
				cell_px.x,
				cell_px.y
			)
			slot_pixels.append(px_rect)
			# Half-texel inset keeps linear/mipmap sampling inside the cell at UV 0 and 1.
			slot_uvs.append(Vector4(
				(float(px_rect.position.x) + 0.5) / float(atlas_size.x),
				(float(px_rect.position.y) + 0.5) / float(atlas_size.y),
				maxf(float(px_rect.size.x) - 1.0, 1.0) / float(atlas_size.x),
				maxf(float(px_rect.size.y) - 1.0, 1.0) / float(atlas_size.y)
			))

	func has_free_slot() -> bool:
		return used_slots < capacity

	func allocate_slot() -> int:
		if used_slots >= capacity:
			return -1
		var slot: int = _free_slots.pop_back() if not _free_slots.is_empty() else used_slots
		used_slots += 1
		return slot

	func _release_slot(slot: int) -> void:
		_free_slots.append(slot)
		used_slots -= 1

	func upload() -> void:
		if DisplayServer.get_name() == "headless":
			if not texture:
				texture = ImageTexture.create_from_image(image)
			return
		image.generate_mipmaps()
		if not texture:
			texture = ImageTexture.create_from_image(image)
		else:
			texture.update(image)


## Reference to a single baked card face inside an [AtlasPage].
class AtlasEntry extends RefCounted:
	var _baker: CardAtlasBaker
	var key: String
	var page: AtlasPage
	var slot: int
	var uv_rect: Vector4
	var logical_size: Vector2i
	## Detected rounded corner radius divided by cell width (0 for square corners).
	var corner_radius_ratio: float = 0.0

	func _notification(what: int) -> void:
		# A rebake at a different resolution may replace the cache entry while
		# another mesh still displays this slot. Release it only after the last user.
		if what == NOTIFICATION_PREDELETE and is_instance_valid(_baker):
			_baker._release_slot(page, slot)


## Maximum width and height in pixels of new atlas pages and temporary captures.
## Set before baking. Large batches use multiple captures. A face that cannot fit
## by itself is scaled down uniformly, including room for [member cell_padding].
@export_range(64, 4096, 1, "suffix:px") var max_texture_size: int = DEFAULT_MAX_TEXTURE_SIZE:
	set(value):
		max_texture_size = clampi(value, 64, MAX_TEXTURE_SIZE)
## Maximum grid columns per atlas page.
@export_range(1, 16, 1) var page_columns: int = 8
## Maximum grid rows per atlas page.
@export_range(1, 16, 1) var page_rows: int = 8
## Pixel gutter around each cell to prevent UV and mipmap bleed.
@export_range(0, 16, 1) var cell_padding: int = 2
## Soft limit across all atlas pages. After baking, discard least recently used faces
## until within budget. Live entries and materials keep their slots. Zero disables automatic trimming.
@export_range(0, 4096, 1, "or_greater") var max_cached_faces: int = 128:
	set(value):
		max_cached_faces = maxi(0, value)
		_schedule_cache_trim()

## Duration of the most recent batch bake in milliseconds.
var last_bake_ms: float = 0.0

var _pages_by_bucket: Dictionary[String, Array] = {}
var _entries: Dictionary[String, AtlasEntry] = {}
var _materials: Dictionary[String, WeakRef] = {}
var _trim_scheduled := false
var _pending: Dictionary[String, Dictionary] = {}
var _in_flight: Dictionary[String, Dictionary] = {}
var _flush_scheduled: bool = false
var _flushing: bool = false
var _bake_generation: int = 0


## Builds a deterministic cache key for a baked face configuration.
static func make_face_key(
	layout_id: StringName,
	resource: CardResource,
	render_scale: float = 2.0,
	bake_2d_shaders: bool = false
) -> String:
	var scale_key := "%.2f" % clampf(render_scale, 0.25, 4.0)
	if not resource:
		return "%s|%s|%d|null" % [String(layout_id), scale_key, int(bake_2d_shaders)]
	var def_id := String(resource.get_definition_id())
	var snap := JSON.stringify(resource.to_snapshot_data())
	return "%s|%s|%d|%s|%s" % [String(layout_id), scale_key, int(bake_2d_shaders), def_id, snap]


## Returns the cached [AtlasEntry] for a face, or [code]null[/code] if not yet baked.
func get_cached_face(
	layout_id: StringName,
	resource: CardResource,
	render_scale: float = 2.0,
	bake_2d_shaders: bool = false
) -> AtlasEntry:
	var key := make_face_key(layout_id, resource, render_scale, bake_2d_shaders)
	return _lookup_face(key)


func _lookup_face(key: String) -> AtlasEntry:
	var entry: AtlasEntry = _entries.get(key, null)
	if entry:
		# Dictionary iteration follows insertion order. Move hits to the newest end.
		_entries.erase(key)
		_entries[key] = entry
	return entry


## Queues a face for baking and invokes [param callback] with the resulting [AtlasEntry].
## If already cached and [param force_rebake] is [code]false[/code], invokes [param callback]
## immediately. Multiple requests in the same frame coalesce into one batch bake.
## Cancelled requests skip the callback. Listen for [signal cache_cleared] to handle cancellation.
func request_face(
	layout_id: StringName,
	resource: CardResource,
	render_scale: float = 2.0,
	bake_2d_shaders: bool = false,
	callback: Callable = Callable(),
	force_rebake: bool = false
) -> AtlasEntry:
	var safe_scale := clampf(render_scale, 0.25, 4.0)
	var key := make_face_key(layout_id, resource, safe_scale, bake_2d_shaders)
	var existing := _lookup_face(key)
	if existing and not force_rebake:
		if callback.is_valid():
			callback.call(existing)
		_schedule_cache_trim()
		return existing

	# Join the current capture. A forced refresh needs a new capture of the resource.
	if not force_rebake and _in_flight.has(key):
		if callback.is_valid():
			_in_flight[key].callbacks.append(callback)
		return null

	if _pending.has(key):
		var pending_req: Dictionary = _pending[key]
		if force_rebake:
			pending_req.force_rebake = true
			pending_req.resource = resource
		if callback.is_valid():
			pending_req.callbacks.append(callback)
	else:
		var callbacks: Array[Callable] = []
		if callback.is_valid():
			callbacks.append(callback)
		_pending[key] = {
			"key": key,
			"layout_id": layout_id,
			"resource": resource,
			"render_scale": safe_scale,
			"bake_2d_shaders": bake_2d_shaders,
			"force_rebake": force_rebake,
			"callbacks": callbacks,
		}

	_schedule_flush()
	return null


## Pre-bakes the fronts and backs of a [CardDeck]. Returns [code]false[/code]
## if the deck is missing or [method clear_cache] cancels the bake.
func bake_deck(
	deck: CardDeck,
	front_layout: StringName = &"",
	back_layout: StringName = &"",
	render_scale: float = 2.0,
	bake_2d_shaders: bool = false,
	back_uses_card_data: bool = false
) -> bool:
	if not deck:
		return false
	var requests: Array[Dictionary] = []
	var default_front: StringName = front_layout if not front_layout.is_empty() else CardGlobal.def_front_layout
	var default_back: StringName = back_layout if not back_layout.is_empty() else CardGlobal.def_back_layout
	requests.append({
		"layout_id": CardGlobal.resolve_layout_id(default_back, CardGlobal.def_back_layout),
		"resource": null,
		"render_scale": render_scale,
		"bake_2d_shaders": bake_2d_shaders,
	})
	for resource in deck.cards:
		var req_front := default_front
		if resource and not resource.front_layout_name.is_empty() and CardGlobal.has_layout(resource.front_layout_name):
			req_front = resource.front_layout_name
		var req_back := default_back
		if resource and not resource.back_layout_name.is_empty() and CardGlobal.has_layout(resource.back_layout_name):
			req_back = resource.back_layout_name
		requests.append({
			"layout_id": CardGlobal.resolve_layout_id(req_front, CardGlobal.def_front_layout),
			"resource": resource,
			"render_scale": render_scale,
			"bake_2d_shaders": bake_2d_shaders,
		})
		if back_uses_card_data or req_back != default_back:
			requests.append({
				"layout_id": CardGlobal.resolve_layout_id(req_back, CardGlobal.def_back_layout),
				"resource": resource if back_uses_card_data else null,
				"render_scale": render_scale,
				"bake_2d_shaders": bake_2d_shaders,
			})
	return await bake_faces(requests)


## Pre-bakes an explicit list of face dictionaries:
## [code]{ "layout_id": StringName, "resource": CardResource, "render_scale": float, "bake_2d_shaders": bool }[/code].
## Returns [code]true[/code] when ready or [code]false[/code] if the cache was cleared.
func bake_faces(requests: Array[Dictionary]) -> bool:
	if requests.is_empty():
		return true
	var remaining := [0]
	var waiter := _BatchWaiter.new()
	for req in requests:
		var layout_id: StringName = req.get("layout_id", CardGlobal.def_front_layout)
		var res: CardResource = req.get("resource", null)
		var scale: float = req.get("render_scale", 2.0)
		var bake_shaders: bool = req.get("bake_2d_shaders", false)
		var force: bool = req.get("force_rebake", false)
		if not force and get_cached_face(layout_id, res, scale, bake_shaders) != null:
			continue
		remaining[0] += 1
		request_face(layout_id, res, scale, bake_shaders, func(_entry: AtlasEntry) -> void:
			remaining[0] -= 1
			if remaining[0] <= 0:
				waiter.finish()
		, force)
	if remaining[0] > 0:
		cache_cleared.connect(waiter.finish)
		await waiter.done
		cache_cleared.disconnect(waiter.finish)
	return remaining[0] == 0


## Returns a shared [ShaderMaterial] for a baked front/back pair and appearance settings.
func get_shared_material(
	front: AtlasEntry,
	back: AtlasEntry,
	use_linear_filter: bool,
	edge_color: Color,
	roughness: float,
	metallic: float,
	alpha_scissor: float,
	solid_faces: bool = true
) -> ShaderMaterial:
	var key := "%d:%d|%d:%d|%d|%d|%s|%.3f|%.3f|%.3f" % [
		front.page.get_instance_id(), front.slot,
		back.page.get_instance_id(), back.slot,
		int(use_linear_filter),
		int(solid_faces),
		edge_color.to_html(true),
		roughness,
		metallic,
		alpha_scissor,
	]
	if _materials.has(key):
		var existing := _materials[key].get_ref() as ShaderMaterial
		if existing:
			return existing

	var mat := ShaderMaterial.new()
	mat.shader = SHADER_LINEAR if use_linear_filter else SHADER_NEAREST
	mat.set_shader_parameter("front_atlas_texture", front.page.texture)
	mat.set_shader_parameter("back_atlas_texture", back.page.texture)
	mat.set_shader_parameter("front_uv_rect", front.uv_rect)
	mat.set_shader_parameter("back_uv_rect", back.uv_rect)
	mat.set_shader_parameter("edge_color", edge_color)
	mat.set_shader_parameter("roughness_value", roughness)
	mat.set_shader_parameter("metallic_value", metallic)
	mat.set_shader_parameter("alpha_scissor", alpha_scissor)
	mat.set_shader_parameter("solid_faces", solid_faces)
	# Materials may outlive their mesh or remain visible while replacement faces bake.
	mat.set_meta(&"_simple_cards_faces", [front, back])
	_materials[key] = weakref(mat)
	_schedule_cache_trim()
	return mat


## Returns total number of allocated atlas pages across all size/scale buckets.
func get_page_count() -> int:
	var total := 0
	for pages in _pages_by_bucket.values():
		total += pages.size()
	return total


## Returns total number of unique baked faces currently cached.
func get_cached_face_count() -> int:
	return _entries.size()


## Frees unused faces in least-recently-used order and drops empty atlas pages.
## Returns the number of faces removed. By default, also removes unused pre-baked faces.
## Keep an [AtlasEntry] reference while using its texture and UVs directly.
func trim_cache(keep_faces: int = 0) -> int:
	for key in _materials.keys():
		if not _materials[key].get_ref():
			_materials.erase(key)

	var before := _entries.size()
	for key in _entries.keys():
		if _entries.size() <= keep_faces:
			break
		if _pending.has(key) or _in_flight.has(key):
			continue
		var entry: AtlasEntry = _entries[key]
		# Only the cache and this local variable may own the entry.
		if entry.get_reference_count() != 2:
			continue
		_entries.erase(key)
	return before - _entries.size()


func _release_slot(page: AtlasPage, slot: int) -> void:
	page._release_slot(slot)
	if page.used_slots == 0 and _pages_by_bucket.has(page.bucket_key):
		var pages := _pages_by_bucket[page.bucket_key]
		pages.erase(page)
		if pages.is_empty():
			_pages_by_bucket.erase(page.bucket_key)


func _schedule_cache_trim() -> void:
	if _trim_scheduled or max_cached_faces == 0:
		return
	if _entries.size() <= max_cached_faces and _materials.size() <= max_cached_faces:
		return
	_trim_scheduled = true
	_trim_to_budget.call_deferred()


func _trim_to_budget() -> void:
	_trim_scheduled = false
	if max_cached_faces > 0:
		trim_cache(max_cached_faces)


## Clears the cache and cancels outstanding requests. Waiting [method bake_faces]
## and [method bake_deck] calls return [code]false[/code]. Use [method trim_cache]
## to release unused faces without interrupting active captures.
func clear_cache() -> void:
	_bake_generation += 1
	_pending.clear()
	_in_flight.clear()
	_entries.clear()
	_materials.clear()
	_pages_by_bucket.clear()
	_flush_scheduled = false
	_flushing = false
	cache_cleared.emit()


func _enter_tree() -> void:
	if not _pending.is_empty():
		_schedule_flush()


func _schedule_flush() -> void:
	if _flush_scheduled or _flushing or not is_inside_tree():
		return
	_flush_scheduled = true
	_flush_pending.call_deferred()


func _flush_pending() -> void:
	_flush_scheduled = false
	if _flushing or _pending.is_empty() or not is_inside_tree():
		return

	_flushing = true
	var gen := _bake_generation
	var t0 := Time.get_ticks_usec()

	_in_flight = _pending
	_pending = {}

	# Measure each layout once. Instantiate duplicates only for the current capture.
	var sizes: Dictionary[StringName, Vector2i] = {}
	var buckets: Dictionary[String, Array] = {}
	var baked_entries: Array[Dictionary] = []
	var grid := Vector2i(page_columns, page_rows)
	var padding := clampi(cell_padding, 0, 16)
	var limit := max_texture_size

	for key in _in_flight:
		var req: Dictionary = _in_flight[key]
		var layout: CardLayout
		if not sizes.has(req.layout_id):
			layout = CardGlobal.create_layout(req.layout_id)
			if not layout:
				continue
			sizes[req.layout_id] = _resolve_logical_size(layout)
		var logical_size := sizes[req.layout_id]
		var bucket_key := "%dx%d|%.2f|%d|%d|%d|%s" % [
			logical_size.x, logical_size.y, req.render_scale, int(req.bake_2d_shaders),
			limit, padding, grid
		]
		if not buckets.has(bucket_key):
			buckets[bucket_key] = []
		buckets[bucket_key].append({"req": req, "layout": layout, "logical_size": logical_size})

	for bucket_key in buckets:
		var targets: Array[Dictionary] = []
		var items: Array = buckets[bucket_key]
		for i in items.size():
			var item: Dictionary = items[i]
			var req: Dictionary = item.req
			var entry: AtlasEntry = _entries.get(req.key, null)
			if not entry or entry.page.bucket_key != bucket_key:
				var page := _get_or_create_page(bucket_key, item.logical_size, req.render_scale, grid, padding, limit)
				entry = AtlasEntry.new()
				entry._baker = self
				entry.key = req.key
				entry.page = page
				entry.slot = page.allocate_slot()
				entry.uv_rect = page.slot_uvs[entry.slot]
				entry.logical_size = item.logical_size
			if not item.layout:
				item.layout = CardGlobal.create_layout(req.layout_id)
			targets.append({"item": item, "entry": entry})
			if targets.size() == entry.page.capacity or i == items.size() - 1:
				var results := await _capture_grid(targets, gen, limit)
				if gen != _bake_generation or not is_inside_tree():
					_free_unparented_layouts(buckets)
					return
				baked_entries.append_array(results)
				targets.clear()

	# Publish only after all pages are uploaded, before any callback can request a face.
	for item in baked_entries:
		_entries[item.entry.key] = item.entry
	_in_flight.clear()
	last_bake_ms = float(Time.get_ticks_usec() - t0) / 1000.0
	_flushing = false

	for item in baked_entries:
		var entry: AtlasEntry = item.entry
		var callbacks: Array = item.callbacks
		for cb in callbacks:
			if gen != _bake_generation:
				return
			if cb.is_valid():
				cb.call(entry)

	if gen != _bake_generation:
		return
	# Wait until this batch's temporary references have gone out of scope.
	_schedule_cache_trim()
	batch_baked.emit(baked_entries.size(), last_bake_ms)

	# Drain any requests that arrived while awaiting render frames.
	if not _pending.is_empty() and is_inside_tree():
		_schedule_flush()


func _capture_grid(targets: Array[Dictionary], gen: int, limit: int) -> Array[Dictionary]:
	# The page's fitted grid bounds both dimensions, including the last partial row.
	var grid: AtlasPage = targets[0].entry.page
	var count := targets.size()
	var grid_cols := mini(count, grid.cols)
	var grid_rows := ceili(float(count) / grid_cols)
	var cell_px := grid.cell_px
	var pad := grid.padding
	var stride_px := grid.stride_px
	var logical_size := grid.logical_size
	var render_scale := grid.render_scale
	var vp_size := Vector2i(grid_cols * stride_px.x, grid_rows * stride_px.y)

	var viewport := SubViewport.new()
	viewport.name = "CardAtlasBakerViewport"
	viewport.size = vp_size
	viewport.disable_3d = true
	viewport.transparent_bg = true
	viewport.gui_disable_input = true
	viewport.handle_input_locally = false
	viewport.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(viewport, false, Node.INTERNAL_MODE_BACK)

	var root := Control.new()
	root.size = Vector2(vp_size)
	viewport.add_child(root)

	var has_viewport_layout := false
	for i in count:
		var t := targets[i]
		var layout: CardLayout = t.item.layout
		var req: Dictionary = t.item.req
		var col := i % grid_cols
		var row := i / grid_cols
		var origin := Vector2i(col * stride_px.x + pad, row * stride_px.y + pad)

		var holder := Control.new()
		holder.position = Vector2(origin)
		holder.scale = Vector2(render_scale, render_scale)
		holder.size = Vector2(logical_size)
		holder.clip_contents = true
		root.add_child(holder)

		if layout.has_method("set_capture_size_limit"):
			layout.call("set_capture_size_limit", limit)
		holder.add_child(layout)
		layout.setup(null, req.resource)
		layout.size = Vector2(logical_size)
		layout.position = Vector2.ZERO

		if _is_viewport_layout(layout):
			has_viewport_layout = true
			if not req.bake_2d_shaders:
				var stack = layout.get("shader_stack")
				if stack is Array:
					for s_i in stack.size():
						layout.call("set_shader_enabled", s_i, false)
			layout.set("render_scale", render_scale)
			layout.set("live_source", false)
			layout.set("live_effects", false)

	var is_headless := DisplayServer.get_name() == "headless"
	# Wake immediately on cancellation so teardown can release the viewport and
	# any layouts for later buckets before the baker itself is freed.
	var frame := get_tree().process_frame if is_headless else RenderingServer.frame_post_draw
	var wait_frames := 3 if has_viewport_layout and not is_headless else 1
	for _f in wait_frames:
		var waiter := _BatchWaiter.new()
		cache_cleared.connect(waiter.finish)
		frame.connect(waiter.finish, CONNECT_ONE_SHOT)
		await waiter.done
		cache_cleared.disconnect(waiter.finish)
		if gen != _bake_generation or not is_inside_tree():
			if frame.is_connected(waiter.finish):
				frame.disconnect(waiter.finish)
			break

	var results: Array[Dictionary] = []
	if gen == _bake_generation and is_inside_tree():
		var touched_pages: Dictionary[AtlasPage, bool] = {}
		var rendered: Image = null
		if not is_headless:
			rendered = viewport.get_texture().get_image()
		for i in count:
			var t := targets[i]
			var page: AtlasPage = t.entry.page
			touched_pages[page] = true
			var dst_rect: Rect2i = page.slot_pixels[t.entry.slot]
			if rendered:
				var col := i % grid_cols
				var row := i / grid_cols
				var src_rect := Rect2i(
					col * stride_px.x + pad,
					row * stride_px.y + pad,
					cell_px.x,
					cell_px.y
				)
				page.image.blit_rect(rendered, src_rect, dst_rect.position)
				t.entry.corner_radius_ratio = detect_corner_radius_ratio(rendered, src_rect)
				extrude_cell_padding(page.image, dst_rect, page.padding)
			results.append({
				"entry": t.entry,
				"callbacks": t.item.req.callbacks,
			})
		for page in touched_pages:
			page.upload()

	if is_instance_valid(viewport):
		if viewport.get_parent() == self and viewport.is_inside_tree():
			remove_child(viewport)
		viewport.queue_free()

	return results


func _get_or_create_page(
	bucket_key: String, logical_size: Vector2i, render_scale: float,
	grid: Vector2i, padding: int, limit: int
) -> AtlasPage:
	if not _pages_by_bucket.has(bucket_key):
		_pages_by_bucket[bucket_key] = []
	var pages: Array = _pages_by_bucket[bucket_key]
	for candidate: AtlasPage in pages:
		if candidate.has_free_slot():
			return candidate
	var page := AtlasPage.new(bucket_key, logical_size, render_scale, grid.x, grid.y, padding, limit)
	pages.append(page)
	return page


static func _resolve_logical_size(layout: CardLayout) -> Vector2i:
	if layout.card_size != Vector2i.ZERO:
		return layout.card_size
	if layout.size.x > 0.0 and layout.size.y > 0.0:
		return Vector2i(layout.size.round())
	return DEFAULT_LOGICAL_SIZE


static func _is_viewport_layout(layout: CardLayout) -> bool:
	return layout.has_node("SubViewport") and layout.has_method("set_shader_enabled")


## Estimates a baked face's rounded corner radius as a fraction of its cell width
## by probing alpha along the 45-degree corner diagonals.
static func detect_corner_radius_ratio(img: Image, rect: Rect2i) -> float:
	var w := rect.size.x
	var h := rect.size.y
	if w < 4 or h < 4:
		return 0.0
	var max_diag := mini(w, h) / 2
	var factor := 1.0 - 1.0 / sqrt(2.0) # ~0.2928932
	var corners := [
		[Vector2i(rect.position.x, rect.position.y), Vector2i(1, 1)],
		[Vector2i(rect.end.x - 1, rect.position.y), Vector2i(-1, 1)],
		[Vector2i(rect.position.x, rect.end.y - 1), Vector2i(1, -1)],
		[Vector2i(rect.end.x - 1, rect.end.y - 1), Vector2i(-1, -1)],
	]
	var max_radius_px := 0.0
	for corner in corners:
		var start: Vector2i = corner[0]
		var step: Vector2i = corner[1]
		var prev_alpha := 0.0
		for d in max_diag:
			var p := start + step * d
			var a := img.get_pixel(p.x, p.y).a
			if a >= 0.5:
				if d == 0:
					break
				var frac := (0.5 - prev_alpha) / maxf(a - prev_alpha, 0.0001)
				var exact_d := float(d - 1) + clampf(frac, 0.0, 1.0)
				# Slight 0.5px inward nudge keeps the rounded prism cleanly inside the border.
				var radius_px := exact_d / factor + 0.5
				max_radius_px = maxf(max_radius_px, radius_px)
				break
			prev_alpha = a
	return clampf(max_radius_px / float(w), 0.0, 0.49)


## Copies a cell's outermost pixels across its padding gutter so linear and mipmap
## filtering at UV 0 and 1 never blends with transparent background pixels.
static func extrude_cell_padding(img: Image, rect: Rect2i, pad: int) -> void:
	if pad <= 0:
		return
	var left := rect.position.x
	var top := rect.position.y
	var right := rect.end.x - 1
	var bottom := rect.end.y - 1
	var w := rect.size.x
	var h := rect.size.y

	for p in range(1, pad + 1):
		img.blit_rect(img, Rect2i(left, top, w, 1), Vector2i(left, top - p))
		img.blit_rect(img, Rect2i(left, bottom, w, 1), Vector2i(left, bottom + p))
	for p in range(1, pad + 1):
		img.blit_rect(img, Rect2i(left, top - pad, 1, h + pad * 2), Vector2i(left - p, top - pad))
		img.blit_rect(img, Rect2i(right, top - pad, 1, h + pad * 2), Vector2i(right + p, top - pad))


static func _free_unparented_layouts(buckets: Dictionary[String, Array]) -> void:
	for items in buckets.values():
		for item in items:
			if is_instance_valid(item.layout) and not item.layout.get_parent():
				item.layout.free()


func _exit_tree() -> void:
	clear_cache()


class _BatchWaiter extends RefCounted:
	signal done
	var _finished := false

	func finish() -> void:
		if _finished:
			return
		_finished = true
		done.emit()
