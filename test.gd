extends SceneTree
## Run: godot --headless --script test.gd

var failed := false


func check(ok: bool, what: String) -> void:
	print("ok    " if ok else "FAIL  ", what)
	failed = failed or not ok


## Passes one car in the second lane on its right, at the given gap between bodywork.
## Everything else is taken off the road meanwhile.
func pass_car(game: Node, gap: float) -> void:
	game.traffic.empty = 0
	game.step(0.0, 0.0, 0.0)
	game.speed = 60.0
	var car: Dictionary = {}
	for other in game.traffic.cars:
		other.gap = INF
		if car.is_empty() and other.lane == 1 and other.node.position.z < -60.0 and other.node.position.z > -400.0 \
				and other.node.visible and quiet(game, other):
			car = other
	game.distance += -car.node.position.z - 10.0
	var everyone: Array[Dictionary] = game.traffic.cars
	game.traffic.cars = [car] as Array[Dictionary]
	for i in 30:
		game.combo_left = maxf(game.combo_left, 0.5)
		var beside: float = game.traffic.lane_x(1, game.LANE_WIDTH) + 0.16 * sin((game.clock + 1.0 / 60) * 0.4 + car.slot * 2.4 + 1)
		game.player.position.x = beside + (game.HIT_WIDTH + car.size.x) / 2 + gap + game.curvature() * (game.speed ** 2 - 9.8 * game.BANK) * game.CURVE_PUSH / 60
		game.last_pass = {-1: 99.0, 1: 99.0}
		game.step(1.0 / 60, 0.0, 0.0)
		if game.crashed:
			break
	game.traffic.cars = everyone


## Whether a car stays in its lane for the next few seconds.
func quiet(game: Node, car: Dictionary) -> bool:
	return range(8).all(func(i): return game.traffic.lane_change(car.lane, car.slot, game.clock + i * 0.25) == Vector2.ZERO)


func run_solo() -> Node:
	var game: Node = load("res://main.tscn").instantiate()
	game.save_path = "user://test_save.cfg"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(game.save_path))
	root.add_child(game)
	return game


func tap(at: Vector2) -> void:
	for down in [true, false]:
		var touch := InputEventScreenTouch.new()
		touch.position = root.get_final_transform() * at
		touch.pressed = down
		Input.parse_input_event(touch)
		Input.flush_buffered_events()
		await process_frame


func saved_best(game: Node) -> int:
	var file := ConfigFile.new()
	file.load(game.save_path)
	return file.get_value("save", "best", -1)


func new_game(name: String) -> Node:
	var holder := Node.new()
	holder.name = name
	root.add_child(holder)
	set_multiplayer(MultiplayerAPI.create_default_interface(), holder.get_path())
	var game: Node = load("res://main.tscn").instantiate()
	game.save_path = "user://test_save_%s.cfg" % name
	holder.add_child(game)
	return game


func test_multiplayer() -> void:
	var a := new_game("A")
	var b := new_game("B")
	a.distance = 5000.0
	a.clock = 77.0
	a.host()
	b.join("127.0.0.1")
	await create_timer(2.0).timeout
	check(a.others.size() == 1 and b.others.size() == 1, "two players see each other")
	if b.others.is_empty():
		return
	check(absf(a.clock - b.clock) < 0.1, "they share a clock")
	check(absf(a.others.values()[0].distance - b.distance) < 5.0, "the host sees the guest where it is")
	var worst := 0.0
	var compared := 0
	for car in a.traffic.cars:
		for twin in b.traffic.cars:
			if car.lane == twin.lane and car.slot == twin.slot:
				compared += 1
				worst = maxf(worst, absf((a.distance - car.node.position.z) - (b.distance - twin.node.position.z)))
				worst = maxf(worst, absf(car.node.position.x - twin.node.position.x))
				if car.node.visible != twin.node.visible:
					worst = INF
	check(compared > 20 and worst < 3.0, "they see the same traffic (%d cars, %.2f m apart at worst)" % [compared, worst])
	a.leave("")
	await create_timer(0.5).timeout
	check(b.others.is_empty() and not b.synced, "the guest carries on alone when the host leaves")


func _initialize() -> void:
	var game := run_solo()
	await process_frame
	game.set_process(false)

	for kind in game.Cars.SPECS:
		var arrays: Array = game.Cars.build(kind).surface_get_arrays(0)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var bounds := AABB(points[0], Vector3.ZERO)
		var roof_up := true
		for i in points.size():
			bounds = bounds.expand(points[i])
			if points[i].y > game.Cars.SPECS[kind].cabin[1] + 0.03 and roundi(arrays[Mesh.ARRAY_TEX_UV2][i].y) == game.Cars.CABIN:
				roof_up = roof_up and arrays[Mesh.ARRAY_NORMAL][i].y > 0.0
		var size: Vector3 = game.Cars.SPECS[kind].size
		check(roof_up and absf(bounds.size.z - size.z) < 0.25 and bounds.size.y <= size.y + 0.1, "vehicle %d is right way out and fits its box %s" % [kind, bounds.size])

	pass_car(game, 1.5)
	check(game.score == 0 and not game.crashed, "a wide pass scores nothing")

	pass_car(game, 0.3)
	var first: int = game.score
	check(first > 0 and game.combo == 2, "a close pass scores once and raises the combo")
	pass_car(game, 0.3)
	check(game.score - first > first, "the combo multiplies the next pass")
	var before_insane: int = game.score
	game.combo = 1
	pass_car(game, 0.1)
	check(game.score - before_insane > first, "a closer pass pays more")

	for i in 300:
		game.player.position.x = 9.2
		game.crashed = false
		game.step(1.0 / 60, 0.0, 0.0)
	check(game.combo == 1, "the combo expires")

	var shoulder_score: int = game.score
	game.player.position.x = 9.0
	game.passed({"node": game.traffic.cars[0].node, "gap": 0.1, "size": Vector3.ONE, "slot": 1, "lane": 3})
	check(game.score == shoulder_score, "a pass from the shoulder pays nothing")

	game.player.position.x = 0.0
	game.combo = 1
	game.last_pass = {-1: 0.1, 1: 99.0}
	game.traffic.cars[0].node.position.x = 3.0
	game.passed({"node": game.traffic.cars[0].node, "gap": 0.3, "size": Vector3.ONE, "slot": 1, "lane": 2})
	check(game.combo == 3, "threading two cars raises the combo by two")

	game.combo = 1
	var total: int = game.score
	pass_car(game, -0.2)
	check(game.crashed and game.best == total, "contact crashes and keeps the best score")
	game.try_restart()
	check(game.crashed, "a panicked tap does not skip the results")
	for i in 240:
		game.step(1.0 / 60, 1.0, 0.0)
	check(game.speed == 0.0 and absf(game.player.position.x) > 8.4, "the wreck ends up on the shoulder")
	check(saved_best(game) == total, "the best score is still there next time")

	game.best = 20000
	var next: Button = game.get_node("HUD/Card/Panel/Rows/Paint/Next")
	await process_frame # lets the card lay itself out
	await tap(next.get_global_rect().get_center())
	check(game.crashed and game.paint == 1, "tapping a paint picks it and stays on the results")
	await tap(Vector2(20, 300))
	check(game.score == 0 and not game.crashed, "restart begins a new run")

	# Lane changes: watch the traffic itself for ten minutes.
	var closest := INF
	var changes := 0
	for second in 2400:
		game.clock += 0.25
		game.distance += 14.0
		game.traffic.update(game, 0.0)
		game.crashed = false
		for a in game.traffic.cars:
			if absf(a.node.position.x - game.traffic.lane_x(a.lane, game.LANE_WIDTH)) > 1.0:
				changes += 1
			for b in game.traffic.cars:
				if a.node != b.node and absf(a.node.position.x - b.node.position.x) < 2.3:
					closest = minf(closest, absf(a.node.position.z - b.node.position.z) - (a.size.z + b.size.z) / 2)
	check(changes > 100 and closest > 4.0, "traffic changes lanes without ever touching (%d sightings, %.1f m at the closest)" % [changes, closest])
	game.restart()

	game.speed = 80.0
	game.player.position.x = 0.0
	game.distance = PI / 2 * 250.0 # sharpest left-hander
	game.wheel = 0.0
	game.side_speed = 0.0
	game.drive(0.1, 0.0, 0.0)
	check(game.curvature() < 0.0 and game.player.position.x > 0.0, "a left bend pushes the car right")

	var worst := 0.0
	for at in range(0, 5000, 50):
		game.distance = at - 0.5
		var before: float = game.heading()
		game.distance = at + 0.5
		var turned: float = game.heading() - before
		game.distance = at
		worst = maxf(worst, absf(turned - game.curvature()))
	check(worst < 1e-5, "curvature is the rate the heading turns")

	game.fingers = {0: Vector2(500, 480)}
	var touch: Vector2 = game.touch_input()
	check(touch.x < 0.0 and touch.x > -1.0 and touch.y == 1.0, "sliding a thumb left steers left, by how far it slid")
	game.fingers[0].y = 100.0
	game.touch_input()
	game.fingers[0].y = 160.0
	game.touch_input()
	check(game.touch_input().x > -1.0, "steering back answers at once after a long slide")
	game.fingers[1] = Vector2(900, 900)
	check(game.touch_input().y == -1.0, "a second finger brakes")
	game.free()
	await test_multiplayer()
	quit(1 if failed else 0)
