extends Node3D
## Endless highway. The player stays at z = 0 and the world moves past (+z is
## behind), so positions never grow large enough to lose float precision.

const CAR := Vector3(1.9, 1.3, 4.5)
const LANE_WIDTH := 3.6
## Traffic speed per lane in m/s, left to right. One speed per lane means
## traffic never runs into itself.
const LANE_SPEEDS := [26.0, 24.0, 21.0, 18.0]
## The shoulders are wider than a car, so there is always a way through.
const ROAD_HALF := 10.2
const CARS_PER_LANE := 7
const SEGMENT := 12.0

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

var speed: float
var side_speed: float
var score: int
var best := 0
var combo: int
var combo_left: float
var crashed: bool
var traffic: Array[Dictionary] = []
var player := make_car(Color.CRIMSON)
var scenery := Node3D.new()

@onready var camera: Camera3D = $Camera


func _ready() -> void:
	var wasd := {"ui_up": KEY_W, "ui_down": KEY_S, "ui_left": KEY_A, "ui_right": KEY_D}
	for action in wasd:
		var key := InputEventKey.new()
		key.physical_keycode = wasd[action]
		InputMap.action_add_event(action, key)
	add_child(player)
	build_road()
	for lane in LANE_SPEEDS.size():
		for i in CARS_PER_LANE:
			var node := make_car(Color.from_hsv(randf(), 0.3, randf_range(0.3, 0.9)))
			add_child(node)
			traffic.append({"node": node, "lane": lane, "gap": INF})
	restart()


func restart() -> void:
	speed = MIN_SPEED
	side_speed = 0.0
	score = 0
	combo = 1
	combo_left = 0.0
	crashed = false
	player.position = Vector3(LANE_WIDTH / 2, 0, 0)
	player.rotation = Vector3.ZERO
	# Park everything just ahead of the player first so respawn() stacks from there.
	for car in traffic:
		car.node.position.z = -60.0
	for car in traffic:
		respawn(car)
	$HUD/Message.text = "Cut close to traffic to score\nWASD / arrows / gamepad"


func _process(delta: float) -> void:
	if crashed:
		if Input.is_action_just_pressed("ui_accept"):
			restart()
		return
	# Capped so a frame hitch cannot jump the player through a car.
	step(minf(delta, 0.05), Input.get_axis("ui_down", "ui_up"), Input.get_axis("ui_left", "ui_right"))


func step(delta: float, throttle: float, steer: float) -> void:
	if throttle < 0.0:
		speed += throttle * BRAKE * delta
	else:
		speed += (throttle * ACCEL * (1.0 - speed / TOP_SPEED) - 1.0) * delta
	speed = maxf(speed, MIN_SPEED)

	side_speed = move_toward(side_speed, steer * MAX_SIDE_SPEED, SIDE_ACCEL * delta)
	player.position.x += side_speed * delta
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
		$HUD/Message.text = "" if speed > MIN_SPEED else $HUD/Message.text

	scenery.position.z = fmod(scenery.position.z + speed * delta, SEGMENT)
	for car in traffic:
		move_traffic(car, delta)
		if crashed:
			break

	camera.position.x = lerpf(camera.position.x, player.position.x, 1.0 - exp(-8.0 * delta))
	camera.fov = remap(speed, MIN_SPEED, TOP_SPEED, 65.0, 95.0)
	$HUD/Speed.text = "%d km/h" % (speed * 3.6)
	$HUD/Score.text = "%d   x%d\nBest %d" % [score, combo, best]


func move_traffic(car: Dictionary, delta: float) -> void:
	var node: Node3D = car.node
	node.position.z += (speed - LANE_SPEEDS[car.lane]) * delta
	if absf(node.position.z) < CAR.z:
		car.gap = minf(car.gap, absf(node.position.x - player.position.x) - CAR.x)
		if car.gap < 0.0:
			crash()
	elif node.position.z > 0.0:
		if car.gap < CLOSE_GAP:
			close_pass(car.gap)
		car.gap = INF
		if node.position.z > 30.0:
			respawn(car)


func close_pass(gap: float) -> void:
	# Closer and faster both pay more: 100 points at most, times the combo.
	var points := roundi(100.0 * (1.0 - gap / CLOSE_GAP * 0.5) * speed / TOP_SPEED) * combo
	score += points
	combo = mini(combo + 1, MAX_COMBO)
	combo_left = COMBO_TIME
	$HUD/Message.text = "+%d" % points


func crash() -> void:
	crashed = true
	best = maxi(best, score)
	$HUD/Message.text = "CRASHED   %d points\nEnter / Space / gamepad A to go again" % score


## Moves a car to the back of the queue ahead in its own lane.
func respawn(car: Dictionary) -> void:
	var farthest := -60.0
	for other in traffic:
		if other.lane == car.lane:
			farthest = minf(farthest, other.node.position.z)
	car.node.position = Vector3(
		(car.lane - (LANE_SPEEDS.size() - 1) / 2.0) * LANE_WIDTH, 0, farthest - randf_range(30.0, 110.0))
	car.gap = INF


func build_road() -> void:
	add_child(make_box(Vector3(400, 0.1, 1400), Color(0.16, 0.2, 0.14), Vector3(0, -0.15, 0)))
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


func make_box(size: Vector3, color: Color, at: Vector3, glow := false) -> MeshInstance3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.emission_enabled = glow
	material.emission = color
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = material
	var box := MeshInstance3D.new()
	box.mesh = mesh
	box.position = at
	return box
