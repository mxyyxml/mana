extends Node3D
## Endless highway. The player stays at z = 0 and the world moves past (+z is
## behind), so positions never grow large enough to lose float precision.
## Everything is simulated on a straight road; bend.gdshader draws the curves.

const Cars := preload("res://cars.gd")
const CAR := Vector3(1.9, 1.44, 4.5)
const LANE_WIDTH := 3.6
## Traffic speed per lane in m/s, left to right. One speed per lane means
## traffic never runs into itself.
const LANE_SPEEDS := [26.0, 24.0, 21.0, 18.0]
## The shoulders are wider than a car, so there is always a way through.
const ROAD_HALF := 10.2
const CARS_PER_LANE := 11
## Metres between traffic in a lane, and how far each car strays from that.
const SPACING := 50.0
const STRAY := 10.0
const SEGMENT := 12.0
## What people really buy: mostly white, silver, grey and black.
const TRAFFIC_PAINTS: Array[Color] = [
	Color(0.8, 0.8, 0.78), Color(0.8, 0.8, 0.78), Color(0.45, 0.46, 0.48), Color(0.45, 0.46, 0.48), Color(0.15, 0.16, 0.17),
	Color(0.02, 0.02, 0.025), Color(0.02, 0.02, 0.025), Color(0.4, 0.02, 0.02), Color(0.03, 0.08, 0.22), Color(0.3, 0.27, 0.2)]

## The road's centreline is two sine waves added together: width and length in m.
const CURVE_SIZE := Vector2(100, 12)
const CURVE_LENGTH := Vector2(250, 110)
## Mirrored in world.gdshaderinc, which explains them.
const ROAD_PERIOD := 1200.0
const BANK := 25.0
const BUMP_SIZE := Vector3(0.05, 0.03, 0.015)
const BUMP_WAVES := Vector3(37, 71, 113)
## How hard bends push the car outwards.
const CURVE_PUSH := 0.25

## Faster than all traffic, so nothing can rear-end the player.
const MIN_SPEED := 28.0
const TOP_SPEED := 90.0
const ACCEL := 16.0
const BRAKE := 30.0
const MAX_SIDE_SPEED := 13.0
const SIDE_ACCEL := 45.0

const CLOSE_GAP := 1.2
const COMBO_TIME := 4.0
const MAX_COMBO := 10

const PORT := 7777
const MAX_PLAYERS := 32
const SEND_INTERVAL := 0.05

const BEND := preload("res://bend.gdshader")

var speed: float
var side_speed: float
var score: int
var best := 0
var combo: int
var combo_left: float
var crashed: bool
## Metres driven along the road, and seconds since it opened. Traffic is worked
## out from these alone, so players who share a clock see the same traffic.
var distance := 0.0
var clock := 0.0
var traffic: Array[Dictionary] = []
## Other players by peer id.
var others := {}
var synced := false
var send_left := 0.0
## Fingers on the screen by index. The first touch switches to automatic throttle.
var fingers := {}
var touch_mode := false
var player := Cars.make(Cars.BMW, Color(0.02, 0.22, 0.75))
var scenery := Node3D.new()
## Drawn in this order; each has update(game), called every frame.
var effects: Array[Node3D] = [
	preload("res://forest.gd").new(), preload("res://particles.gd").new(),
	preload("res://reflection.gd").new(), preload("res://post.gd").new()]
var sun_yaw: float
## Steps taken down from full quality, and when to check the frame rate next, in ms.
var quality_drops := 0
var next_check := Time.get_ticks_msec() + 6000 # the first seconds stutter while shaders compile

@onready var camera: Camera3D = $Camera
@onready var sun: DirectionalLight3D = $Sun
@onready var status: Label = $HUD/Net/Status
@onready var address: LineEdit = $HUD/Net/Row/Address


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
	for lane in LANE_SPEEDS.size():
		for i in CARS_PER_LANE:
			var look := hash(Vector2i(lane, i))
			# Trucks and vans keep to the slow side.
			var kinds: Array = [Cars.SEDAN, Cars.SEDAN, Cars.SUV] if lane < 2 else [Cars.SEDAN, Cars.SUV, Cars.VAN, Cars.TRUCK]
			var kind: int = kinds[(i + lane) % kinds.size()]
			var paint: Color = Color(0.75, 0.75, 0.73) if kind == Cars.TRUCK else TRAFFIC_PAINTS[look % TRAFFIC_PAINTS.size()]
			var node := Cars.make(kind, paint)
			add_child(node)
			traffic.append({"node": node, "size": Cars.SPECS[kind].size, "lane": lane, "index": i, "slot": 0, "gap": INF})
	add_child(preload("res://radio.gd").new())
	$HUD/Net/Row/Host.pressed.connect(host)
	$HUD/Net/Row/Join.pressed.connect(func(): join(address.text))
	address.text_submitted.connect(join)
	multiplayer.connection_failed.connect(leave.bind("Could not reach that host"))
	multiplayer.server_disconnected.connect(leave.bind("The host left"))
	multiplayer.peer_disconnected.connect(remove_other)
	if OS.has_feature("web"):
		$HUD/Net.hide() # browsers have no UDP sockets and cannot reach the Spotify app
		sun.directional_shadow_max_distance = 120.0
		get_viewport().msaa_3d = Viewport.MSAA_2X
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	get_window().size_changed.connect(fit_screen)
	fit_screen()
	restart()


func restart() -> void:
	speed = MIN_SPEED
	side_speed = 0.0
	score = 0
	combo = 1
	combo_left = 0.0
	crashed = false
	# The shoulder is always clear of traffic. Rejoin whoever is furthest ahead.
	player.position = Vector3(ROAD_HALF - CAR.x / 2 - 0.3, 0, 0)
	player.rotation = Vector3.ZERO
	for id in others:
		distance = maxf(distance, others[id].distance)
	for car in traffic:
		car.gap = INF
	$HUD/Message.text = "Cut close to traffic to score\nWASD, arrows, gamepad or touch"


func fit_screen() -> void:
	var portrait := get_window().size.y > get_window().size.x
	get_window().content_scale_size = Vector2i(720, 1280) if portrait else Vector2i(1280, 720)
	camera.keep_aspect = Camera3D.KEEP_WIDTH if portrait else Camera3D.KEEP_HEIGHT


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		touch_mode = true
		if event.pressed:
			fingers[event.index] = event.position.x
			if crashed:
				restart()
		else:
			fingers.erase(event.index)


## Left half steers left, right half steers right, both at once brakes.
func touch_input() -> Vector2:
	var middle := get_viewport().get_visible_rect().size.x / 2
	var left := fingers.values().any(func(x): return x < middle)
	var right := fingers.values().any(func(x): return x >= middle)
	return Vector2(float(right) - float(left), -1.0 if left and right else 1.0)


func _process(delta: float) -> void:
	var throttle := 0.0
	var steer := 0.0
	if not address.has_focus():
		if crashed and Input.is_action_just_pressed("ui_accept"):
			restart()
		throttle = Input.get_axis("ui_down", "ui_up")
		steer = Input.get_axis("ui_left", "ui_right")
		if touch_mode:
			var touch := touch_input()
			steer += touch.x
			throttle = touch.y
	check_frame_rate()
	# Capped so a frame hitch cannot jump the player through a car.
	step(minf(delta, 0.05), throttle, steer)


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
			2: effects[2].mirror.cull_mask = 0 # puddles reflect only the sky
			3:
				get_viewport().scaling_3d_scale = 0.5
				$WorldEnvironment.environment.volumetric_fog_enabled = false
				$WorldEnvironment.environment.ssao_enabled = false


func step(delta: float, throttle: float, steer: float) -> void:
	clock += delta
	if not crashed:
		drive(delta, throttle, steer)
	distance += speed * delta

	scenery.position.z = fmod(distance, SEGMENT)
	RenderingServer.global_shader_parameter_set("road_phase", road_phase())
	RenderingServer.global_shader_parameter_set("road_s", fmod(distance, ROAD_PERIOD))
	sun.rotation.y = sun_yaw + atan(heading())
	for car in traffic:
		move_traffic(car)
	for id in others:
		move_other(others[id], delta)
	send_state(delta)

	camera.position.x = lerpf(camera.position.x, player.position.x, 1.0 - exp(-8.0 * delta))
	roll(player, distance, speed, throttle < 0.0)
	# Ride the road: lean with half the bank and feel the bumps from the seat.
	var bank := -curvature() * BANK
	camera.position.y = 2.6 + bank * camera.position.x + bump(distance) * 0.6
	camera.rotation.z = atan(bank) / 2
	camera.fov = remap(maxf(speed, MIN_SPEED), MIN_SPEED, TOP_SPEED, 65.0, 95.0)
	for effect in effects:
		effect.update(self)
	$HUD/Speed.text = "%d km/h" % (speed * 3.6)
	$HUD/Score.text = "%d   x%d\nBest %d" % [score, combo, best]
	for id in others:
		$HUD/Score.text += "\n%s  %d" % [others[id].tag.text, others[id].score]


func drive(delta: float, throttle: float, steer: float) -> void:
	if throttle < 0.0:
		speed += throttle * BRAKE * delta
	else:
		speed += (throttle * ACCEL * (1.0 - speed / TOP_SPEED) - 1.0) * delta
	speed = maxf(speed, MIN_SPEED)

	side_speed = move_toward(side_speed, steer * MAX_SIDE_SPEED, SIDE_ACCEL * delta)
	player.position.x += (side_speed - curvature() * (speed * speed - 9.8 * BANK) * CURVE_PUSH) * delta
	var limit := ROAD_HALF - CAR.x / 2
	if absf(player.position.x) > limit:
		player.position.x = clampf(player.position.x, -limit, limit)
		side_speed = 0.0
		speed = maxf(speed - BRAKE * delta, MIN_SPEED)
		combo = 1
	player.rotation = Vector3(0, -side_speed * 0.015, -side_speed * 0.004)

	combo_left -= delta
	if combo_left <= 0.0:
		combo = 1
		if speed > MIN_SPEED:
			$HUD/Message.text = ""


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


## Each lane is an endless row of numbered slots moving at the lane's speed.
## A node shows one slot and jumps to a new one ahead once its car is far behind.
func move_traffic(car: Dictionary) -> void:
	var node: Node3D = car.node
	var moved: float = distance - LANE_SPEEDS[car.lane] * clock
	var first := floori(moved / SPACING) - 1
	var slot: int = first + posmod(car.index - first, CARS_PER_LANE)
	if slot != car.slot:
		car.slot = slot
		car.gap = INF
	var stray: float = (hash(Vector2i(car.lane, slot)) % 1000 / 500.0 - 1.0) * STRAY
	node.position = Vector3((car.lane - (LANE_SPEEDS.size() - 1) / 2.0) * LANE_WIDTH, 0, moved - slot * SPACING - stray)
	if crashed:
		return
	if absf(node.position.z) < (CAR.z + car.size.z) / 2:
		car.gap = minf(car.gap, absf(node.position.x - player.position.x) - (CAR.x + car.size.x) / 2)
		if car.gap < 0.0:
			crash()
	elif node.position.z > 0.0:
		if car.gap < CLOSE_GAP:
			close_pass(car.gap)
		car.gap = INF


func close_pass(gap: float) -> void:
	# Closer and faster both pay more: 100 points at most, times the combo.
	var points := roundi(100.0 * (1.0 - gap / CLOSE_GAP * 0.5) * speed / TOP_SPEED) * combo
	score += points
	combo = mini(combo + 1, MAX_COMBO)
	combo_left = COMBO_TIME
	$HUD/Message.text = "+%d" % points


func crash() -> void:
	crashed = true
	speed = 0.0
	side_speed = 0.0
	combo = 1
	best = maxi(best, score)
	$HUD/Message.text = "CRASHED   %d points\nTap, Enter, Space or gamepad A to go again" % score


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
