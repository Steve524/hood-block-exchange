extends Control
## A phone-sized price trace. No market or game dependencies.

const UP := Color(0.36, 0.86, 0.46)
const DOWN := Color(1.0, 0.37, 0.36)
const DIM := Color(0.55, 0.55, 0.48)

var points := PackedFloat32Array()
var sparkline := false
var day_change := 0.0
var empty_text := "No history yet"
var label_font: Font


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)


func set_prices(values: PackedFloat32Array) -> void:
	points = values
	queue_redraw()


func _draw() -> void:
	var area := Rect2(2, 4, maxf(size.x - 4, 1), maxf(size.y - 8, 1))
	if not sparkline:
		area.position.y += 15
		area.size.y -= 30
		for fraction: float in [0.0, 0.5, 1.0]:
			var y := area.position.y + area.size.y * fraction
			draw_line(Vector2(area.position.x, y), Vector2(area.end.x, y), Color(1, 1, 1, 0.12))
	if points.size() < 2:
		if not sparkline:
			var font := label_font if label_font != null else ThemeDB.fallback_font
			draw_string(font, Vector2(2, size.y / 2), empty_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, DIM)
		return
	var low := float(points[0])
	var high := low
	for value: float in points:
		low = minf(low, value)
		high = maxf(high, value)
	var span := maxf(high - low, maxf(absf(high) * 0.000001, 1.0e-20))
	var trace := PackedVector2Array()
	for i: int in range(points.size()):
		var x := area.position.x + area.size.x * float(i) / maxf(points.size() - 1, 1)
		var y := area.end.y - ((points[i] - low) / span) * area.size.y
		if low == high:
			y = area.get_center().y
		trace.append(Vector2(x, y))
	var ink := UP if (day_change >= 0 if sparkline else points[-1] >= points[0]) else DOWN
	if trace.size() > 1:
		draw_polyline(trace, ink, 1.5 if sparkline else 2.0, true)
	else:
		draw_line(Vector2(area.position.x, area.get_center().y), Vector2(area.end.x, area.get_center().y), ink, 1.5)
	if not sparkline:
		draw_circle(trace[-1], 2.5, ink)
		var font := label_font if label_font != null else ThemeDB.fallback_font
		draw_string(font, Vector2(2, 12), _price(high), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, DIM)
		draw_string(font, Vector2(2, size.y - 1), _price(low), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, DIM)


func _price(value: float) -> String:
	if value > 0.0 and value < 0.000001:
		var exponent := int(floor(log(value) / log(10.0)))
		return "$%.2fe%d" % [value / pow(10.0, exponent), exponent]
	if value > 0.0 and value < 0.01:
		return "$%.6f" % value
	var pieces := ("%.2f" % value).split(".")
	var whole := String(pieces[0])
	var grouped := ""
	for i: int in range(whole.length()):
		if i > 0 and (whole.length() - i) % 3 == 0: grouped += ","
		grouped += whole[i]
	return "$" + grouped + "." + pieces[1]
