extends Control
## Drawn over the game without taking any input: a few metrics, a short message, and that the tools hold the game. Redraws only when something changed.

const DevLook := preload("look.gd")

var tools: Node
var unit := 1.0
var inset := Rect2()
var metrics_on := false

var _text := ""
var _bad := false
var _until := 0


func say(text: String, bad: bool) -> void:
	_text = text
	_bad = bad
	_until = Time.get_ticks_msec() + (6000 if bad else 3500)
	queue_redraw()


## Returns whether a message is shown
func tick() -> bool:
	if _text and Time.get_ticks_msec() > _until:
		_text = ""
		queue_redraw()
	return _text != ""


func _draw() -> void:
	var font := get_theme_default_font()
	var small := maxi(6, roundi(12.0 * unit))
	var line := 17.0 * unit
	var top := inset.position.y + 12 * unit
	if metrics_on:
		var rows: Array[Array] = []
		for id: String in tools.metrics.ids():
			if tools.metrics.about(id).pin:
				rows.append([tools.metrics.about(id).label, tools.metrics.text(id), [DevLook.TEXT, DevLook.CHANGED, DevLook.BAD][tools.metrics.level(id)]])
		if tools.failure:
			rows.append(["Failed at", str(tools.failure.tick), DevLook.BAD])
		var left := 0.0
		var right := 0.0
		for row in rows:
			left = maxf(left, font.get_string_size(row[0], HORIZONTAL_ALIGNMENT_LEFT, -1, small).x)
			right = maxf(right, font.get_string_size(row[1], HORIZONTAL_ALIGNMENT_LEFT, -1, small).x)
		var area := Rect2(inset.position + Vector2(8, 8) * unit, Vector2(left + right + 34 * unit, rows.size() * line + 12 * unit))
		draw_style_box(_back(0.78), area)
		var y := area.position.y + 6 * unit + font.get_ascent(small)
		for row in rows:
			draw_string(font, Vector2(area.position.x + 10 * unit, y), row[0], HORIZONTAL_ALIGNMENT_LEFT, -1, small, DevLook.MUTED)
			draw_string(font, Vector2(area.end.x - 10 * unit - right, y), row[1], HORIZONTAL_ALIGNMENT_RIGHT, right, small, row[2])
			y += line
		top = area.end.y + 8 * unit
	if _text:
		var width := minf(inset.size.x - 24 * unit, 420 * unit)
		var big := maxi(6, roundi(13.0 * unit))
		var box := font.get_multiline_string_size(_text, HORIZONTAL_ALIGNMENT_CENTER, width - 28 * unit, big)
		var area := Rect2(Vector2(inset.position.x + (inset.size.x - box.x) / 2.0 - 14 * unit, inset.position.y + 12 * unit), box + Vector2(28, 16) * unit)
		# In a narrow window it would lie on the metrics
		if metrics_on and inset.size.x < 600 * unit:
			area.position.y = top
		draw_style_box(_back(0.94), area)
		draw_multiline_string(font, area.position + Vector2(14 * unit, 8 * unit + font.get_ascent(big)), _text, HORIZONTAL_ALIGNMENT_CENTER, box.x, big, -1, DevLook.BAD if _bad else DevLook.TEXT)


func _back(alpha: float) -> StyleBoxFlat:
	var style := DevLook.box(Color(DevLook.BACK, alpha), roundi(8 * unit))
	style.anti_aliasing_size = 1.0
	return style
