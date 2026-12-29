extends CanvasLayer
## Score, combo and call-outs drawn over the picture, plus the results card and the menu.

const BIG := preload("res://fonts/barlow-condensed-latin-700-italic.woff2")
const SMALL := preload("res://fonts/barlow-condensed-latin-600-normal.woff2")
const WHITE := Color(1, 0.98, 0.94)
const DIM := Color(1, 0.98, 0.94, 0.7)
const GOLD := Color(1, 0.8, 0.3)
const RED := Color(1, 0.33, 0.22)
## The multiplier heats up through these.
const HEAT: Array[Color] = [Color(1, 0.98, 0.94), Color(1, 0.85, 0.35), Color(1, 0.55, 0.15), Color(1, 0.25, 0.3), Color(1, 0.3, 0.75)]
const CALL_TIME := 1.1

var game: Node3D
var call_text := ""
var call_detail := ""
var call_color := WHITE
var call_age := CALL_TIME
var shown_score := 0.0
var pop := 0.0
var hint_left := 9.0

@onready var paper: Control = $Paper
@onready var card: Control = $Card
@onready var menu: Control = $Menu


func _ready() -> void:
	game = get_parent()
	paper.draw.connect(draw_paper)
	var rows := $Card/Panel/Rows
	rows.get_node("Paint/Previous").pressed.connect(func(): game.choose_paint(-1))
	rows.get_node("Paint/Next").pressed.connect(func(): game.choose_paint(1))
	rows.get_node("Again").pressed.connect(func(): game.try_restart())
	$MenuButton.pressed.connect(toggle_menu)
	$Menu/Panel/Rows/Resume.pressed.connect(toggle_menu)
	$Menu/Panel/Rows/Sound.pressed.connect(toggle_sound)


func toggle_menu() -> void:
	menu.visible = not menu.visible
	paper.queue_redraw()


func toggle_sound() -> void:
	AudioServer.set_bus_mute(0, not AudioServer.is_bus_mute(0))
	$Menu/Panel/Rows/Sound.text = "Sound: off" if AudioServer.is_bus_mute(0) else "Sound: on"


func update(delta: float) -> void:
	shown_score = lerpf(shown_score, game.score, 1.0 - exp(-12.0 * delta))
	if absf(shown_score - game.score) < 1.0:
		shown_score = game.score
	pop = move_toward(pop, 0.0, delta * 4.0)
	hint_left -= delta
	call_age += delta
	card.visible = game.crashed and game.crash_time > 1.1
	paper.queue_redraw()


func call_out(text: String, detail: String, color: Color) -> void:
	call_text = text
	call_detail = detail
	call_color = color
	call_age = 0.0


func bump_combo() -> void:
	pop = 1.0
	hint_left = 0.0


func show_results(results: Dictionary) -> void:
	var rows := $Card/Panel/Rows
	rows.get_node("Title").text = "New best!" if results.new_best else "Wrecked"
	rows.get_node("Title").add_theme_color_override("font_color", GOLD if results.new_best else RED)
	rows.get_node("Score").text = commas(results.score)
	rows.get_node("Best").text = "Best  " + commas(game.best)
	rows.get_node("Stats").text = "Top speed  %d km/h\nBest combo  x%d\nClose passes  %d\nDistance  %.1f km" % [
		results.top_speed * 3.6, results.top_combo, results.passes, results.metres / 1000.0]
	show_paint()


func show_paint() -> void:
	var rows := $Card/Panel/Rows
	rows.get_node("Paint/Name").text = game.PAINTS[game.paint][0]
	var next := ""
	for entry in game.PAINTS:
		if entry[2] > game.best:
			next = "%s unlocks at %s" % [entry[0], commas(entry[2])]
			break
	rows.get_node("Unlock").text = next


static func commas(number: int) -> String:
	var digits := str(number)
	for i in range(digits.length() - 3, 0, -3):
		digits = digits.insert(i, ",")
	return digits


func draw_paper() -> void:
	if card.visible or menu.visible:
		return
	var size := paper.size
	var middle := size.x / 2
	write(BIG, Vector2(middle, 74), commas(roundi(shown_score)), 68, WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	var ahead: bool = game.score > game.best and game.best > 0
	write(SMALL, Vector2(middle, 104), "NEW BEST" if ahead else "BEST  " + commas(game.best), 24, GOLD if ahead else DIM, HORIZONTAL_ALIGNMENT_CENTER)

	write(BIG, Vector2(size.x - 36, size.y - 40), "%d" % (game.speed * 3.6), 84, WHITE, HORIZONTAL_ALIGNMENT_RIGHT)
	write(SMALL, Vector2(size.x - 36, size.y - 14), "km/h", 24, DIM, HORIZONTAL_ALIGNMENT_RIGHT)
	var sound: Node3D = game.sound
	write(BIG, Vector2(size.x - 200, size.y - 40), str(sound.gear + 1), 44, DIM, HORIZONTAL_ALIGNMENT_RIGHT)
	var revs := clampf(sound.rpm / sound.REDLINE, 0.0, 1.0)
	paper.draw_rect(Rect2(size.x - 236, size.y - 28, 130, 6), Color(0, 0, 0, 0.35))
	paper.draw_rect(Rect2(size.x - 236, size.y - 28, 130 * revs, 6), RED if revs > 0.93 else WHITE)

	write(BIG, Vector2(36, size.y - 40), "x%.1f" % game.speed_bonus(), 44, WHITE)
	write(SMALL, Vector2(36, size.y - 14), "speed bonus", 24, DIM)
	var line := 40.0
	for id in game.others:
		write(SMALL, Vector2(36, line), "%s  %s" % [game.others[id].tag.text, commas(game.others[id].score)], 24, DIM)
		line += 28.0

	# All of this stays up in the sky, so it never hides the gap ahead.
	if not game.crashed:
		draw_combo(Vector2(middle, 168))
		if game.on_shoulder() and hint_left <= 0.0:
			write(SMALL, Vector2(middle, 212), "No points on the shoulder", 26, GOLD, HORIZONTAL_ALIGNMENT_CENTER)
		elif call_age < CALL_TIME:
			var fade := 1.0 - smoothstep(0.7, 1.0, call_age / CALL_TIME)
			var grow := 1.0 + 0.35 * maxf(0.0, 1.0 - call_age * 8.0)
			write(BIG, Vector2(middle, 222), call_text, int(36 * grow), Color(call_color, fade), HORIZONTAL_ALIGNMENT_CENTER)
			write(SMALL, Vector2(middle, 248), call_detail, 24, Color(DIM, DIM.a * fade), HORIZONTAL_ALIGNMENT_CENTER)
	if hint_left > 0.0 and not game.crashed:
		draw_hint(size, minf(hint_left, 1.0))


## The multiplier, with a bar that drains until it is lost.
func draw_combo(at: Vector2) -> void:
	if game.combo < 2:
		return
	var heat: float = (game.combo - 1.0) / (game.MAX_COMBO - 1.0) * (HEAT.size() - 1)
	var color := HEAT[int(heat)].lerp(HEAT[mini(int(heat) + 1, HEAT.size() - 1)], fmod(heat, 1.0))
	var left: float = clampf(game.combo_left / game.combo_time(), 0.0, 1.0)
	var alarm: bool = left < 0.3 and fmod(game.combo_left, 0.2) < 0.1
	write(BIG, at, "x%d" % game.combo, int(58 * (1.0 + 0.4 * pop * pop)), WHITE if alarm else color, HORIZONTAL_ALIGNMENT_CENTER)
	paper.draw_rect(Rect2(at + Vector2(-80, 10), Vector2(160, 8)), Color(0, 0, 0, 0.4))
	paper.draw_rect(Rect2(at + Vector2(-80 * left, 10), Vector2(160 * left, 8)), RED if left < 0.3 else color)


func draw_hint(size: Vector2, alpha: float) -> void:
	var y := 168.0
	write(BIG, Vector2(size.x / 2, y), "Cut between the cars", 44, Color(WHITE, alpha), HORIZONTAL_ALIGNMENT_CENTER)
	var how := "Closer and faster pays more. Touch one and it's over."
	write(SMALL, Vector2(size.x / 2, y + 34), how, 26, Color(DIM, alpha * 0.9), HORIZONTAL_ALIGNMENT_CENTER)
	var phone: bool = DisplayServer.is_touchscreen_available() or game.touch_mode
	var keys := "Slide a thumb to steer. Add a second finger to brake." if phone else "WASD, arrows or gamepad"
	write(SMALL, Vector2(size.x / 2, y + 66), keys, 26, Color(DIM, alpha * 0.9), HORIZONTAL_ALIGNMENT_CENTER)


func write(font: Font, at: Vector2, text: String, points: int, color: Color, align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, points).x
	if align == HORIZONTAL_ALIGNMENT_CENTER:
		at.x -= width / 2
	elif align == HORIZONTAL_ALIGNMENT_RIGHT:
		at.x -= width
	paper.draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, points, maxi(points / 8, 5), Color(0.05, 0.03, 0.06, color.a * 0.55))
	paper.draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, points, color)
