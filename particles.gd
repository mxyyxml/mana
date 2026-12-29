extends Node3D
## Dust off the verge, sparks off the barrier, smoke off a wreck, and pollen in the evening light.

const POLLEN_SPEED := 30.0

var dust: Array[GPUParticles3D] = []
var pollen: GPUParticles3D
var sparks: GPUParticles3D
var smoke: GPUParticles3D


func _ready() -> void:
	for side in [-1, 1]:
		var wheel := make_particles(70, 0.45, 0.6, Color(0.85, 0.62, 0.42, 0.1))
		var motion: ParticleProcessMaterial = wheel.process_material
		motion.emission_box_extents = Vector3(0.12, 0.05, 0.1)
		motion.direction = Vector3(side * 0.12, 0.18, 1)
		motion.spread = 9.0
		motion.initial_velocity_min = 5.0
		motion.initial_velocity_max = 11.0
		motion.scale_curve = grow_curve()
		wheel.position = Vector3(side * 0.84, 0.12, 1.75)
		dust.append(wheel)

	sparks = make_particles(90, 0.5, 0.06, Color(6.0, 2.6, 0.7, 1.0))
	var fly: ParticleProcessMaterial = sparks.process_material
	fly.emission_box_extents = Vector3(0.1, 0.2, 1.6)
	fly.direction = Vector3(0, 0.45, 1)
	fly.spread = 40.0
	fly.gravity = Vector3(0, -9.8, 0)
	fly.initial_velocity_min = 3.0
	fly.initial_velocity_max = 14.0
	sparks.emitting = false

	smoke = make_particles(40, 1.8, 1.6, Color(0.5, 0.45, 0.42, 0.22))
	var rise: ParticleProcessMaterial = smoke.process_material
	rise.emission_box_extents = Vector3(0.6, 0.1, 0.3)
	rise.direction = Vector3.UP
	rise.spread = 25.0
	rise.initial_velocity_min = 0.8
	rise.initial_velocity_max = 2.2
	rise.scale_curve = grow_curve()
	smoke.emitting = false

	pollen = make_particles(300, 2.4, 0.09, Color(1.6, 1.15, 0.55, 0.9))
	pollen.preprocess = pollen.lifetime
	pollen.position = Vector3(0, 3.2, -60)
	var drift: ParticleProcessMaterial = pollen.process_material
	drift.emission_box_extents = Vector3(16, 3, 4)
	drift.direction = Vector3.BACK
	drift.spread = 1.0
	drift.initial_velocity_min = POLLEN_SPEED
	drift.initial_velocity_max = POLLEN_SPEED


func update(game: Node3D) -> void:
	# Pollen hangs still in the air, so its clock runs with the car.
	pollen.speed_scale = game.speed / POLLEN_SPEED
	position.y = game.bump(game.distance) - game.curvature() * game.BANK * game.player.position.x
	for i in dust.size():
		dust[i].position.x = game.player.position.x + (i * 2 - 1) * 0.84
		dust[i].amount_ratio = clampf(game.speed / 60.0, 0.0, 1.0) if game.on_shoulder() and not game.crashed else 0.0
	sparks.emitting = game.scraping != 0 or (game.crashed and game.crash_time < 0.5)
	sparks.position = game.player.position + Vector3(0.95 * game.scraping, 0.6, 0)
	smoke.emitting = game.crashed and game.crash_time > 0.2
	smoke.position = game.player.position + game.player.basis * Vector3(0, 0.9, -1.7)


func make_particles(amount: int, lifetime: float, size: float, color: Color) -> GPUParticles3D:
	var fade := Gradient.new()
	fade.offsets = [0.0, 0.2, 1.0]
	fade.colors = [Color(color, 0), color, Color(color, 0)]
	var motion := ParticleProcessMaterial.new()
	motion.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	motion.gravity = Vector3.ZERO
	motion.scale_min = 0.5
	motion.color_ramp = GradientTexture1D.new()
	motion.color_ramp.gradient = fade

	var sprite := GradientTexture2D.new()
	sprite.gradient = Gradient.new()
	sprite.gradient.colors = [Color.WHITE, Color(1, 1, 1, 0)]
	sprite.fill = GradientTexture2D.FILL_RADIAL
	sprite.fill_from = Vector2(0.5, 0.5)
	sprite.fill_to = Vector2(1, 0.5)
	var look := StandardMaterial3D.new()
	look.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	look.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	look.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	look.vertex_color_use_as_albedo = true
	look.disable_fog = true
	look.albedo_texture = sprite
	# Nothing may pop as it flies through the camera.
	look.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
	look.distance_fade_min_distance = 1.0
	look.distance_fade_max_distance = 3.0

	var particles := GPUParticles3D.new()
	particles.amount = amount
	particles.lifetime = lifetime
	particles.fixed_fps = 0 # move every frame, like the road
	particles.process_material = motion
	particles.draw_pass_1 = QuadMesh.new()
	particles.draw_pass_1.size = Vector2(size, size)
	particles.draw_pass_1.material = look
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	particles.visibility_aabb = AABB(Vector3(-20, -5, -10), Vector3(40, 15, 90))
	add_child(particles)
	return particles


func grow_curve() -> CurveTexture:
	var curve := CurveTexture.new()
	curve.curve = Curve.new()
	curve.curve.add_point(Vector2(0, 0.4))
	curve.curve.add_point(Vector2(1, 1))
	return curve
