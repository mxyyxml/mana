extends Node3D
## Every other vehicle. Each lane is an endless row of numbered slots moving at the lane's
## speed, and everything a car does is worked out from its slot and the clock alone, so
## players who share a clock see the same traffic without sending it.

const Cars := preload("res://cars.gd")

## m/s, left to right, then the right and left shoulders, where broken-down cars stand.
## One speed per lane means traffic never runs into itself.
const SPEEDS := [26.0, 24.0, 21.0, 18.0, 0.0, 0.0]
const LANES := 4
## Metres between slots, how far each car strays from that, and nodes needed to fill the view.
const SPACING := [50.0, 50.0, 50.0, 50.0, 1300.0, 1700.0]
const STRAY := [10.0, 10.0, 10.0, 10.0, 300.0, 400.0]
const NODES := [11, 11, 11, 11, 3, 3]
const SHOULDER_X := 9.25

## Lane changes come in rounds. Within a round everyone moves over the same way, so two cars
## never dive for one space. A car signals, moves over, stays a while, and goes back.
const ROUND := 16.0
const CHANGE := 9.0
const CHANGERS := 35 # percent of cars that try each round
const ROOM := 15.0 # metres to leave in front and behind

## What people really buy: mostly white, silver, grey and black.
const PAINTS: Array[Color] = [
	Color(0.8, 0.8, 0.78), Color(0.8, 0.8, 0.78), Color(0.45, 0.46, 0.48), Color(0.45, 0.46, 0.48), Color(0.15, 0.16, 0.17),
	Color(0.05, 0.05, 0.06), Color(0.05, 0.05, 0.06), Color(0.4, 0.02, 0.02), Color(0.03, 0.08, 0.22), Color(0.3, 0.27, 0.2)]

var cars: Array[Dictionary] = []
## Percent of slots with nobody in them. Set before cars come into view.
var empty := 0


func _init() -> void:
	for lane in SPEEDS.size():
		for i in NODES[lane]:
			var kind := kind_of(lane, i)
			var paint: Color = Color(0.75, 0.75, 0.73) if kind == Cars.TRUCK else PAINTS[hash(Vector2i(lane, i)) % PAINTS.size()]
			var node := Cars.make(kind, paint)
			add_child(node)
			cars.append({"node": node, "size": Cars.SPECS[kind].size, "lane": lane, "index": i, "slot": 1 << 40, "gap": INF, "shove": 0.0})


## Trucks and vans keep to the slow side.
static func kind_of(lane: int, slot: int) -> int:
	var kinds: Array = [Cars.SEDAN, Cars.SEDAN, Cars.SUV] if lane < 2 else [Cars.SEDAN, Cars.SUV, Cars.VAN, Cars.TRUCK]
	if lane >= LANES:
		kinds = [Cars.VAN, Cars.SEDAN, Cars.SUV]
	return kinds[(posmod(slot, NODES[lane]) + lane) % kinds.size()]


## Metres along the road.
static func along(lane: int, slot: int, clock: float) -> float:
	return SPEEDS[lane] * clock + slot * SPACING[lane] + (hash(Vector2i(lane, slot)) % 1000 / 500.0 - 1.0) * STRAY[lane]


static func lane_x(lane: int, lane_width: float) -> float:
	if lane >= LANES:
		return SHOULDER_X if lane == LANES else -SHOULDER_X
	return (lane - (LANES - 1) / 2.0) * lane_width


## How far into the next lane a car is (-1 to 1), and which way it signals.
static func lane_change(lane: int, slot: int, clock: float) -> Vector2:
	var turn := floori(clock / ROUND)
	var way := 1 if turn % 2 == 0 else -1
	var chance := hash(Vector3i(lane, slot, turn))
	if lane >= LANES or lane + way < 0 or lane + way >= LANES or chance % 100 >= CHANGERS or kind_of(lane, slot) == Cars.TRUCK:
		return Vector2.ZERO
	var begin := turn * ROUND + (chance / 100 % 100) / 100.0 * (ROUND - CHANGE)
	var t := clock - begin
	if t < 0.0 or t > CHANGE or not has_room(lane, slot, lane + way, begin):
		return Vector2.ZERO
	var signalling := way if t < 3.3 else (-way if t > 5.0 and t < 8.3 else 0)
	return Vector2(way * (smoothstep(1.3, 3.3, t) - smoothstep(6.3, 8.3, t)), signalling)


static func has_room(lane: int, slot: int, into: int, begin: float) -> bool:
	var start := along(lane, slot, begin)
	var end := along(lane, slot, begin + CHANGE)
	var nearest := roundi((start - SPEEDS[into] * begin) / SPACING[into])
	for other in range(nearest - 2, nearest + 3):
		var before := start - along(into, other, begin)
		var after := end - along(into, other, begin + CHANGE)
		if before * after < 0.0 or minf(absf(before), absf(after)) < ROOM:
			return false
	return true


func update(game: Node3D, delta: float) -> void:
	for car in cars:
		move(car, game, delta)


func move(car: Dictionary, game: Node3D, delta: float) -> void:
	var node: MeshInstance3D = car.node
	var lane: int = car.lane
	# A node shows one slot, and jumps to a new one ahead once its car is far behind.
	var first := floori((game.distance - SPEEDS[lane] * game.clock) / SPACING[lane]) - 1
	var slot: int = first + posmod(car.index - first, NODES[lane])
	var fresh: bool = slot != car.slot
	if fresh:
		car.slot = slot
		car.gap = INF
		car.shove = 0.0
		node.visible = lane >= LANES or hash(Vector3i(slot, lane, 99)) % 100 >= empty

	var change := lane_change(lane, slot, game.clock)
	var x: float = lane_x(lane, game.LANE_WIDTH) + change.x * game.LANE_WIDTH
	if lane < LANES:
		x += 0.16 * sin(game.clock * 0.4 + slot * 2.4 + lane)
	# Knocked by the player: swerves away and straightens up.
	car.shove = move_toward(car.shove, 0.0, delta * 0.5)
	x += car.shove * absf(car.shove) * 0.9
	var drift: float = 0.0 if fresh or delta == 0.0 else clampf((x - node.position.x) / delta, -6.0, 6.0)
	node.position = Vector3(x, 0, game.distance - along(lane, slot, game.clock))
	node.rotation.y = lerpf(node.rotation.y, -drift / 26.0 + car.shove * 0.25 * sin(car.shove * 20.0), 1.0 - exp(-10.0 * delta))
	var material: ShaderMaterial = node.material_override
	material.set_shader_parameter("blinker", 2 if lane >= LANES else int(change.y))
	material.set_shader_parameter("brake", float(car.shove != 0.0))
	material.set_shader_parameter("rolling", float(lane < LANES))

	if game.crashed or not node.visible:
		return
	var reach: float = (game.CAR.z + car.size.z) / 2
	if absf(node.position.z) < reach:
		car.gap = minf(car.gap, absf(x - game.player.position.x) - (game.HIT_WIDTH + car.size.x) / 2)
		if car.gap < 0.0:
			game.crash(car)
	elif node.position.z > 0.0 and car.gap < INF:
		game.passed(car)
		car.gap = INF
