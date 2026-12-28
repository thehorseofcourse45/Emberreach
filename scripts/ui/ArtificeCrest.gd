extends Control
## A single scalable emblem for the loadout and the live special-attack burst.
const TITLES := {"legendary": "Sunrise", "relic": "Eclipse"}
const DURATION := 1.25
var tier: String
var _time := -1.0
var _still := false

func _init(kind := "") -> void:
	tier = kind
	mouse_filter = MOUSE_FILTER_IGNORE
	set_process(false)

func play(kind: String) -> void:
	tier = kind
	_time = 0.0
	_still = Motion.reduced()
	modulate.a = 1.0
	show()
	set_process(true)
	queue_redraw()

func _process(delta: float) -> void:
	_time += delta / DURATION
	if _time >= 1.0:
		hide()
		set_process(false)
	elif not _still:
		modulate.a = 1.0 - smoothstep(0.68, 1.0, _time)
		queue_redraw()

func _draw() -> void:
	if tier.is_empty():
		return
	var sun := tier == "legendary"
	var animated := _time >= 0.0 and not _still
	var t := _time if animated else 0.0
	var unit := minf(size.x, size.y) / 100.0
	var center := size * 0.5
	if animated:
		var pulse := sin(PI * smoothstep(0.0, 0.48, t))
		unit *= 1.0 + 0.15 * pulse
		if sun:
			center.y += (20.0 - 32.0 * smoothstep(0.0, 0.65, t)) * unit
	draw_set_transform(center, 0, Vector2.ONE * unit)
	var tint := Color("ffac32") if sun else Color("ac63ff")
	for i in range(9):
		draw_circle(Vector2.ZERO, 46 - i * 3, Color(tint, 0.07))
	if animated:
		for i in range(12):
			var angle := i * TAU / 12 + (0.0 if sun else t * 2.6)
			var radius := lerpf(24, 64, t) if sun else lerpf(68, 20, t)
			var point := Vector2.from_angle(angle) * (radius + 6 * (i % 2))
			_star(point, 4.5 * sin(t * PI), tint.lightened(0.5))
	if sun:
		_sunrise(t)
	else:
		_eclipse(t)

func _star(at: Vector2, r: float, color: Color) -> void:
	var points := PackedVector2Array()
	for i in range(8):
		points.append(at + Vector2.from_angle(i * PI / 4) * (r if i % 2 == 0 else r * 0.28))
	if r > 0.1:
		draw_colored_polygon(points, color)

func _sunrise(t: float) -> void:
	var gold := Color("ffbe34")
	var ivory := Color("fffbd0")
	for i in range(9):
		var axis := Vector2.from_angle(PI + i * PI / 8)
		var edge := axis.orthogonal() * 5
		var tip := axis * ((46 if i % 2 == 0 else 34) + 4 * sin(t * TAU))
		var root := axis * 19
		draw_colored_polygon([root - edge, tip, root + edge], gold)
		draw_colored_polygon([root, tip, root + edge], ivory)
	draw_circle(Vector2.ZERO, 24, Color("a63b11"))
	draw_circle(Vector2.ZERO, 21, gold)
	draw_circle(Vector2.ZERO, 16, ivory)
	for side in [-1, 1]:
		for i in range(3):
			var tip := Vector2(side * (49 - i * 8), 1 + i * 13)
			var base := Vector2(0, 12 + i * 9)
			var bend := Vector2(side * 24, 11 + i * 10)
			draw_colored_polygon([base, bend, tip, bend + Vector2(0, 7), base + Vector2(0, 11)], Color("db591b"))
			draw_polyline([base, bend, tip], ivory if i == 0 else gold, 4.0, true)
	_star(Vector2(0, 27), 18, Color("9f310e"))
	_star(Vector2(0, 27), 13, ivory)

func _eclipse(t: float) -> void:
	var frost := Color("85faff")
	var lilac := Color("e7b6ff")
	var orbit := PackedVector2Array()
	for i in range(65):
		orbit.append((Vector2.from_angle(i * TAU / 64) * Vector2(48, 13)).rotated(-0.48 + t * PI))
	draw_polyline(orbit, frost, 3.0, true)
	draw_circle(Vector2.ZERO, 34, Color("8637ea"))
	draw_circle(Vector2.ZERO, 30, lilac)
	draw_circle(Vector2(-2, 2), 27, Color("6626b6"))
	draw_circle(Vector2(-3, 4), 24, Color("100d30"))
	draw_polyline(orbit.slice(0, 33), Color("b05aff"), 6.0, true)
	draw_polyline(orbit.slice(0, 33), frost, 2.5, true)
	_star(Vector2(15, -26), 16, Color.WHITE)
	_star(Vector2(-18, 28), 11, frost)
	_star(Vector2(-9, -7), 6, lilac)
