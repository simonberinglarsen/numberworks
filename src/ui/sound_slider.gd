extends Control
## Chunky touch-friendly volume slider (0..1), drawn in code: dark track, coloured fill, big knob.
## Drag anywhere on the track (or tap) to change the value; emits `value_changed`.

signal value_changed(v: float)

const OUTLINE := Color("#0d2831")
const TRACK := Color("#123744")
const KNOB := Color("#fdf3dc")
const KNOB_DIM := Color("#8fa5aa")

var value: float = 0.7
var fill_color: Color = Color("#ffd23f")
var dimmed: bool = false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size = Vector2(0, 54)
	resized.connect(queue_redraw)


func set_value_silent(v: float) -> void:
	value = clampf(v, 0.0, 1.0)
	queue_redraw()


func set_dimmed(d: bool) -> void:
	dimmed = d
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_set_from_x(event.position.x)
			accept_event()
	elif event is InputEventMouseMotion:
		if event.button_mask & MOUSE_BUTTON_MASK_LEFT:
			_set_from_x(event.position.x)
			accept_event()


func _set_from_x(x: float) -> void:
	var pad: float = 22.0
	var w: float = maxf(1.0, size.x - pad * 2.0)
	var nv: float = clampf((x - pad) / w, 0.0, 1.0)
	if absf(nv - value) > 0.0005:
		value = nv
		queue_redraw()
		value_changed.emit(value)


func _rr(r: Rect2, col: Color, rad: int, border: Color = Color(0, 0, 0, 0), bw: float = 0.0) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(maxi(0, rad))
	sb.corner_detail = 6
	if bw > 0.0:
		sb.border_color = border
		sb.set_border_width_all(int(round(bw)))
	draw_style_box(sb, r)


func _draw() -> void:
	var cy: float = size.y * 0.5
	var x0: float = 22.0
	var x1: float = size.x - 22.0
	var th: float = 20.0
	var track := Rect2(x0, cy - th * 0.5, maxf(1.0, x1 - x0), th)
	_rr(track.grow(3.5), OUTLINE, int(th * 0.5 + 4))
	_rr(track, TRACK, int(th * 0.5))
	var fw: float = clampf((x1 - x0) * value, 0.0, x1 - x0)
	if fw > 2.0:
		var fr := Rect2(x0, cy - th * 0.5 + 3.0, fw, th - 6.0)
		var fcol: Color = (fill_color.darkened(0.5) if dimmed else fill_color)
		_rr(fr, fcol, int(minf(fr.size.y * 0.5, fw * 0.5)))
	# gentle tick marks at 25 / 50 / 75 %
	for t in [0.25, 0.5, 0.75]:
		var tx: float = x0 + (x1 - x0) * float(t)
		draw_line(Vector2(tx, cy - 2.0), Vector2(tx, cy + 2.0), Color(0.98, 0.95, 0.86, 0.22), 2.0)
	# big chunky knob
	var kx: float = x0 + (x1 - x0) * value
	draw_circle(Vector2(kx, cy + 3.5), 18.0, Color(0.02, 0.07, 0.09, 0.45))
	draw_circle(Vector2(kx, cy), 18.0, OUTLINE)
	draw_circle(Vector2(kx, cy), 14.0, KNOB_DIM if dimmed else KNOB)
	draw_circle(Vector2(kx - 4.0, cy - 4.5), 4.2, Color(1.0, 1.0, 1.0, 0.55))
