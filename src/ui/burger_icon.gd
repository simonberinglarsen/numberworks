extends Control
## Hamburger (three-bar) menu icon drawn in code for the top-right in-game menu button.

const COL_BAR := Color("#fdf3dc")
const COL_EDGE := Color("#0d2831")


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)


func _rr(r: Rect2, col: Color, rad: int) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(maxi(1, rad))
	sb.corner_detail = 6
	draw_style_box(sb, r)


func _draw() -> void:
	var w: float = size.x
	var h: float = size.y
	if w < 8.0 or h < 8.0:
		return
	var bw: float = w * 0.48
	var bh: float = maxf(4.0, h * 0.10)
	var gap: float = h * 0.155
	var x0: float = (w - bw) * 0.5
	var cy: float = h * 0.5
	var ys: Array = [cy - gap - bh * 0.5, cy - bh * 0.5, cy + gap - bh * 0.5]
	for y in ys:
		# thin dark under-shadow + cream bar with fully rounded ends
		_rr(Rect2(x0, float(y) + 2.2, bw, bh), Color(COL_EDGE, 0.55), int(bh * 0.5 + 0.5))
		_rr(Rect2(x0, float(y), bw, bh), COL_BAR, int(bh * 0.5 + 0.5))
