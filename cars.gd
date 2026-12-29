extends RefCounted
## Builds every vehicle as one mesh. car.gdshader paints glass, lights and trim onto it
## from the coordinates stored here: UV and UV2.x say where on the part, UV2.y which part.

enum {SHELL, CABIN, NOSE, TAIL, WHEEL, TRIM, PAINTED, CARGO}
enum {BMW, SEDAN, SUV, VAN, TRUCK}

const WHEEL_RADIUS := 0.34
const ARCH := 0.4

## size: the collision box. axles: front and rear z.
## body: z, half width, shoulder height, height along the middle; nose (-z) to tail.
## cabin: base y, roof y, then z of the windscreen base, its top, the rear glass top and its
## base, then half width at base and roof. low: height of the sills.
const SPECS := {
	BMW: {"size": Vector3(1.9, 1.44, 4.5), "axles": [-1.4, 1.3], "low": 0.19,
		"body": [[-2.25, 0.76, 0.52, 0.64], [-2.1, 0.86, 0.62, 0.74], [-1.75, 0.92, 0.70, 0.83], [-1.4, 0.945, 0.75, 0.88],
			[-0.8, 0.915, 0.80, 0.94], [0.0, 0.905, 0.82, 0.95], [0.8, 0.92, 0.85, 0.96], [1.3, 0.95, 0.88, 0.98],
			[1.8, 0.93, 0.90, 1.01], [2.12, 0.89, 0.91, 1.05], [2.25, 0.86, 0.88, 1.02]],
		"cabin": [0.88, 1.40, -1.05, -0.15, 0.78, 1.72, 0.85, 0.65]},
	SEDAN: {"size": Vector3(1.84, 1.47, 4.5), "axles": [-1.35, 1.3], "low": 0.21,
		"body": [[-2.25, 0.74, 0.56, 0.68], [-2.05, 0.86, 0.66, 0.78], [-1.35, 0.91, 0.77, 0.91], [-0.8, 0.9, 0.83, 0.97],
			[0.0, 0.9, 0.86, 0.98], [1.3, 0.915, 0.9, 1.02], [2.0, 0.88, 0.92, 1.05], [2.25, 0.83, 0.87, 1.0]],
		"cabin": [0.9, 1.44, -1.15, -0.2, 0.85, 1.7, 0.82, 0.63]},
	SUV: {"size": Vector3(1.9, 1.72, 4.6), "axles": [-1.4, 1.35], "low": 0.32,
		"body": [[-2.3, 0.78, 0.7, 0.86], [-2.1, 0.88, 0.82, 0.98], [-1.4, 0.94, 0.94, 1.08], [-0.8, 0.93, 0.98, 1.12],
			[0.0, 0.93, 1.0, 1.12], [1.35, 0.945, 1.02, 1.13], [2.1, 0.92, 1.03, 1.13], [2.3, 0.88, 1.0, 1.08]],
		"cabin": [1.02, 1.69, -1.05, -0.35, 1.85, 2.2, 0.86, 0.69]},
	VAN: {"size": Vector3(1.96, 2.1, 5.0), "axles": [-1.6, 1.5], "low": 0.28,
		"body": [[-2.5, 0.8, 0.75, 0.92], [-2.3, 0.92, 0.88, 1.04], [-1.6, 0.97, 1.02, 1.15], [0.0, 0.98, 1.06, 1.16],
			[1.5, 0.98, 1.06, 1.16], [2.4, 0.97, 1.06, 1.16], [2.5, 0.95, 1.03, 1.13]],
		"cabin": [1.04, 2.07, -1.95, -1.1, 2.36, 2.46, 0.95, 0.82]},
	TRUCK: {"size": Vector3(2.4, 3.3, 8.4), "axles": [-3.1, 2.4], "low": 0.45,
		"body": [[-4.2, 0.95, 1.0, 1.15], [-4.0, 1.05, 1.15, 1.25], [-3.1, 1.1, 1.2, 1.3], [-2.2, 1.1, 1.2, 1.3]],
		"cabin": [1.15, 2.4, -4.05, -3.6, -2.35, -2.25, 1.05, 0.95]},
}

static var meshes := {}


static func make(kind: int, paint: Color) -> MeshInstance3D:
	if kind not in meshes:
		meshes[kind] = build(kind)
	var material := ShaderMaterial.new()
	material.shader = preload("res://car.gdshader")
	material.set_shader_parameter("paint", paint)
	material.set_shader_parameter("kind", kind)
	var car := MeshInstance3D.new()
	car.mesh = meshes[kind]
	car.material_override = material
	car.extra_cull_margin = 500.0 # the shader moves it sideways
	car.layers = 1 | 4 # 4 is lit by the fill light
	return car


static func build(kind: int) -> Mesh:
	var spec: Dictionary = SPECS[kind]
	var fine := kind == BMW
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	add_body(surface, spec, 0.12 if fine else 0.3)
	add_cabin(surface, spec, 48 if fine else 28)
	for z in spec.axles:
		for side in [-1, 1]:
			add_wheel(surface, Vector3(side * (spec.size.x / 2 - 0.015), WHEEL_RADIUS, z), side, 28 if fine else 14)
	var half: Vector3 = spec.size / 2
	if kind == TRUCK:
		add_box(surface, Vector3(2.4, 2.45, 6.2), Vector3(0, 2.07, 1.1), CARGO)
		add_box(surface, Vector3(1.0, 0.5, 6.4), Vector3(0, 0.65, 0.8), TRIM)
		add_box(surface, Vector3(2.2, 0.16, 0.12), Vector3(0, 0.55, 4.05), TRIM)
	else:
		# Fills the wheel wells and hides the road through them.
		add_box(surface, Vector3(half.x * 1.3, 0.45, spec.size.z - 0.3), Vector3(0, spec.low + 0.24, 0), TRIM)
		for side in [-1, 1]:
			var mirror := Vector3(side * (half.x - 0.05), spec.cabin[0] + 0.13, spec.cabin[2] + 0.45)
			add_pod(surface, Vector3(0.1, 0.065, 0.06), mirror)
			add_box(surface, Vector3(0.12, 0.03, 0.05), mirror - Vector3(side * 0.07, 0.06, 0), TRIM)
	surface.generate_normals()
	surface.index()
	return surface.commit()


## The painted shell: a row of cross-sections from nose to tail, closed with rounded ends.
static func add_body(surface: SurfaceTool, spec: Dictionary, spacing: float) -> void:
	var body: Array = spec.body
	var first: float = body[0][0]
	var last: float = body[-1][0]
	var reach := maxf(-first, last)
	var stations: Array[float] = []
	var z := first
	while z < last - spacing / 2:
		stations.append(z)
		z += spacing
	stations.append(last)
	for axle in spec.axles:
		for i in 11:
			stations.append(axle - (ARCH + 0.002) * cos(i * PI / 10))
	stations = stations.filter(func(at): return at >= first and at <= last)
	stations.sort()

	var rows := []
	for at in stations:
		var shape := sample(body, at)
		var low: float = spec.low
		for axle in spec.axles:
			if absf(at - axle) <= ARCH:
				low = maxf(low, WHEEL_RADIUS + sqrt(ARCH * ARCH - (at - axle) ** 2))
		var half := PackedVector2Array()
		for i in 6: # up the side: tucked in at the sill, fullest at the shoulder
			var up := i / 5.0
			var tuck: float = [0.955, 0.985, 0.978, 0.982, 1.0, 0.985][i]
			half.append(Vector2(shape[0] * tuck, lerpf(minf(low, shape[1] - 0.05), shape[1], up)))
		for i in range(1, 9): # over the top
			var angle := i * PI / 16
			half.append(Vector2(shape[0] * pow(maxf(cos(angle), 0.0), 0.3), shape[1] + (shape[2] - shape[1]) * pow(sin(angle), 0.5)))
		var row := PackedVector3Array()
		for i in half.size():
			row.append(bow(Vector3(-half[i].x, half[i].y, at), reach))
		for i in range(half.size() - 2, -1, -1):
			row.append(bow(Vector3(half[i].x, half[i].y, at), reach))
		rows.append(row)
	add_rows(surface, rows, SHELL, 1)
	add_end(surface, rows[0], NOSE, first, reach)
	add_end(surface, rows[-1], TAIL, last, reach)


## Bends the nose and tail round in plan view.
static func bow(at: Vector3, end: float) -> Vector3:
	var amount := smoothstep(end - 0.7, end, absf(at.z)) * 0.13 * pow(absf(at.x) / 0.9, 2.5)
	return at - Vector3(0, 0, signf(at.z) * amount)


static func add_end(surface: SurfaceTool, rim: PackedVector3Array, part: int, end: float, reach: float) -> void:
	var middle := Vector3(0, (rim[0].y + rim[rim.size() / 2].y) / 2, end)
	var rows := []
	for scale in [1.0, 0.97, 0.75, 0.5, 0.25, 0.001]:
		var row := PackedVector3Array()
		for point in rim:
			var at := Vector3(point.x * scale, lerpf(middle.y, point.y, scale), middle.z)
			at = bow(at, reach)
			# A slight roll of the edge, then the bumper stands proud of the boot lid.
			at.z += signf(middle.z) * ((0.03 if scale < 1.0 else 0.0) + (0.035 * smoothstep(0.72, 0.66, at.y) if scale < 0.9 else 0.0))
			row.append(at)
		row.append(row[0]) # along the bottom
		rows.append(row)
	if part == NOSE:
		rows.reverse()
	add_rows(surface, rows, part, 2 + part)


## The greenhouse: rounded outlines stacked from the waistline to the roof.
static func add_cabin(surface: SurfaceTool, spec: Dictionary, around: int) -> void:
	var c: Array = spec.cabin
	var rows := []
	var coords := []
	for level in [0.0, 0.12, 0.3, 0.5, 0.7, 0.85, 0.95, 1.0, 1.03, 1.05, 1.06]:
		var up := minf(level, 1.0)
		# Past 1 the outline closes over the roof.
		var shrink: float = {1.03: 0.93, 1.05: 0.6, 1.06: 0.001}.get(level, 1.0)
		var lift: float = {1.03: 0.022, 1.05: 0.04, 1.06: 0.045}.get(level, 0.0)
		var belly := sin(up * PI) * 0.045
		var front: float = lerpf(c[2], c[3], up) - belly
		var back: float = lerpf(c[5], c[4], up) + belly
		var width: float = lerpf(c[6], c[7], up) + belly * 0.6
		var row := PackedVector3Array()
		var coord := PackedVector2Array()
		for i in around + 1:
			var angle := i * TAU / around
			var x := signf(sin(angle)) * pow(absf(sin(angle)), 0.3)
			var z := -signf(cos(angle)) * pow(absf(cos(angle)), 0.3)
			var bulge := (1.0 - x * x) * 0.13 * z # the screens curve in plan
			row.append(Vector3(x * width * shrink, lerpf(c[0], c[1], up) + lift, lerpf((front + back) / 2, lerpf(front, back, z / 2 + 0.5) + bulge, shrink)))
			coord.append(Vector2(x, z))
		rows.append(row)
		coords.append(coord)
	add_rows(surface, rows, CABIN, 5, coords)


static func add_wheel(surface: SurfaceTool, at: Vector3, side: int, around: int) -> void:
	# Depth behind the outer face, radius; from the hub out over the tyre.
	var profile := [[0.05, 0.001], [0.035, 0.1], [0.045, 0.235], [0.005, 0.255], [0.0, 0.27], [0.005, 0.31], [0.035, 0.34], [0.26, 0.34]]
	var rows := []
	var coords := []
	for point in profile:
		var row := PackedVector3Array()
		var coord := PackedVector2Array()
		for i in around + 1:
			var turn := Vector2.from_angle(i * TAU / around)
			row.append(at + Vector3(-side * point[0], turn.y * point[1], turn.x * point[1]))
			coord.append(turn * point[1] / 0.255)
		rows.append(row)
		coords.append(coord)
	add_rows(surface, rows, WHEEL, 6, coords, side > 0)


## A rounded box, for door mirrors.
static func add_pod(surface: SurfaceTool, half: Vector3, at: Vector3) -> void:
	var rows := []
	for i in 7:
		var ring := PackedVector3Array()
		var up := -cos(i * PI / 6)
		var reach := pow(maxf(sin(i * PI / 6), 0.001), 0.5)
		for k in 13:
			var turn := Vector2.from_angle(k * TAU / 12)
			ring.append(at + half * Vector3(signf(turn.x) * pow(absf(turn.x), 0.6) * reach, up, signf(turn.y) * pow(absf(turn.y), 0.6) * reach))
		rows.append(ring)
	add_rows(surface, rows, PAINTED, 7)


## Skins a grid of points. Without coords the shader gets each point's own position.
static func add_rows(surface: SurfaceTool, rows: Array, part: int, group: int, coords := [], flip := false) -> void:
	surface.set_smooth_group(group)
	for r in rows.size() - 1:
		for i in rows[r].size() - 1:
			var corners := [[r, i], [r, i + 1], [r + 1, i + 1], [r, i], [r + 1, i + 1], [r + 1, i]]
			if flip:
				corners.reverse()
			for corner in corners:
				var at: Vector3 = rows[corner[0]][corner[1]]
				if coords:
					surface.set_uv(coords[corner[0]][corner[1]])
					surface.set_uv2(Vector2(at.y, part))
				else:
					surface.set_uv(Vector2(at.x, at.y))
					surface.set_uv2(Vector2(at.z, part))
				surface.add_vertex(at)


static func add_box(surface: SurfaceTool, size: Vector3, at: Vector3, part: int) -> void:
	surface.set_smooth_group(-1)
	for axis in 3:
		for side in [-1, 1]:
			var out := Vector3.ZERO
			out[axis] = side
			var u := Vector3.ZERO
			u[(axis + 1) % 3] = 1
			var v := out.cross(u)
			for corner in [[-1, -1], [1, 1], [1, -1], [-1, -1], [-1, 1], [1, 1]]:
				var point: Vector3 = at + (out + u * corner[0] + v * corner[1]) * size / 2
				surface.set_uv(Vector2(point.x, point.y))
				surface.set_uv2(Vector2(point.z, part))
				surface.add_vertex(point)


## Smoothly interpolated half width, shoulder and middle heights at z.
static func sample(body: Array, z: float) -> Array:
	var i := 0
	while i < body.size() - 2 and body[i + 1][0] < z:
		i += 1
	var a: Array = body[i]
	var b: Array = body[i + 1]
	var before: Array = body[maxi(i - 1, 0)]
	var after: Array = body[mini(i + 2, body.size() - 1)]
	var span: float = b[0] - a[0]
	var t: float = (z - a[0]) / span
	var out := []
	for k in [1, 2, 3]:
		var slope_a: float = (b[k] - before[k]) / (b[0] - before[0]) * span
		var slope_b: float = (after[k] - a[k]) / (after[0] - a[0]) * span
		out.append(cubic_curve(a[k], b[k], slope_a, slope_b, t))
	return out


static func cubic_curve(a: float, b: float, slope_a: float, slope_b: float, t: float) -> float:
	return a * (1 + 2 * t) * (1 - t) ** 2 + slope_a * t * (1 - t) ** 2 + b * t * t * (3 - 2 * t) + slope_b * t * t * (t - 1)
