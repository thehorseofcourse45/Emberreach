extends Node2D
## One reusable, target-centred burst. Coordinates fit the 132px enemy display.
const BOSS_SPECIALS := ["solar_eruption", "dimension_collapse", "astral_rend"]
const SPECIALS := ["solar_verdict", "starfall_rupture", "dawnflight", "winter_gale",
	"verdant_pulse", "event_horizon"]
const DURATION := 1.1
var attack := ""
var _time := 0.0

func play(id: String) -> void:
	attack = id
	_time = 0.0
	modulate.a = 1.0
	show()
	set_process(true)
	queue_redraw()

func _process(delta: float) -> void:
	_time += delta / DURATION
	if _time >= 1.0 or Motion.reduced():
		hide()
		set_process(false)
		return
	modulate.a = 1.0 - smoothstep(0.68, 1.0, _time)
	queue_redraw()

func _draw() -> void:
	match attack:
		"solar_verdict": _solar(_time)
		"starfall_rupture": _starfall(_time)
		"dawnflight": _flight(_time)
		"winter_gale": _winter(_time)
		"verdant_pulse": _bloom(_time)
		"event_horizon": _vortex(_time)
		"solar_eruption": _eruption(_time)
		"dimension_collapse": _collapse(_time)
		"astral_rend": _rend(_time)

func _eruption(t: float) -> void:
	var heat := Color("ff6318")
	for i in 13:
		var axis := Vector2.from_angle(i * TAU / 13)
		var phase := clampf((t - (i % 3) * 0.04) * 1.6, 0, 1)
		var r := 10.0 + 46.0 * phase
		_shard(axis * r, axis * (3 + 11 * sin(phase * PI)), 3, heat)
	draw_arc(Vector2.ZERO, 8 + 51 * smoothstep(0, 0.65, t), 0, TAU, 64, Color("ffce54"), 3, true)

func _collapse(t: float) -> void:
	for i in 3:
		var phase := smoothstep(i * 0.13, 0.65 + i * 0.13, t)
		var shape := PackedVector2Array()
		for corner in 5:
			shape.append(Vector2.from_angle(corner * PI / 2 + phase * 1.7) * (54 - phase * 50))
		_glow(shape, Color("ac54ff"), 2.5)
	if t > 0.55:
		_shard(Vector2.ZERO, Vector2(0, 49 * sin((t - 0.55) * 6)), 6, Color("fc7bff"))

func _rend(t: float) -> void:
	for i in 3:
		var phase := smoothstep(i * 0.09, 0.32 + i * 0.09, t)
		if phase < 0.01: continue
		var start := Vector2(-49 + i * 18, -39 - i * 7)
		var end := start + Vector2(61, 88) * phase
		_glow([start, start.lerp(end, 0.5) + Vector2(9, -3), end], Color("12cbbc"), 4)
		_shard(end, Vector2(2, 7), 3, Color("ffca62"))

func _glow(path: PackedVector2Array, hue: Color, width: float) -> void:
	draw_polyline(path, Color(hue, 0.18), width * 3.4, true)
	draw_polyline(path, hue, width, true)
	draw_polyline(path, hue.lightened(0.8), width * 0.38, true)

func _shard(at: Vector2, axis: Vector2, width: float, hue: Color) -> void:
	var side := axis.orthogonal().normalized() * width
	draw_colored_polygon([at - axis, at + side, at + axis, at - side], hue)
	draw_colored_polygon([at - axis, at - side, at + axis], hue.lightened(0.75))

func _solar(t: float) -> void:
	var fire := Color("ff561b")
	var cut := PackedVector2Array()
	var head := smoothstep(-0.08, 0.32, t)
	for i in 25:
		var u := lerpf(smoothstep(0.35, 0.83, t) * 0.97, head, i / 24.0)
		cut.append(Vector2(48 - 99*u - 19*sin(PI*u), -52 + 102*u - 9*sin(PI*u)))
	_glow(cut, fire, 8)
	_glow([cut[-1] - Vector2(10, 0), cut[-1] + Vector2(10, 0)], Color("ffc334"), 3)
	for i in 22:
		var u := (i % 11) / 10.0
		var age := t - u * 0.22
		if age <= 0: continue
		var p := Vector2(43 - 88*u - 17*sin(PI*u), -29 + 80*u)
		p += Vector2(sin(i * 14 + t * 8) * age * 24, -age * (28 + i % 5 * 9))
		if p.y > -55:
			_shard(p, Vector2(2, -5 - i % 4), 2.3, fire.lerp(Color.YELLOW, u))

func _starfall(t: float) -> void:
	var violet := Color("aa68ff")
	var impact := Vector2(0, 30)
	# Land on the low impact tone after the falling whistle.
	const LAND := 0.21 / DURATION
	var p := Vector2(-34, -52).lerp(impact, pow(minf(1.0, t / LAND), 2))
	if t < 0.4:
		_glow([Vector2(-36, -58), p], violet, 6)
		_shard(p, Vector2(0, 13), 6, Color("ffb7ff"))
		_shard(p, Vector2(15, 0), 4, Color.WHITE)
	if t <= LAND: return
	var spread := smoothstep(LAND, LAND + 0.27, t)
	for i in 7:
		var axis := Vector2.from_angle(PI + i * PI / 6)
		var tip := axis * (58 + i % 2 * 19) * spread
		var bend := axis.orthogonal() * 7 * spread
		_glow([impact, impact + tip * 0.35 + bend, impact + tip * 0.54 - bend, impact + tip], violet, 3)
		_shard(impact + tip - Vector2(0, 11*sin(PI*spread)), axis * 8, 4, Color("ce8aff"))

func _flight(t: float) -> void:
	var amber := Color("ff9c26")
	# The bolt crosses centre on the impact chime.
	const HIT := 0.22 / DURATION
	var x := lerpf(-58, 58, smoothstep(0, HIT * 2.0, t))
	var tip := Vector2(x, -x * 0.35)
	_glow([Vector2(-60, 21), tip], amber, 4)
	_shard(tip, Vector2(15, -5), 7, Color("fff186"))
	for side: int in [-1, 1]:
		for i in 6:
			var root := tip - Vector2(9 + i * 5, -i * 2)
			var wing := Vector2(-19, side * (32 - i * 3) * (0.65 + 0.35*sin(9*t)))
			_shard(root + wing * 0.5, wing * 0.5, 3, amber.lerp(Color("fff8ae"), i / 6.0))
	if t > HIT:
		for i in 12:
			var axis := Vector2.from_angle(i * TAU / 12)
			_shard(axis * (10 + 42 * smoothstep(HIT, HIT + 0.54, t)), axis * 8, 2, amber)

func _winter(t: float) -> void:
	var ice := Color("51ceff")
	for i in 3:
		var wind := PackedVector2Array()
		for j in 25:
			var a := t * TAU * 1.45 + i * 2.1 + j * 0.14
			wind.append(Vector2(cos(a) * (55 - i * 6), 35 - 26*i + sin(a)*11 - j*0.57))
		_glow(wind, ice, 2.5)
		_shard(wind[-1], (wind[-1] - wind[-3]).normalized() * 10, 4, ice)
	for i in 9:
		var at := Vector2((i - 4) * 12, 48 - absi(i - 4) * 2)
		var spike := Vector2((i - 4) * 2, -6 - (8 + i % 3 * 5) * smoothstep(0.2, 0.68, t))
		_shard(at + spike, spike, 6, Color("4797ec"))

func _bloom(t: float) -> void:
	var green := Color("39e78e")
	var radius := 9 + 41 * smoothstep(0, 0.67, t)
	draw_arc(Vector2.ZERO, radius, 0, TAU, 48, green, 2, true)
	for i in 10:
		var axis := Vector2.from_angle(i * TAU / 10 + t * 1.4)
		var petal := axis.rotated(0.5) * (5 + radius * 0.19)
		var p := axis * (radius * 0.78)
		_shard(p, petal, 6, green if i % 2 == 0 else Color("bcff67"))
	for i in 5:
		var p := Vector2((i - 2) * 18, 31 - fmod(t * 80 + i * 37, 83))
		for axis in [Vector2.RIGHT, Vector2.UP]:
			_glow([p - axis*5, p + axis*5], green, 3)

func _vortex(t: float) -> void:
	var core := 9 + 10 * sin(PI*t)
	for i in 5:
		var spiral := PackedVector2Array()
		for j in 32:
			var u := j / 31.0
			var a := i * TAU / 5 - 6*t - u * 3.6
			spiral.append(Vector2.from_angle(a) * lerpf(core, 58 - 20*t, u*u))
		var hue := Color("ff438e") if i % 2 == 0 else Color("9455ff")
		_glow(spiral, hue, 2.4)
		var mote := spiral[31 - int(fmod(2*t + i * 0.4, 1.0) * 31)]
		draw_circle(mote, 3, Color.WHITE)
	draw_circle(Vector2.ZERO, core, Color("0b0321"))
	draw_arc(Vector2.ZERO, core, 0, TAU, 48, Color("ffb4df"), 3, true)
