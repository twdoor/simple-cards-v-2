## Procedural rounded-card prism mesh builder with static mesh caching.
## Produces a single-surface ArrayMesh where vertex COLOR.r identifies the region:
## 0.0 = front face, 0.5 = back face, 1.0 = edge rim.
@tool
class_name CardMeshGeometry extends RefCounted

enum CardOrientation { VERTICAL, HORIZONTAL }

static var _cache: Dictionary[String, ArrayMesh] = {}


static func clear_cache() -> void:
	_cache.clear()


static func get_cached_count() -> int:
	return _cache.size()


static func get_or_build(
	card_size: Vector2,
	thickness: float,
	corner_radius: float,
	corner_segments: int = 5,
	orientation: CardOrientation = CardOrientation.VERTICAL
) -> ArrayMesh:
	var width := maxf(card_size.x, 0.001)
	var height := maxf(card_size.y, 0.001)
	var safe_thickness := maxf(thickness, 0.0)
	var max_r := minf(width, height) * 0.495
	var r := clampf(corner_radius, 0.0, max_r)
	var segs := maxi(corner_segments, 1) if r > 0.0001 else 1

	var key := "%.4f_%.4f_%.4f_%.4f_%d_%d" % [width, height, safe_thickness, r, segs, int(orientation)]
	if _cache.has(key):
		return _cache[key]

	var hw := width * 0.5
	var hh := height * 0.5
	var hz := safe_thickness * 0.5

	# Counter-clockwise perimeter in XY plane (viewed from +Z).
	var ring: Array[Vector2] = []
	if r <= 0.0001:
		ring = [
			Vector2(hw, hh),
			Vector2(-hw, hh),
			Vector2(-hw, -hh),
			Vector2(hw, -hh),
		]
	else:
		var corners := [
			{ "center": Vector2(hw - r, hh - r), "a0": 0.0, "a1": PI * 0.5 },
			{ "center": Vector2(-hw + r, hh - r), "a0": PI * 0.5, "a1": PI },
			{ "center": Vector2(-hw + r, -hh + r), "a0": PI, "a1": PI * 1.5 },
			{ "center": Vector2(hw - r, -hh + r), "a0": PI * 1.5, "a1": TAU },
		]
		for c in corners:
			var center: Vector2 = c.center
			var a0: float = c.a0
			var a1: float = c.a1
			for s in range(segs + 1):
				var angle := lerpf(a0, a1, float(s) / float(segs))
				ring.append(center + Vector2(cos(angle), sin(angle)) * r)

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var n := ring.size()
	var front_color := Color(0.0, 0.0, 0.0, 1.0)
	var back_color := Color(0.5, 0.0, 0.0, 1.0)
	var edge_color := Color(1.0, 0.0, 0.0, 1.0)

	var front_uv := func(p: Vector2) -> Vector2:
		return Vector2((p.x + hw) / width, (hh - p.y) / height)
	var back_uv := func(p: Vector2) -> Vector2:
		# Flip X so the back layout reads left-to-right when viewed from behind.
		return Vector2((hw - p.x) / width, (hh - p.y) / height)

	var basis := Basis.IDENTITY if orientation == CardOrientation.VERTICAL else Basis(Vector3.RIGHT, -PI * 0.5)

	# 1. Front face (+Z in vertical, +Y in horizontal).
	var front_n := basis * Vector3.BACK
	var front_center := basis * Vector3(0.0, 0.0, hz)
	var center_uv := Vector2(0.5, 0.5)
	for i in n:
		var p0 := ring[i]
		var p1 := ring[(i + 1) % n]
		_push_tri(
			st,
			front_center, basis * Vector3(p0.x, p0.y, hz), basis * Vector3(p1.x, p1.y, hz),
			front_n, front_n, front_n,
			center_uv, front_uv.call(p0), front_uv.call(p1),
			front_color
		)

	# 2. Back face (-Z in vertical, -Y in horizontal).
	var back_n := basis * Vector3.FORWARD
	var back_center := basis * Vector3(0.0, 0.0, -hz)
	for i in n:
		var p0 := ring[i]
		var p1 := ring[(i + 1) % n]
		_push_tri(
			st,
			back_center, basis * Vector3(p1.x, p1.y, -hz), basis * Vector3(p0.x, p0.y, -hz),
			back_n, back_n, back_n,
			center_uv, back_uv.call(p1), back_uv.call(p0),
			back_color
		)

	# 3. Edge rim strip around the perimeter when thickness > 0.
	if hz > 0.0:
		for i in n:
			var p0 := ring[i]
			var p1 := ring[(i + 1) % n]
			var edge_dir := (p1 - p0).normalized()
			var out_n := basis * Vector3(edge_dir.y, -edge_dir.x, 0.0)
			var f0 := basis * Vector3(p0.x, p0.y, hz)
			var f1 := basis * Vector3(p1.x, p1.y, hz)
			var b0 := basis * Vector3(p0.x, p0.y, -hz)
			var b1 := basis * Vector3(p1.x, p1.y, -hz)
			_push_tri(st, f0, b0, b1, out_n, out_n, out_n, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, edge_color)
			_push_tri(st, f0, b1, f1, out_n, out_n, out_n, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, edge_color)

	var built := st.commit()
	_cache[key] = built
	return built


static func _push_tri(
	st: SurfaceTool,
	v0: Vector3, v1: Vector3, v2: Vector3,
	n0: Vector3, n1: Vector3, n2: Vector3,
	uv0: Vector2, uv1: Vector2, uv2: Vector2,
	col: Color
) -> void:
	# Emit clockwise winding (v0, v2, v1) to match Godot's front-face convention.
	st.set_color(col)
	st.set_normal(n0)
	st.set_uv(uv0)
	st.add_vertex(v0)

	st.set_color(col)
	st.set_normal(n2)
	st.set_uv(uv2)
	st.add_vertex(v2)

	st.set_color(col)
	st.set_normal(n1)
	st.set_uv(uv1)
	st.add_vertex(v1)
