extends Control
## The closing shot of every cutscene: the chart draws itself, then jumps.

const UP := Color("4ee178")
const DOWN := Color("ff4f4a")
const BACK := Color("07100f")
const LINE := Color("16302b")
const TURN := 0.34

var tape: Dictionary = {}
var seconds := 2.4
var _clock := 0.0
var _font: Font
var _points := PackedFloat32Array()


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var path := "res://fonts/ari-w9500-bold.ttf"
	_font = load(path) if ResourceLoader.exists(path) else ThemeDB.fallback_font
	var noise := RandomNumberGenerator.new()
	noise.seed = hash(String(tape.get("symbol", "")))
	var good := float(tape.get("pct", 0.0)) >= 0.0
	var level := 0.72 if good else 0.3
	for i in 60:
		var share := i / 59.0
		if share > TURN:
			var climb := clampf((share - TURN) / 0.3, 0.0, 1.0)
			level = lerpf(0.72 if good else 0.3, 0.16 if good else 0.86, 1.0 - pow(1.0 - climb, 3.0))
		_points.append(clampf(level + noise.randf_range(-0.03, 0.03), 0.05, 0.95))


func _process(delta: float) -> void:
	_clock += delta
	queue_redraw()


func _draw() -> void:
	var k := clampf(_clock / (seconds * 0.62), 0.0, 1.0)
	var pct := float(tape.get("pct", 0.0))
	var ink := UP if pct >= 0.0 else DOWN
	var u := size.y / 720.0
	draw_rect(Rect2(Vector2.ZERO, size), BACK)
	var chart := Rect2(size.x * 0.07, size.y * 0.3, size.x * 0.86, size.y * 0.44)
	for i in 9:
		var x := chart.position.x + chart.size.x * i / 8.0
		draw_line(Vector2(x, chart.position.y), Vector2(x, chart.end.y), LINE, 2 * u)
	for i in 5:
		var y := chart.position.y + chart.size.y * i / 4.0
		draw_line(Vector2(chart.position.x, y), Vector2(chart.end.x, y), LINE, 2 * u)
	var shown := maxi(2, int(k * (_points.size() - 1)) + 1)
	var line := PackedVector2Array()
	for i in shown:
		line.append(chart.position + Vector2(chart.size.x * i / (_points.size() - 1), chart.size.y * _points[i]).snapped(Vector2.ONE * 4 * u))
	var fill := line.duplicate()
	fill.append(Vector2(line[-1].x, chart.end.y))
	fill.append(Vector2(line[0].x, chart.end.y))
	for i in line.size() - 1:
		draw_colored_polygon(PackedVector2Array([line[i], line[i + 1], Vector2(line[i + 1].x, chart.end.y), Vector2(line[i].x, chart.end.y)]), Color(ink, 0.16))
	draw_polyline(line, ink, 9 * u)
	draw_rect(Rect2(line[-1] - Vector2.ONE * 11 * u, Vector2.ONE * 22 * u), Color.WHITE)
	var jump := clampf((k - TURN) / 0.3, 0.0, 1.0)
	_words(String(tape.get("symbol", "")), Vector2(size.x * 0.07, size.y * 0.235), 118, Color("f2f2e6"), HORIZONTAL_ALIGNMENT_LEFT)
	var pop := 1.0 + 0.22 * sin(clampf((k - 0.62) / 0.2, 0.0, 1.0) * PI)
	_words("%+.0f%%" % (pct * jump), Vector2(size.x * 0.93, size.y * 0.235), int(126 * pop), ink, HORIZONTAL_ALIGNMENT_RIGHT)
	if k > 0.62:
		var headline := String(tape.get("headline", ""))
		var width := size.x * 0.86
		var tall := int(38 * u)
		draw_multiline_string(_font, Vector2(size.x * 0.07, size.y * 0.8), headline, HORIZONTAL_ALIGNMENT_CENTER, width, tall, 2, Color("f2f2e6"))
	for y in range(0, int(size.y), int(maxf(3, 4 * u))):
		draw_rect(Rect2(0, y, size.x, maxf(1, u)), Color(0, 0, 0, 0.16))


func _words(text: String, at: Vector2, points: int, ink: Color, side: HorizontalAlignment) -> void:
	var tall := int(points * size.y / 720.0)
	var wide := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, tall).x
	if side == HORIZONTAL_ALIGNMENT_RIGHT:
		at.x -= wide
	draw_string(_font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, tall, ink)
