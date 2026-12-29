extends Node3D
## Motion blur and colour grade, drawn over the 3D view and under the HUD.

const SHUTTER := 1.0 / 200

var material := ShaderMaterial.new()


func _ready() -> void:
	material.shader = preload("res://post.gdshader")
	var rect := ColorRect.new()
	rect.material = material
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	var layer := CanvasLayer.new()
	layer.layer = 0
	layer.add_child(rect)
	add_child(layer)


func update(game: Node3D) -> void:
	var camera: Camera3D = game.camera
	var screen := get_viewport().get_visible_rect().size
	var corner := camera.project_local_ray_normal(screen)
	material.set_shader_parameter("eye", camera.global_position)
	material.set_shader_parameter("view", camera.global_basis)
	material.set_shader_parameter("view_size", Vector2(corner.x, -corner.y) / -corner.z)
	material.set_shader_parameter("travel", game.speed * SHUTTER)

	# The road shader lifts the car, so lift its box to match.
	var lift: float = game.bump(game.distance) - game.curvature() * game.BANK * game.player.position.x
	var box := AABB(game.CAR * Vector3(-0.5, 0, -0.5), game.CAR).grow(0.05)
	box.position += game.player.position + Vector3.UP * lift
	var car := Rect2(camera.unproject_position(box.get_endpoint(0)), Vector2.ZERO)
	for i in range(1, 8):
		car = car.expand(camera.unproject_position(box.get_endpoint(i)))
	material.set_shader_parameter("car", Vector4(car.position.x, car.position.y, car.end.x, car.end.y) / Vector4(screen.x, screen.y, screen.x, screen.y))
