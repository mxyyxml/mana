extends SceneTree
## Run: godot --headless --script test.gd

var failed := false


func check(ok: bool, what: String) -> void:
	print("ok    " if ok else "FAIL  ", what)
	failed = failed or not ok


## Passes one car at the given gap between bodywork, with other traffic out of reach.
func pass_car(game: Node, gap: float) -> void:
	for car in game.traffic:
		car.node.position.z = -5000.0
		car.gap = INF
	game.speed = 60.0
	game.side_speed = 0.0
	var target: Dictionary = game.traffic[7]
	target.node.position.z = -10.0
	game.player.position.x = target.node.position.x + game.CAR.x + gap
	for i in 40:
		if not game.crashed:
			game.step(1.0 / 60, 0.0, 0.0)


func _initialize() -> void:
	var game: Node = load("res://main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	game.set_process(false)

	game.restart()
	pass_car(game, 1.5)
	check(game.score == 0 and not game.crashed, "a wide pass scores nothing")

	pass_car(game, 0.3)
	var first: int = game.score
	check(first > 0 and game.combo == 2, "a close pass scores once and raises the combo")
	pass_car(game, 0.3)
	check(game.score - first > first, "the combo multiplies the next pass")

	for i in 300:
		game.step(1.0 / 60, 0.0, 0.0)
		for car in game.traffic:
			car.node.position.z = -5000.0
	check(game.combo == 1, "the combo expires")

	var total: int = game.score
	pass_car(game, -0.2)
	check(game.crashed and game.best == total, "contact crashes and keeps the best score")

	game.restart()
	check(game.score == 0 and not game.crashed, "restart begins a new run")
	for i in 36000:
		game.player.position.x = 9.2 # right shoulder
		game.step(1.0 / 60, 1.0, 0.0)
	var spaced := true
	for a in game.traffic:
		for b in game.traffic:
			if a.node != b.node and a.lane == b.lane and absf(a.node.position.z - b.node.position.z) < 29.0:
				spaced = false
	check(not game.crashed and spaced, "ten minutes flat out on the shoulder is clear and traffic stays spaced")
	print("top speed %d km/h" % (game.speed * 3.6))
	quit(1 if failed else 0)
