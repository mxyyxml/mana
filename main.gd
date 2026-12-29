extends Node3D
## Endless highway. The player stays at z = 0 and the world moves past (+z is
## behind), so positions never grow large enough to lose float precision.
## Everything is simulated on a straight road; bend.gdshader draws the curves.

const CAR := Vector3(1.9, 1.3, 4.5)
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

## The road's centreline is two sine waves added together: width and length in m.
const CURVE_SIZE := Vector2(100, 12)
const CURVE_LENGTH := Vector2(250, 110)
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
var player := make_bmw(Color(0.02, 0.2, 0.65))
var scenery := Node3D.new()

@onready var camera: Camera3D = $Camera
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
	build_road()
	for lane in LANE_SPEEDS.size():
		for i in CARS_PER_LANE:
			var look := hash(Vector2i(lane, i))
			var node := make_car(Color.from_hsv(look % 100 / 100.0, 0.3, 0.3 + look / 100 % 60 / 100.0))
			add_child(node)
			traffic.append({"node": node, "lane": lane, "index": i, "slot": 0, "gap": INF})
	add_child(preload("res://radio.gd").new())
	$HUD/Net/Row/Host.pressed.connect(host)
	$HUD/Net/Row/Join.pressed.connect(func(): join(address.text))
	address.text_submitted.connect(join)
	multiplayer.connection_failed.connect(leave.bind("Could not reach that host"))
	multiplayer.server_disconnected.connect(leave.bind("The host left"))
	multiplayer.peer_disconnected.connect(remove_other)
	if OS.has_feature("web"):
		$HUD/Net.hide() # browsers have no UDP sockets and cannot reach the Spotify app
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
	# Capped so a frame hitch cannot jump the player through a car.
	step(minf(delta, 0.05), throttle, steer)


func step(delta: float, throttle: float, steer: float) -> void:
	clock += delta
	if not crashed:
		drive(delta, throttle, steer)
	distance += speed * delta

	scenery.position.z = fmod(distance, SEGMENT)
	RenderingServer.global_shader_parameter_set("road_phase", road_phase())
	for car in traffic:
		move_traffic(car)
	for id in others:
		move_other(others[id], delta)
	send_state(delta)

	camera.position.x = lerpf(camera.position.x, player.position.x, 1.0 - exp(-8.0 * delta))
	camera.fov = remap(maxf(speed, MIN_SPEED), MIN_SPEED, TOP_SPEED, 65.0, 95.0)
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
	player.position.x += (side_speed - curvature() * speed * speed * CURVE_PUSH) * delta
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
	if absf(node.position.z) < CAR.z:
		car.gap = minf(car.gap, absf(node.position.x - player.position.x) - CAR.x)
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
	var node := make_bmw(Color.from_hsv(id % 360 / 360.0, 0.8, 0.6))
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
	other.node.rotation = Vector3(0, -other.side * 0.015, -other.side * 0.004)


func remove_other(id: int) -> void:
	if id in others:
		others[id].node.queue_free()
		others.erase(id)


func build_road() -> void:
	add_child(make_box(Vector3(3000, 0.1, 1400), Color(0.16, 0.2, 0.14), Vector3(0, -0.15, 0)))
	add_child(make_box(Vector3(ROAD_HALF * 2, 0.1, 1400), Color(0.13, 0.13, 0.15), Vector3(0, -0.05, 0)))
	var lanes_half := LANE_SPEEDS.size() * LANE_WIDTH / 2
	for side in [-1, 1]:
		add_child(make_box(Vector3(0.15, 0.02, 1400), Color.WHITE, Vector3(side * lanes_half, 0.01, 0)))
		add_child(make_box(Vector3(0.2, 0.8, 1400), Color(0.55, 0.55, 0.6), Vector3(side * (ROAD_HALF + 0.1), 0.4, 0)))
	add_child(scenery)
	for i in 50:
		var z := 24.0 - i * SEGMENT
		for line in range(1, LANE_SPEEDS.size()):
			scenery.add_child(make_box(Vector3(0.15, 0.02, 4), Color.WHITE, Vector3(line * LANE_WIDTH - lanes_half, 0.01, z)))
		for side in [-1, 1]:
			scenery.add_child(make_box(Vector3(0.15, 5, 0.15), Color(0.3, 0.3, 0.35), Vector3(side * (ROAD_HALF + 0.6), 2.5, z)))


func make_car(color: Color) -> Node3D:
	var car := Node3D.new()
	car.add_child(make_box(Vector3(CAR.x, 0.6, CAR.z), color, Vector3(0, 0.55, 0)))
	car.add_child(make_box(Vector3(1.6, 0.5, 2.2), Color(0.05, 0.05, 0.08), Vector3(0, 1.05, 0.2)))
	for x in [-0.65, 0.65]:
		car.add_child(make_box(Vector3(0.4, 0.15, 0.05), Color.RED, Vector3(x, 0.65, CAR.z / 2), true))
	for x in [-0.8, 0.8]:
		for z in [-1.4, 1.4]:
			car.add_child(make_box(Vector3(0.25, 0.6, 0.6), Color.BLACK, Vector3(x, 0.3, z)))
	return car


## A BMW M3 sedan, sized to fit the CAR hitbox.
func make_bmw(paint: Color) -> Node3D:
	var car := Node3D.new()
	var body: Array[PackedVector3Array] = []
	# Cross-sections from nose to tail: z, half width, shoulder height, top height.
	for s in [
		[-2.25, 0.74, 0.60, 0.68], [-2.05, 0.88, 0.67, 0.76], [-1.4, 0.95, 0.75, 0.87],
		[-0.7, 0.91, 0.78, 0.95], [0.9, 0.91, 0.82, 0.97], [1.4, 0.95, 0.85, 1.0],
		[2.1, 0.91, 0.86, 1.03], [2.25, 0.86, 0.80, 0.97],
	]:
		var w: float = s[1]
		body.append(PackedVector3Array([
			Vector3(-w * 0.94, 0.2, s[0]), Vector3(-w, 0.45, s[0]), Vector3(-w, s[2], s[0]), Vector3(-w + 0.1, s[3], s[0]),
			Vector3(w - 0.1, s[3], s[0]), Vector3(w, s[2], s[0]), Vector3(w, 0.45, s[0]), Vector3(w * 0.94, 0.2, s[0])]))
	car.add_child(make_hull(body, paint))
	var glass := cabin_ring(0.92, 0.82, -0.9, 1.7)
	var roof := cabin_ring(1.36, 0.62, -0.1, 0.95)
	car.add_child(make_hull([glass, roof], Color(0.03, 0.03, 0.05)))
	car.add_child(make_hull([roof, cabin_ring(1.41, 0.56, 0.0, 0.85)], paint))

	var black := Color(0.02, 0.02, 0.02)
	car.add_child(make_box(Vector3(1.5, 0.22, 0.06), black, Vector3(0, 0.31, 2.25))) # diffuser
	car.add_child(make_box(Vector3(1.4, 0.04, 0.14), black, Vector3(0, 1.04, 2.16))) # boot spoiler
	car.add_child(make_box(Vector3(0.5, 0.13, 0.02), Color.WHITE, Vector3(0, 0.62, 2.26))) # plate
	for side in [-1, 1]:
		# L-shaped tail lights
		car.add_child(make_box(Vector3(0.42, 0.06, 0.05), Color.RED, Vector3(side * 0.6, 0.74, 2.25), true))
		car.add_child(make_box(Vector3(0.08, 0.16, 0.05), Color.RED, Vector3(side * 0.77, 0.79, 2.25), true))
		for x in [0.42, 0.58]:
			car.add_child(make_disc(0.055, 0.12, Color(0.7, 0.7, 0.72), Vector3(side * x, 0.3, 2.25), Vector3.RIGHT))
		# Tall kidney grilles and headlights
		car.add_child(make_box(Vector3(0.24, 0.34, 0.06), black, Vector3(side * 0.15, 0.47, -2.25)))
		car.add_child(make_box(Vector3(0.32, 0.08, 0.06), Color.WHITE, Vector3(side * 0.54, 0.58, -2.23), true))
		car.add_child(make_box(Vector3(0.16, 0.1, 0.2), black, Vector3(side * 0.87, 1.0, -0.55))) # mirror
		for z in [-1.4, 1.4]:
			car.add_child(make_disc(0.34, 0.24, black, Vector3(side * 0.84, 0.34, z), Vector3.BACK))
			car.add_child(make_disc(0.23, 0.25, Color(0.6, 0.6, 0.63), Vector3(side * 0.84, 0.34, z), Vector3.BACK))
	var badge := Label3D.new()
	badge.text = "M3"
	badge.font_size = 64
	badge.pixel_size = 0.0018
	badge.visibility_range_end = 10.0 # labels do not bend with the road
	badge.position = Vector3(0.5, 0.87, 2.262)
	car.add_child(badge)
	return car


func cabin_ring(y: float, half_width: float, front: float, back: float) -> PackedVector3Array:
	return PackedVector3Array([
		Vector3(-half_width, y, front), Vector3(half_width, y, front), Vector3(half_width, y, back), Vector3(-half_width, y, back)])


## Skins a solid over rings of matching points and caps both ends.
func make_hull(rings: Array[PackedVector3Array], color: Color) -> MeshInstance3D:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_smooth_group(-1) # flat shading
	var count := rings[0].size()
	for r in rings.size() - 1:
		for i in count:
			var j := (i + 1) % count
			for v in [rings[r][i], rings[r][j], rings[r + 1][j], rings[r][i], rings[r + 1][j], rings[r + 1][i]]:
				surface.add_vertex(v)
	var last := rings[-1]
	for i in range(1, count - 1):
		for v in [rings[0][0], rings[0][i + 1], rings[0][i], last[0], last[i], last[i + 1]]:
			surface.add_vertex(v)
	surface.generate_normals()
	var material := make_material(color)
	material.set_shader_parameter("metallic", 0.4)
	material.set_shader_parameter("roughness", 0.3)
	surface.set_material(material)
	var hull := MeshInstance3D.new()
	hull.mesh = surface.commit()
	hull.extra_cull_margin = 500.0
	return hull


func make_disc(radius: float, width: float, color: Color, at: Vector3, turn_axis: Vector3) -> MeshInstance3D:
	var disc := make_box(Vector3.ONE, color, at)
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = width
	mesh.material = disc.mesh.material
	disc.mesh = mesh
	disc.rotate(turn_axis, PI / 2)
	return disc


func make_box(size: Vector3, color: Color, at: Vector3, glow := false) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	if size.z > 100.0:
		mesh.subdivide_depth = 200 # enough points to bend smoothly
	mesh.material = make_material(color)
	mesh.material.set_shader_parameter("glow", float(glow))
	var box := MeshInstance3D.new()
	box.mesh = mesh
	box.position = at
	box.extra_cull_margin = 500.0 # the shader moves it sideways
	return box


func make_material(color: Color) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = BEND
	material.set_shader_parameter("albedo", color)
	return material
