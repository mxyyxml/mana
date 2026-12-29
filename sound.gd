extends Node3D
## Every sound is synthesised here when the game starts, so there are no audio files.

const RATE := 22050
const ENGINE_RPM := 3000.0 # what the engine loops are recorded at
const REDLINE := 7200.0
## Top speed of each gear in m/s.
const GEARS := [17.0, 27.0, 38.0, 50.0, 63.0, 77.0, 94.0]
const WHOOSHES := 4

var gear := 3
var rpm := ENGINE_RPM
var shift_left := 0.0
var next_whoosh := 0

var pull := looped(engine_loop(0.75, 0.10))
var coast := looped(engine_loop(1.5, 0.03))
var wind := looped(noise_loop(0.10))
var tyres := looped(noise_loop(0.05))
var chime := one_shot(tone([[1.0, 1.0], [2.0, 0.35], [3.01, 0.12]], 660.0, 0.35, 9.0))
var thud := one_shot(crash())
var lost := one_shot(tone([[1.0, 1.0], [0.5, 0.5]], 180.0, 0.4, 7.0))
var whooshes: Array[AudioStreamPlayer3D] = []
var horn := AudioStreamPlayer3D.new()


func _ready() -> void:
	for i in WHOOSHES:
		whooshes.append(AudioStreamPlayer3D.new())
		whooshes[i].stream = whoosh()
	horn.stream = tone([[1.0, 1.0], [1.26, 0.9], [2.0, 0.4], [2.52, 0.35], [3.0, 0.25], [3.78, 0.2]], 392.0, 0.55, 0.0)
	for player: AudioStreamPlayer3D in whooshes + [horn]:
		player.unit_size = 6.0
		player.panning_strength = 1.6
		add_child(player)


func update(game: Node3D) -> void:
	var delta: float = game.get_process_delta_time()
	var fast: float = game.speed / game.TOP_SPEED
	shift_left -= delta
	if gear < GEARS.size() - 1 and game.speed > GEARS[gear] * 0.97:
		gear += 1
		shift_left = 0.14
	elif gear > 0 and game.speed < GEARS[gear - 1] * 0.8:
		gear -= 1
		shift_left = 0.1
	var target: float = maxf(REDLINE * game.speed / GEARS[gear], 900.0)
	var load: float = 0.0 if shift_left > 0.0 or game.crashed else clampf(game.throttle, 0.0, 1.0)
	if game.crashed:
		target = 900.0
	rpm = lerpf(rpm, target, 1.0 - exp(-18.0 * delta))
	pull.pitch_scale = rpm / ENGINE_RPM
	coast.pitch_scale = rpm / ENGINE_RPM
	fade(pull, 0.5 * load * lerpf(0.6, 1.0, rpm / REDLINE), delta)
	fade(coast, 0.4 * (1.0 - 0.7 * load), delta)
	fade(wind, 0.5 * fast * fast, delta)
	wind.pitch_scale = 0.6 + 0.8 * fast
	fade(tyres, 0.8 * sqrt(fast), delta)
	tyres.pitch_scale = 0.5 + fast


## A vehicle has gone by. Close ones are loud, long ones are deep.
func passed(at: Vector3, gap: float, length: float) -> void:
	var player := whooshes[next_whoosh]
	next_whoosh = (next_whoosh + 1) % WHOOSHES
	player.position = Vector3(at.x, 1.0, 1.0)
	player.volume_linear = clampf(1.3 - gap * 0.3, 0.1, 1.2)
	player.pitch_scale = randf_range(0.9, 1.1) * lerpf(1.1, 0.6, clampf((length - 4.5) / 4.0, 0.0, 1.0))
	player.play()


## Rises up a pentatonic scale with the combo.
func scored(combo: int) -> void:
	var step := mini(combo - 1, 14)
	chime.pitch_scale = 2.0 ** ([0, 2, 4, 7, 9][step % 5] / 12.0 + step / 5 - 1.0)
	chime.volume_linear = 0.35
	chime.play()


func honk(at: Vector3) -> void:
	horn.position = at
	horn.pitch_scale = randf_range(0.8, 1.1)
	horn.volume_linear = 0.7
	horn.play()


func crashed() -> void:
	thud.volume_linear = 1.0
	thud.play()


func scrape() -> void:
	thud.volume_linear = 0.3
	thud.play()


## While paused.
func hush() -> void:
	for player: AudioStreamPlayer in [pull, coast, wind, tyres]:
		player.volume_linear = 0.0


func combo_lost() -> void:
	lost.volume_linear = 0.35
	lost.play()


func fade(player: AudioStreamPlayer, volume: float, delta: float) -> void:
	player.volume_linear = lerpf(player.volume_linear, volume, 1.0 - exp(-14.0 * delta))


func looped(stream: AudioStreamWAV) -> AudioStreamPlayer:
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_end = stream.data.size() / 2
	var player := one_shot(stream)
	player.autoplay = true
	player.volume_linear = 0.0
	return player


func one_shot(stream: AudioStreamWAV) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.stream = stream
	add_child(player)
	return player


## Six cylinders over two turns of the crank. Harmonics of the whole cycle carry the
## uneven burble between cylinders; every sixth one is the firing note itself.
func engine_loop(mellow: float, hiss: float) -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 6
	var cycle := roundi(RATE * 120.0 / ENGINE_RPM)
	var wave := PackedFloat32Array()
	wave.resize(cycle)
	for harmonic in range(1, 73):
		var hertz := harmonic * ENGINE_RPM / 120.0
		var level := 1.0 if harmonic % 6 == 0 else (0.45 if harmonic % 3 == 0 else 0.13)
		level *= pow(harmonic / 6.0, -mellow) * minf(harmonic / 4.0, 1.0)
		# The exhaust rings around these notes.
		level *= 1.0 + 1.6 * exp(-((hertz - 300.0) / 110.0) ** 2) + 1.1 * exp(-((hertz - 900.0) / 260.0) ** 2)
		var phase := rng.randf() * TAU
		for i in cycle:
			wave[i] += level * sin(TAU * harmonic * i / cycle + phase)
	var out := PackedFloat32Array()
	var last := 0.0
	for turn in 16:
		var strength := rng.randf_range(0.93, 1.07)
		for i in cycle:
			last = lerpf(last, rng.randf_range(-1, 1), 0.4)
			# Each firing pushes out a puff of hiss.
			var puff := pow(0.5 + 0.5 * sin(TAU * 6 * i / cycle), 3.0)
			out.append(tanh(wave[i] * 0.55 * lerpf(1.0, strength, sin(PI * i / cycle))) + last * puff * hiss * 4.0)
	return pack(out, 0.8)


## Low-passed noise, with its end blended into its start. Smaller `open` is darker.
func noise_loop(open: float) -> AudioStreamWAV:
	var out := PackedFloat32Array()
	var a := 0.0
	var b := 0.0
	var length := RATE * 2
	var blend := RATE / 4
	for i in length + blend:
		a = lerpf(a, randf_range(-1, 1), open)
		b = lerpf(b, a, open * 2.0)
		out.append(b)
	for i in blend:
		out[i] = out[i] * sqrt(float(i) / blend) + out[length + i] * sqrt(1.0 - float(i) / blend)
	return pack(out.slice(0, length), 0.8)


func whoosh() -> AudioStreamWAV:
	var out := PackedFloat32Array()
	var a := 0.0
	var length := RATE * 45 / 100
	for i in length:
		var t := float(i) / length
		var swell := pow(sin(PI * pow(t, 0.55)), 2.0)
		a = lerpf(a, randf_range(-1, 1), 0.03 + 0.2 * swell * (1.0 - t))
		out.append(a * swell)
	return pack(out, 0.9)


func crash() -> AudioStreamWAV:
	var out := PackedFloat32Array()
	var low := 0.0
	for i in RATE * 12 / 10:
		var t := float(i) / RATE
		var hit := randf_range(-1, 1)
		low = lerpf(low, hit, 0.08)
		var metal := sin(TAU * 311 * t) + sin(TAU * 487 * t) + sin(TAU * 1130 * t) * 0.6
		var glass := hit * exp(-t * 6.0) * (1.0 if randf() < 0.08 else 0.0)
		out.append(tanh(low * 9.0 * exp(-t * 7.0) + hit * 0.8 * exp(-t * 22.0) + sin(TAU * 52 * t) * 1.2 * exp(-t * 9.0)) + metal * 0.12 * exp(-t * 8.0) + glass)
	return pack(out, 0.95)


## partials: [frequency ratio, level]. No decay makes a steady note with soft ends.
func tone(partials: Array, hertz: float, seconds: float, decay: float) -> AudioStreamWAV:
	var out := PackedFloat32Array()
	for i in int(RATE * seconds):
		var t := float(i) / RATE
		var value := 0.0
		for partial in partials:
			value += partial[1] * sin(TAU * hertz * partial[0] * t)
		out.append(value * exp(-decay * t) * minf(t / 0.004, 1.0) * minf((seconds - t) / 0.03, 1.0))
	return pack(out, 0.8)


## Floats to a 16-bit stream whose loudest sample is `peak`.
func pack(samples: PackedFloat32Array, peak: float) -> AudioStreamWAV:
	var loudest := 0.0001
	for sample in samples:
		loudest = maxf(loudest, absf(sample))
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i in samples.size():
		bytes.encode_s16(i * 2, int(samples[i] / loudest * peak * 32767))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = RATE
	stream.data = bytes
	return stream
