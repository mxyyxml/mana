extends Node3D
## Lamp posts and overhead signs. They repeat every PERIOD metres.

const PERIOD := 600.0
const LAMP_SPACING := 60.0
const EDGE := 11.0

var metal := MultiMesh.new()
var boxes: Array[Transform3D] = []


func _ready() -> void:
	for tile in 3:
		var start := 40.0 - tile * PERIOD
		for i in roundi(PERIOD / LAMP_SPACING):
			add_lamp(start - i * LAMP_SPACING)
		add_gantry(start - 330.0)
	metal.transform_format = MultiMesh.TRANSFORM_3D
	metal.mesh = BoxMesh.new()
	metal.mesh.material = get_parent().make_material(Color(0.32, 0.33, 0.34), 0.6, 0.5)
	metal.instance_count = boxes.size()
	for i in boxes.size():
		metal.set_instance_transform(i, boxes[i])
	var posts := MultiMeshInstance3D.new()
	posts.multimesh = metal
	posts.extra_cull_margin = 500.0
	add_child(posts)


func update(game: Node3D) -> void:
	position.z = fmod(game.distance, PERIOD)


## On the sunny side, so the shadows fall across the road.
func add_lamp(z: float) -> void:
	box(Vector3(0.16, 9.0, 0.16), Vector3(-EDGE, 4.5, z))
	box(Vector3(2.6, 0.1, 0.1), Vector3(-EDGE + 1.3, 9.0, z))
	box(Vector3(0.8, 0.12, 0.3), Vector3(-EDGE + 2.8, 9.0, z))


func add_gantry(z: float) -> void:
	for side in [-1, 1]:
		box(Vector3(0.35, 8.2, 0.35), Vector3(side * EDGE, 4.1, z))
	for y in [6.4, 7.9]:
		box(Vector3(EDGE * 2, 0.16, 0.16), Vector3(0, y, z))
	for i in 12:
		box(Vector3(0.08, 1.5, 0.08), Vector3((i - 5.5) * 1.85, 7.15, z))
	for i in 2:
		var panel := MeshInstance3D.new()
		panel.mesh = QuadMesh.new()
		panel.mesh.size = Vector2(6.4, 2.6)
		panel.mesh.material = signs[i]
		panel.position = Vector3(-4.4 + i * 8.8, 7.2, z + 0.25)
		panel.extra_cull_margin = 500.0
		add_child(panel)


func box(size: Vector3, at: Vector3) -> void:
	boxes.append(Transform3D(Basis.from_scale(size), at))


@onready var signs: Array[ShaderMaterial] = [
	make_sign("E46", "Pine Pass", "Lakeside  12"), make_sign("M3", "No Hesitation", "Next exit  never")]


## Draws the lettering once, off screen, and uses it as the panel's picture.
func make_sign(route: String, big: String, small: String) -> ShaderMaterial:
	var view := SubViewport.new()
	view.size = Vector2i(640, 260)
	view.disable_3d = true
	view.render_target_update_mode = SubViewport.UPDATE_ONCE
	var board := Panel.new()
	board.size = view.size
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.0, 0.27, 0.16)
	style.border_color = Color(0.92, 0.94, 0.9)
	style.set_border_width_all(8)
	style.set_corner_radius_all(20)
	board.add_theme_stylebox_override("panel", style)
	view.add_child(board)
	for line in [[route, Vector2(40, 22), 62, Color(1, 0.85, 0.3)], [big, Vector2(40, 82), 88, Color(0.95, 0.97, 0.93)], [small, Vector2(40, 172), 62, Color(0.95, 0.97, 0.93)]]:
		var label := Label.new()
		label.text = line[0]
		label.position = line[1]
		label.add_theme_font_override("font", preload("res://fonts/barlow-condensed-latin-600-normal.woff2"))
		label.add_theme_font_size_override("font_size", line[2])
		label.add_theme_color_override("font_color", line[3])
		board.add_child(label)
	add_child(view)
	var material: ShaderMaterial = get_parent().make_material(Color.WHITE, 0.0, 0.5)
	material.set_shader_parameter("picture", view.get_texture())
	material.set_shader_parameter("glow", 0.9) # reflective sheeting
	return material
