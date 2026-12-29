extends Node3D
## Conifers on both sides of the road. The planting repeats every PERIOD metres, in
## chunks so that whole stretches can be skipped. tree.gdshader roots them on the hills.

const PERIOD := 600.0
const CHUNK := 100.0
const TREES_PER_CHUNK := 360
const NEAREST := 16.0
const FURTHEST := 190.0
const TIERS := 8
const POINTS := 14 # around each tier's rim, alternately branch tips and notches
const AHEAD := -700.0
const BEHIND := 40.0


func _init() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var tree := make_tree(rng)
	var planting: Array[MultiMesh] = []
	for i in roundi(PERIOD / CHUNK):
		planting.append(plant(tree, rng))
	for i in ceili((PERIOD + BEHIND - AHEAD) / CHUNK):
		var chunk := MultiMeshInstance3D.new()
		chunk.multimesh = planting[i % planting.size()]
		chunk.position.z = BEHIND - i * CHUNK
		chunk.extra_cull_margin = 300.0 # the shader moves it with the bends and hills
		add_child(chunk)


func update(game: Node3D) -> void:
	position.z = fmod(game.distance, PERIOD)
	for chunk in get_children():
		var near: float = position.z + chunk.position.z
		chunk.visible = near > AHEAD and near - CHUNK < BEHIND


func plant(tree: Mesh, rng: RandomNumberGenerator) -> MultiMesh:
	var trees := MultiMesh.new()
	trees.transform_format = MultiMesh.TRANSFORM_3D
	trees.use_custom_data = true
	trees.mesh = tree
	trees.instance_count = TREES_PER_CHUNK / 2 if OS.has_feature("web") else TREES_PER_CHUNK
	for i in trees.instance_count:
		# The root thins out the roadside, which lets the low sun through.
		var x := lerpf(NEAREST, FURTHEST, pow(rng.randf(), 0.75)) * (1 if i % 2 else -1)
		var height := rng.randf_range(7.0, 16.0)
		var width := height * rng.randf_range(0.17, 0.25)
		var turned := Basis(Vector3.UP, rng.randf() * TAU) * Basis.from_scale(Vector3(width, height, width))
		trees.set_instance_transform(i, Transform3D(turned, Vector3(x, 0, -rng.randf() * CHUNK)))
		trees.set_instance_custom_data(i, Color(rng.randf(), 0, 0))
	return trees


## One unit tall and one unit in radius: 116 triangles.
## UV = around the trunk, trunk to branch tip (-1 on the trunk itself). UV2.x = height.
func make_tree(rng: RandomNumberGenerator) -> Mesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 4:
		add_triangle(surface, [Vector3(cos(i * TAU / 4) * 0.07, -0.08, sin(i * TAU / 4) * 0.07),
				Vector3(0, 0.7, 0), Vector3(cos((i + 1) * TAU / 4) * 0.07, -0.08, sin((i + 1) * TAU / 4) * 0.07)],
				[Vector2(0, -1), Vector2(0, -1), Vector2(0, -1)])
	for tier in TIERS:
		var up := float(tier) / TIERS
		var bottom := lerpf(0.1, 0.87, pow(up, 0.9))
		var top := Vector3(0, minf(bottom + lerpf(0.26, 0.15, up), 1.0), 0)
		var radius := lerpf(1.0, 0.16, pow(up, 0.85))
		var turn := rng.randf() * TAU
		var rim: Array[Vector3] = []
		for i in POINTS:
			var reach := radius * (rng.randf_range(0.85, 1.15) if i % 2 else rng.randf_range(0.5, 0.65))
			var droop := rng.randf_range(-0.03, 0.0) if i % 2 else 0.035
			var angle := turn + (i + rng.randf_range(-0.2, 0.2)) * TAU / POINTS
			rim.append(Vector3(cos(angle) * reach, bottom + droop, sin(angle) * reach))
		for i in POINTS:
			add_triangle(surface, [top, rim[(i + 1) % POINTS], rim[i]],
					[Vector2((i + 0.5) / POINTS, 0), Vector2((i + 1.0) / POINTS, 1), Vector2(float(i) / POINTS, 1)])
	var material := ShaderMaterial.new()
	material.shader = preload("res://tree.gdshader")
	surface.set_material(material)
	return surface.commit()


func add_triangle(surface: SurfaceTool, points: Array[Vector3], uvs: Array[Vector2]) -> void:
	for i in 3:
		# Outward from the trunk, not from the face, so the crown shades as one soft shape.
		var out := points[i] if points[i].x or points[i].z else points[1] + points[2]
		surface.set_normal(Vector3(out.x, 0.0, out.z).normalized() + Vector3.UP * 0.4)
		surface.set_uv(uvs[i])
		surface.set_uv2(Vector2(points[i].y, 0))
		surface.add_vertex(points[i])
