extends Node3D
## Renders the scene mirrored in the road plane and hands the picture to the road material.

const ROAD := preload("res://road.gdshader")

var view := SubViewport.new()
var mirror := Camera3D.new()
var road: ShaderMaterial


func _ready() -> void:
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	view.use_hdr_2d = true # linear, so that only the main view tonemaps
	add_child(view)
	mirror.cull_mask &= ~2
	mirror.compositor = Compositor.new() # none of the main view's effects
	var env: Environment = get_parent().get_node("WorldEnvironment").environment.duplicate()
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.ssao_enabled = false
	env.volumetric_fog_enabled = false
	env.glow_enabled = false
	env.adjustment_enabled = false
	mirror.environment = env
	view.add_child(mirror)
	for node in get_parent().get_children():
		if node is MeshInstance3D and node.mesh is PlaneMesh and node.mesh.material.shader == ROAD:
			road = node.mesh.material
	road.set_shader_parameter("mirror", view.get_texture())


func update(game: Node3D) -> void:
	var camera: Camera3D = game.camera
	view.size = (get_window().size * (0.35 if OS.has_feature("web") else 0.5)).max(Vector2.ONE * 2)
	mirror.fov = camera.fov
	mirror.keep_aspect = camera.keep_aspect
	mirror.far = camera.far
	# Flipping the camera's own y as well keeps triangles facing the right way.
	var flip := Transform3D.FLIP_Y
	mirror.global_transform = flip * camera.global_transform * flip
	road.set_shader_parameter("mirror_matrix", mirror.get_camera_projection() * Projection(mirror.global_transform.affine_inverse()))
