extends Node3D
## Endless highway. The player stays at z = 0 and the world moves past (+z is
## behind), so positions never grow large enough to lose float precision.
## Everything is simulated on a straight road; bend.gdshader draws the curves.

const Cars := preload("res://cars.gd")
const Traffic := preload("res://traffic.gd")
const CAR := Vector3(1.9, 1.44, 4.5)
## The player's car is judged a little slimmer than it looks, so a scrape is a pass.
const HIT_WIDTH := 1.75
## Wide enough to fit between two cars. Also in world.gdshaderinc.
const LANE_WIDTH := 4.2
const LANES_HALF := 8.4
const ROAD_HALF := 10.2
const SEGMENT := 12.0

## The road's centreline is two sine waves added together: width and length in m.
const CURVE_SIZE := Vector2(100, 12)
const CURVE_LENGTH := Vector2(250, 110)
## Mirrored in world.gdshaderinc, which explains them.
const ROAD_PERIOD := 1200.0
const BANK := 25.0
const BUMP_SIZE := Vector3(0.05, 0.03, 0.015)
const BUMP_WAVES := Vector3(37, 71, 113)
## How hard bends push the car outwards.
const CURVE_PUSH := 0.12

## Faster than all traffic, so nothing can rear-end the player.
const MIN_SPEED := 28.0
const START_SPEED := 40.0
const TOP_SPEED := 90.0
const ACCEL := 16.0
const BRAKE := 30.0
## Fastest sideways, at low and at top speed, and seconds to wind the wheel on.
const SIDE_SPEED_SLOW := 12.0
const SIDE_SPEED_FAST := 8.0
const STEER_TIME := 0.22

## How close a pass is, in metres between bodywork, what to call it, and what it pays.
const PASSES := [[0.2, "Insane", 300], [0.5, "Close call", 200], [1.2, "Near miss", 100]]
## Passing cars on both sides this many seconds apart is threading them, and pays double.
const THREAD_TIME := 0.45
const MAX_COMBO := 20
## Seconds a combo lasts without a pass, at x2 and at the most.
const COMBO_TIME := 4.0
const COMBO_TIME_HARD := 2.2
## Traffic fills in over this many metres of a run.
const BUILD_UP := 7000.0

## BMW colours, and the best score that unlocks each.
const PAINTS := [
	["Portimao Blue", Color(0.04, 0.19, 0.42), 0], ["Alpine White", Color(0.82, 0.83, 0.82), 10000],
	["Toronto Red", Color(0.6, 0.02, 0.04), 40000], ["Isle of Man Green", Color(0.02, 0.27, 0.14), 100000],
	["Black Sapphire", Color(0.03, 0.035, 0.05), 250000], ["São Paulo Yellow", Color(0.85, 0.75, 0.03), 500000]]

const PORT := 7777
const MAX_PLAYERS := 32
const SEND_INTERVAL := 0.05

const BEND := preload("res://bend.gdshader")

var speed: float
var side_speed: float
var score: int
var best := 0
var paint := 0
var save_path := "user://save.cfg"
var combo: int
var combo_left: float
var crashed: bool
var crash_time := 0.0
var wreck_side := 1.0
## This run, for the results card.
var top_speed := 0.0
var top_combo := 1
var passes := 0
var started_at := 0.0
## The wheel, eased towards what the player asks for; the throttle, for the engine's sound.
var wheel := 0.0
var throttle := 0.0
## Which barrier the car is grinding along: -1, 0 or 1.
var scraping := 0
## Seconds since the last close pass on the left and on the right.
var last_pass := {-1: 99.0, 1: 99.0}
var shake := 0.0
## Metres driven along the road, and seconds since it opened. Traffic is worked
## out from these alone, so players who share a clock see the same traffic.
var distance := 0.0
var clock := 0.0
var traffic := Traffic.new()
## Other players by peer id.
var others := {}
var synced := false
var send_left := 0.0
## Fingers on the screen by index: where each started (it trails along) and where it is.
## The first touch switches to automatic throttle.
var fingers := {}
var touch_mode := false
var portrait := false
var player := Cars.make(Cars.BMW, PAINTS[0][1])
var scenery := Node3D.new()
var sound := preload("res://sound.gd").new()
var reflection := preload("res://reflection.gd").new()
## Drawn in this order; each has update(game), called every frame.
var effects: Array[Node3D] = [
	preload("res://forest.gd").new(), preload("res://roadside.gd").new(), preload("res://particles.gd").new(),
	reflection, sound, preload("res://post.gd").new()]
var sun_yaw: float
## Steps taken down from full quality, and when to check the frame rate next, in ms.
var quality_drops := 0
var next_check := Time.get_ticks_msec() + 6000 # the first seconds stutter while shaders compile

@onready var camera: Camera3D = $Camera
@onready var sun: DirectionalLight3D = $Sun
@onready var hud := $HUD
@onready var status: Label = $HUD/Menu/Panel/Rows/Net/Status
@onready var address: LineEdit = $HUD/Menu/Panel/Rows/Net/Row/Address


func _ready() -> void:
	var wasd := {"ui_up": KEY_W, "ui_down": KEY_S, "ui_left": KEY_A, "ui_right": KEY_D}
	for action in wasd:
		var key := InputEventKey.new()
		key.physical_keycode = wasd[action]
		InputMap.action_add_event(action, key)
	RenderingServer.global_shader_parameter_set("road_size", CURVE_SIZE)
	RenderingServer.global_shader_parameter_set("road_length", CURVE_LENGTH)
	add_child(player)
	sun_yaw = sun.rotation.y
	if RenderingServer.get_current_rendering_method() == "gl_compatibility":
		# This renderer has no volumetric light or bounce, so fake both with fill and haze.
		var environment: Environment = $WorldEnvironment.environment
		environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		environment.ambient_light_color = Color(0.62, 0.55, 0.62)
		environment.ambient_light_energy = 0.55
		environment.fog_density = 0.004
	build_road()
	for effect in effects:
		add_child(effect)
	add_child(traffic)
	add_child(preload("res://radio.gd").new())
	address.get_node("../Host").pressed.connect(host)
	address.get_node("../Join").pressed.connect(func(): join(address.text))
	address.text_submitted.connect(join)
	multiplayer.connection_failed.connect(leave.bind("Could not reach that host"))
	multiplayer.server_disconnected.connect(leave.bind("The host left"))
	multiplayer.peer_disconnected.connect(remove_other)
	if OS.has_feature("web"):
		status.get_parent().hide() # browsers have no UDP sockets and cannot reach the Spotify app
		sun.directional_shadow_max_distance = 120.0
		get_viewport().msaa_3d = Viewport.MSAA_2X
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	get_window().size_changed.connect(fit_screen)
	fit_screen()
	load_save()
	restart()


func restart() -> void:
	speed = START_SPEED
	side_speed = 0.0
	wheel = 0.0
	score = 0
	combo = 1
	combo_left = 0.0
	crashed = false
	crash_time = 0.0
	top_speed = 0.0
	top_combo = 1
	passes = 0
	scraping = 0
	shake = 0.0
	last_pass = {-1: 99.0, 1: 99.0}
	fingers.clear()
	# Traffic keeps off the shoulder. Rejoin whoever is furthest ahead.
	player.position = Vector3(ROAD_HALF - CAR.x / 2 - 0.1, 0, 0)
	player.rotation = Vector3.ZERO
	for id in others:
		distance = maxf(distance, others[id].distance)
	for car in traffic.cars:
		car.gap = INF
	# Start just past any breakdown there.
	var near := roundi(distance / Traffic.SPACING[Traffic.LANES])
	for slot in [near - 1, near, near + 1]:
		var ahead := Traffic.along(Traffic.LANES, slot, clock) - distance
		if ahead > -8.0 and ahead < 250.0:
			distance += ahead + 8.0
	started_at = distance


## Only once the results have had time to be read, so a panicked tap does not skip them.
func try_restart() -> void:
	if crashed and crash_time > 1.3:
		restart()


func load_save() -> void:
	var file := ConfigFile.new()
	if file.load(save_path) == OK:
		best = file.get_value("save", "best", 0)
		paint = clampi(file.get_value("save", "paint", 0), 0, PAINTS.size() - 1)
	choose_paint(0)


## Steps through the paints that have been unlocked.
func choose_paint(step_by: int) -> void:
	var unlocked := PAINTS.filter(func(entry): return entry[2] <= best).size()
	paint = posmod(paint + step_by, unlocked)
	player.material_override.set_shader_parameter("paint", PAINTS[paint][1])
	hud.show_paint()
	save()


func save() -> void:
	var file := ConfigFile.new()
	file.set_value("save", "best", best)
	file.set_value("save", "paint", paint)
	file.save(save_path)


func fit_screen() -> void:
	portrait = get_window().size.y > get_window().size.x
	get_window().content_scale_size = Vector2i(720, 1280) if portrait else Vector2i(1280, 720)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		touch_mode = true
		if event.pressed:
			try_restart()
			fingers[event.index] = Vector2(event.position.x, event.position.x)
		else:
			fingers.erase(event.index)
	elif event is InputEventScreenDrag and event.index in fingers:
		fingers[event.index].y = event.position.x
	elif event.is_action_pressed("ui_cancel"):
		hud.toggle_menu()


## Sliding a thumb turns the wheel, and a second finger brakes. x is steering, y throttle.
func touch_input() -> Vector2:
	if fingers.is_empty():
		return Vector2(0, 1)
	var full := get_viewport().get_visible_rect().size.x * (0.16 if portrait else 0.08) # full lock
	var thumb: int = fingers.keys()[0]
	var from: float = fingers[thumb].x
	var at: float = fingers[thumb].y
	# The start point trails along, so steering back answers at once.
	fingers[thumb].x = clampf(from, at - full, at + full)
	return Vector2(clampf((at - from) / full, -1.0, 1.0), -1.0 if fingers.size() > 1 else 1.0)


func _process(delta: float) -> void:
	check_frame_rate()
	# Capped so a frame hitch cannot jump the player through a car.
	delta = minf(delta, 0.05)
	if hud.menu.visible:
		if multiplayer.get_peers().is_empty():
			sound.hush()
			return
		step(delta, 0.0, 0.0) # friends do not wait
		return
	if Input.is_action_just_pressed("ui_accept"):
		try_restart()
	var gas := Input.get_axis("ui_down", "ui_up")
	var steer := Input.get_axis("ui_left", "ui_right")
	if touch_mode:
		var touch := touch_input()
		steer += touch.x
		gas = touch.y
	# The moment of impact plays slowly, except with friends, who share the clock.
	if crashed and crash_time < 0.12 and multiplayer.get_peers().is_empty():
		delta *= 0.25
	step(delta, gas, clampf(steer, -1.0, 1.0))


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_IN:
		next_check = Time.get_ticks_msec() + 3000 # frames stop while in the background


## Trades picture quality for speed on slow machines, one step at a time.
func check_frame_rate() -> void:
	if Time.get_ticks_msec() < next_check or quality_drops == 3:
		return
	next_check = Time.get_ticks_msec() + 3000
	if Engine.get_frames_per_second() < 45:
		quality_drops += 1
		match quality_drops:
			1: get_viewport().scaling_3d_scale = 0.7
			2: reflection.mirror.cull_mask = 0 # puddles reflect only the sky
			3:
				get_viewport().scaling_3d_scale = 0.5
				$WorldEnvironment.environment.volumetric_fog_enabled = false
				$WorldEnvironment.environment.ssao_enabled = false


func step(delta: float, gas: float, steer: float) -> void:
	clock += delta
	throttle = gas
	if crashed:
		tumble(delta)
	else:
		drive(delta, gas, steer)
	distance += speed * delta

	scenery.position.z = fmod(distance, SEGMENT)
	RenderingServer.global_shader_parameter_set("road_phase", road_phase())
	RenderingServer.global_shader_parameter_set("road_s", fmod(distance, ROAD_PERIOD))
	sun.rotation.y = sun_yaw + atan(heading())
	# Friends must agree on who is on the road, so there it stays the same throughout.
	traffic.empty = 15 if synced else roundi(lerpf(45.0, 0.0, clampf((distance - started_at) / BUILD_UP, 0.0, 1.0)))
	traffic.update(self, delta)
	for id in others:
		move_other(others[id], delta)
	send_state(delta)
	roll(player, distance, speed, gas < 0.0 or crashed)
	aim_camera(delta)
	for effect in effects:
		effect.update(self)
	hud.update(delta)


## Rides the road: leans with half the bank and feels the bumps from the seat.
func aim_camera(delta: float) -> void:
	var fast := clampf((speed - MIN_SPEED) / (TOP_SPEED - MIN_SPEED), 0.0, 1.0)
	var bank := -curvature() * BANK
	camera.position.x = lerpf(camera.position.x, player.position.x, 1.0 - exp(-9.0 * delta))
	camera.position.y = (3.1 if portrait else 2.6) + bank * camera.position.x + bump(distance) * 0.6
	camera.position.z = 8.0 if portrait else 6.5
	camera.rotation.x = deg_to_rad(-5.0 if portrait else -10.0)
	camera.rotation.z = atan(bank) / 2 - side_speed * 0.003
	camera.fov = lerpf(68.0, 84.0, fast) if portrait else lerpf(65.0, 95.0, fast)
	shake = move_toward(shake, 0.0, delta * 1.8)
	camera.h_offset = randf_range(-1, 1) * 0.22 * shake * shake
	camera.v_offset = randf_range(-1, 1) * 0.22 * shake * shake


func drive(delta: float, gas: float, steer: float) -> void:
	if gas < 0.0:
		speed += gas * BRAKE * delta
	else:
		speed += (gas * ACCEL * (1.0 - speed / TOP_SPEED) - 1.0) * delta
	speed = maxf(speed, MIN_SPEED)
	top_speed = maxf(top_speed, speed)

	wheel = move_toward(wheel, steer, delta / STEER_TIME)
	var most := remap(speed, MIN_SPEED, TOP_SPEED, SIDE_SPEED_SLOW, SIDE_SPEED_FAST)
	# Gentle near the centre, so a quick tap is a nudge.
	var turn := wheel * (0.5 + 0.5 * absf(wheel))
	side_speed = lerpf(side_speed, turn * most, 1.0 - exp(-16.0 * delta))
	player.position.x += (side_speed - curvature() * (speed * speed - 9.8 * BANK) * CURVE_PUSH) * delta
	var limit := ROAD_HALF - CAR.x / 2
	var was_scraping := scraping
	scraping = 0
	if absf(player.position.x) > limit:
		scraping = int(signf(player.position.x))
		player.position.x = limit * scraping
		side_speed = 0.0
		speed = maxf(speed - BRAKE * delta, MIN_SPEED)
		if was_scraping == 0:
			shake = maxf(shake, 0.5)
			sound.scrape()
		lose_combo()
	player.rotation = Vector3(0, -side_speed * 0.014, -side_speed * 0.006)

	for side in last_pass:
		last_pass[side] += delta
	combo_left -= delta
	if combo_left <= 0.0:
		lose_combo()


func on_shoulder() -> bool:
	return absf(player.position.x) > LANES_HALF - 0.2


func speed_bonus() -> float:
	return clampf(speed / MIN_SPEED, 1.0, 3.2)


func combo_time() -> float:
	return remap(combo, 1, MAX_COMBO, COMBO_TIME, COMBO_TIME_HARD)


func lose_combo() -> void:
	if combo > 2:
		hud.call_out("Combo lost", "", hud.RED)
		sound.combo_lost()
	combo = 1


## Spins the wreck out of the lanes and onto the nearest shoulder.
func tumble(delta: float) -> void:
	crash_time += delta
	speed = move_toward(speed, 0.0, 15.0 * delta)
	var settled := 1.0 - exp(-2.0 * crash_time)
	player.position.x = lerpf(player.position.x, wreck_side * 8.95, 1.0 - exp(-2.2 * delta))
	player.position.y = 0.35 * absf(sin(crash_time * 7.0)) * exp(-2.6 * crash_time)
	player.rotation = Vector3(
		0.05 * sin(crash_time * 11.0) * exp(-2.0 * crash_time), -wreck_side * (TAU + 0.2) * settled,
		0.16 * sin(crash_time * 13.0) * exp(-2.0 * crash_time))
	# Side on, it needs more of the road.
	var limit := ROAD_HALF - absf(cos(player.rotation.y)) * CAR.x / 2 - absf(sin(player.rotation.y)) * CAR.z / 2
	player.position.x = clampf(player.position.x, -limit, limit)


## Wrapped to one turn so the shader keeps its precision on long drives.
func road_phase() -> Vector2:
	return Vector2(fmod(distance / CURVE_LENGTH.x, TAU), fmod(distance / CURVE_LENGTH.y, TAU))


## Positive bends right.
func curvature() -> float:
	var phase := road_phase()
	return -(CURVE_SIZE.x * sin(phase.x) / CURVE_LENGTH.x ** 2 + CURVE_SIZE.y * sin(phase.y) / CURVE_LENGTH.y ** 2)


## Sideways slope of the centreline: how far the road has turned from straight.
func heading() -> float:
	var phase := road_phase()
	return CURVE_SIZE.x * cos(phase.x) / CURVE_LENGTH.x + CURVE_SIZE.y * cos(phase.y) / CURVE_LENGTH.y


## Height of the road's bumps at a distance along it.
func bump(at: float) -> float:
	var turn := fmod(at, ROAD_PERIOD) * TAU / ROAD_PERIOD
	return BUMP_SIZE.x * sin(turn * BUMP_WAVES.x) + BUMP_SIZE.y * sin(turn * BUMP_WAVES.y) + BUMP_SIZE.z * sin(turn * BUMP_WAVES.z)


## A vehicle the player was alongside has dropped behind.
func passed(car: Dictionary) -> void:
	var gap: float = car.gap
	sound.passed(car.node.position, gap, car.size.z)
	if gap >= PASSES[-1][0] or on_shoulder():
		return
	var kind: Array = PASSES.filter(func(entry): return gap < entry[0])[0]
	var side := 1 if car.node.position.x > player.position.x else -1
	var threaded: bool = last_pass[-side] < THREAD_TIME
	last_pass[side] = 0.0
	var points := roundi(kind[2] * (2 if threaded else 1) * speed_bonus()) * combo
	score += points
	passes += 1
	combo = mini(combo + (2 if threaded else 1), MAX_COMBO)
	top_combo = maxi(top_combo, combo)
	combo_left = combo_time()
	hud.call_out("Threaded!" if threaded else kind[1], "%.1f m   +%s" % [gap, hud.commas(points)], hud.GOLD if threaded else hud.WHITE)
	hud.bump_combo()
	sound.scored(combo)
	if gap < PASSES[0][0]:
		shake = maxf(shake, 0.35)
		if hash(car.slot) % 2 == 0:
			sound.honk(car.node.position)


func crash(car: Dictionary) -> void:
	crashed = true
	crash_time = 0.0
	var away := signf(player.position.x - car.node.position.x)
	wreck_side = signf(player.position.x) if absf(player.position.x) > 4.0 else away
	car.shove = -away
	# Most of the speed goes into the other car and the bodywork.
	speed = lerpf(Traffic.SPEEDS[car.lane], speed, 0.3)
	side_speed = 0.0
	scraping = 0
	combo = 1
	shake = 1.0
	sound.crashed()
	var new_best := score > best
	best = maxi(best, score)
	save()
	hud.show_results({"new_best": new_best, "score": score, "top_speed": top_speed, "top_combo": top_combo,
		"passes": passes, "metres": distance - started_at})


func host() -> void:
	leave("")
	var peer := ENetMultiplayerPeer.new()
	if peer.create_server(PORT, MAX_PLAYERS - 1) != OK:
		status.text = "Could not host: port %d is in use" % PORT
		return
	multiplayer.multiplayer_peer = peer
	synced = true
	var ips := Array(IP.get_local_addresses()).filter(func(ip): return "." in ip and ip != "127.0.0.1")
	status.text = "Hosting on " + ", ".join(ips)


func join(ip: String) -> void:
	address.release_focus()
	leave("")
	var peer := ENetMultiplayerPeer.new()
	if ip.strip_edges().is_empty() or peer.create_client(ip.strip_edges(), PORT) != OK:
		status.text = "Enter the host's IP address"
		return
	multiplayer.multiplayer_peer = peer
	status.text = "Joining..."


func leave(why: String) -> void:
	multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	for id in others.keys():
		remove_other(id)
	synced = false
	status.text = why


func send_state(delta: float) -> void:
	send_left -= delta
	if send_left <= 0.0 and synced and not multiplayer.get_peers().is_empty():
		send_left = SEND_INTERVAL
		receive_state.rpc(clock, distance, player.position.x, speed, side_speed, score)


@rpc("any_peer", "unreliable_ordered")
func receive_state(their_clock: float, their_distance: float, x: float, their_speed: float, side: float, points: int) -> void:
	for value in [their_clock, their_distance, x, their_speed, side]:
		if not is_finite(value):
			return
	var id := multiplayer.get_remote_sender_id()
	if id == 1:
		if not synced:
			synced = true
			clock = their_clock
			distance = their_distance
			restart()
			status.text = "Connected"
		# shortcut: ignores network delay, so traffic trails the host's by about 1 m per 40 ms of ping
		clock = lerpf(clock, their_clock, 0.05)
	elif not synced:
		return
	if id not in others:
		add_other(id, their_distance, x)
	var other: Dictionary = others[id]
	other.distance = their_distance if absf(other.distance - their_distance) > 30.0 else lerpf(other.distance, their_distance, 0.3)
	other.x = x
	other.speed = their_speed
	other.side = side
	other.score = points


func add_other(id: int, at: float, x: float) -> void:
	var node := Cars.make(Cars.BMW, Color.from_hsv(id % 360 / 360.0, 0.85, 0.6))
	var tag := Label3D.new()
	tag.text = "Player %d" % (id % 1000)
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.position.y = 2.0
	tag.visibility_range_end = 60.0 # labels do not bend with the road
	node.add_child(tag)
	node.position.x = x
	add_child(node)
	others[id] = {"node": node, "tag": tag, "distance": at, "x": x, "speed": 0.0, "side": 0.0, "score": 0}


func move_other(other: Dictionary, delta: float) -> void:
	other.distance += other.speed * delta
	other.node.position.x = lerpf(other.node.position.x, other.x, 1.0 - exp(-15.0 * delta))
	other.node.position.z = distance - other.distance
	roll(other.node, other.distance, other.speed, false)
	other.node.rotation = Vector3(0, -other.side * 0.015, -other.side * 0.004)


## Turns the wheels and works the brake lights.
func roll(car: MeshInstance3D, at: float, at_speed: float, braking: bool) -> void:
	var material: ShaderMaterial = car.material_override
	material.set_shader_parameter("spin", fmod(at / Cars.WHEEL_RADIUS, TAU))
	material.set_shader_parameter("rolling", clampf(at_speed / 20.0, 0.0, 1.0))
	material.set_shader_parameter("brake", float(braking))


func remove_other(id: int) -> void:
	if id in others:
		others[id].node.queue_free()
		others.erase(id)


func build_road() -> void:
	# Layer 2 is left out of the reflection camera, which looks up from below the road.
	add_child(make_surface(preload("res://road.gdshader"), ROAD_HALF * 2, 16, 500))
	add_child(make_surface(preload("res://ground.gdshader"), 1400.0, 180, 180))
	for side in [-1, 1]:
		add_child(make_box(Vector3(0.12, 0.35, 1400), Color(0.55, 0.55, 0.58), Vector3(side * (ROAD_HALF + 0.1), 0.65, 0), false, 0.9, 0.35))
	add_child(scenery)
	for i in 50:
		var z := 24.0 - i * SEGMENT
		for side in [-1, 1]:
			scenery.add_child(make_box(Vector3(0.12, 0.9, 0.12), Color(0.3, 0.25, 0.2), Vector3(side * (ROAD_HALF + 0.25), 0.4, z)))


func make_surface(shader: Shader, width: float, columns: int, rows: int) -> MeshInstance3D:
	var mesh := PlaneMesh.new()
	mesh.size = Vector2(width, 1400)
	mesh.subdivide_width = columns
	mesh.subdivide_depth = rows
	mesh.material = ShaderMaterial.new()
	mesh.material.shader = shader
	var surface := MeshInstance3D.new()
	surface.mesh = mesh
	surface.extra_cull_margin = 500.0
	surface.layers = 2
	surface.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF # speckles itself in low sun
	return surface


func make_box(size: Vector3, color: Color, at: Vector3, glow := false, metallic := 0.0, roughness := 0.8) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	if size.z > 100.0:
		mesh.subdivide_depth = 200 # enough points to bend smoothly
	mesh.material = make_material(color, metallic, roughness)
	mesh.material.set_shader_parameter("glow", 1.2 if glow else 0.0)
	var box := MeshInstance3D.new()
	box.mesh = mesh
	box.position = at
	box.extra_cull_margin = 500.0 # the shader moves it sideways
	return box


func make_material(color: Color, metallic := 0.0, roughness := 0.8) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = BEND
	material.set_shader_parameter("albedo", color)
	material.set_shader_parameter("metallic", metallic)
	material.set_shader_parameter("roughness", roughness)
	return material
