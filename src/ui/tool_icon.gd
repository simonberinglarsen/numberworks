extends Control
## Chunky vector icon + game-style button face for a bottom toolbar button.
## The owning Button has transparent styleboxes; this control draws everything in code:
## glossy raised face, thick bottom lip, dark outline, pressed/hover/active states, and the icon.
## Set `kind` before adding: "belt", "erase", "d1", "machine" or "op_+" / "op_-" / "op_*" / "op_/".

const UI_FONT = preload("res://assets/fonts/LilitaOne-Regular.ttf")

var kind: String = "belt"
var active: bool = false
var held: bool = false
var hovered: bool = false

const OUTLINE := Color("#23343f")
# button face palette
const BTN_OUTLINE := Color("#0d2831")
const BTN_LIP := Color("#173f4b")
const BTN_BASE := Color("#2b8092")
const BTN_TOP := Color("#63c2ce")
const BTN_OUTLINE_ACTIVE := Color("#4a3208")
const BTN_LIP_ACTIVE := Color("#b97a12")
const BTN_BASE_ACTIVE := Color("#ffd23f")
const BTN_TOP_ACTIVE := Color("#fff4b0")
const TEAL := Color("#6fd3c7")
const TEAL_DARK := Color("#2d5f66")
const YELLOW := Color("#ffd23f")
const YELLOW_TEXT := Color("#33270a")
const BELT_OUTLINE := Color("#153a40")
const BELT_RAIL := Color("#8fe0da")
const BELT_TUBE := Color("#2c686d")
const BELT_RIB := Color("#9cf0ea")
const DUP_BODY := Color("#ff9d6c")
const DUP_DARK := Color("#a8502a")
const PIN_IN := Color("#35b5a6")
const PIN_OUT := Color("#ffb24a")
const LIGHT_OK := Color("#37d67a")
const ERASER_A := Color("#ff8fa3")
const ERASER_B := Color("#ffc2cf")
const CREAM := Color("#fff3d1")


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)


func set_active(v: bool) -> void:
	active = v
	queue_redraw()


func set_held(v: bool) -> void:
	held = v
	queue_redraw()


func set_hovered(v: bool) -> void:
	hovered = v
	queue_redraw()


func _draw() -> void:
	if size.x < 12.0 or size.y < 12.0:
		return
	var face := _face_rect()
	_draw_face(face)
	# icon sits centred on the raised face, sized to fit inside it
	var s: float = minf(minf(face.size.x - 10.0, face.size.y - 2.0), 52.0)
	if s <= 6.0:
		return
	var c: Vector2 = face.get_center()
	if kind == "belt":
		_draw_belt(c, s)
	elif kind == "erase":
		_draw_erase(c, s)
	elif kind == "d1":
		_draw_dup(c, s)
	elif kind == "machine":
		_draw_machine(c, s)
	elif kind.begins_with("op_"):
		_draw_op(c, s, kind.substr(3))


# ------------------------------------------------------------------ game button face

func _face_rect() -> Rect2:
	var outer := Rect2(Vector2(2.0, 1.5), size - Vector2(4.0, 4.5))
	var rad := minf(18.0, size.y * 0.30)
	var lip_h: float = maxf(5.0, size.y * 0.105)
	var inner := outer.grow(-2.5)
	var hold: float = 3.0 if held else 0.0
	var top: float = inner.position.y + hold
	var bottom: float = inner.end.y - lip_h + hold
	return Rect2(inner.position.x, top, inner.size.x, maxf(1.0, bottom - top))


func _draw_face(face: Rect2) -> void:
	var outer := Rect2(Vector2(2.0, 1.5), size - Vector2(4.0, 4.5))
	var rad := int(round(minf(18.0, size.y * 0.30)))
	var lip_h: float = maxf(5.0, size.y * 0.105)
	var outline: Color = BTN_OUTLINE_ACTIVE if active else BTN_OUTLINE
	var lip: Color = BTN_LIP_ACTIVE if active else BTN_LIP
	var base: Color = BTN_BASE_ACTIVE if active else BTN_BASE
	var topc: Color = BTN_TOP_ACTIVE if active else BTN_TOP
	if hovered and not active and not held:
		base = base.lightened(0.10)
		lip = lip.lightened(0.07)
	if held and not active:
		base = base.darkened(0.06)
	# soft drop shadow below the whole button
	_rr(Rect2(outer.position + Vector2(0.0, 3.0), outer.size), Color(0.02, 0.07, 0.09, 0.38), rad)
	# dark outline + thick bottom lip (the 3D "side" of the button)
	_rr(outer, outline, rad)
	_rr(outer.grow(-2.5), lip, maxi(3, rad - 3))
	# raised glossy face (squashes down onto the lip while held)
	_rr(face, base, maxi(4, rad - 3))
	# pill-shaped gloss along the top
	var gloss := Rect2(face.position.x + 7.0, face.position.y + 4.0, face.size.x - 14.0, maxf(6.0, face.size.y * 0.36))
	_rr(gloss, Color(topc, 0.62 if active else 0.50), int(gloss.size.y * 0.5))
	# little shine dot on the left of the gloss
	draw_circle(Vector2(gloss.position.x + 8.0, gloss.position.y + gloss.size.y * 0.45), maxf(1.6, gloss.size.y * 0.13), Color(1.0, 1.0, 1.0, 0.55))
	# subtle dark line just above the lip for extra depth
	draw_line(Vector2(face.position.x + 9.0, face.end.y - 2.0), Vector2(face.end.x - 9.0, face.end.y - 2.0), Color(outline, 0.30), 2.0, true)
	# active tool: little white sparkle in the top-right corner
	if active:
		var sp := Vector2(face.end.x - 11.0, face.position.y + 11.0)
		var r := maxf(3.0, face.size.y * 0.085)
		draw_line(sp + Vector2(-r, 0.0), sp + Vector2(r, 0.0), Color(1.0, 1.0, 1.0, 0.9), 2.0, true)
		draw_line(sp + Vector2(0.0, -r), sp + Vector2(0.0, r), Color(1.0, 1.0, 1.0, 0.9), 2.0, true)


# ------------------------------------------------------------------ helpers

func _rr(r: Rect2, col: Color, rad: float, border: Color = Color(0, 0, 0, 0), bw: float = 0.0) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(int(round(rad)))
	sb.corner_detail = 6
	if bw > 0.0:
		sb.border_color = border
		sb.set_border_width_all(int(round(bw)))
	draw_style_box(sb, r)


func _shadow(r: Rect2, rad: float, s: float) -> void:
	_rr(Rect2(r.position + Vector2(0.0, s * 0.06), r.size), Color(0.03, 0.09, 0.12, 0.32), rad)


func _txt(text: String, r: Rect2, fs: int, col: Color) -> void:
	var font: Font = UI_FONT
	var asc := font.get_ascent(fs)
	var desc := font.get_descent(fs)
	var y := r.position.y + (r.size.y - (asc + desc)) * 0.5 + asc
	draw_string(font, Vector2(r.position.x, y), text, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, fs, col)


## Standard chunky square tile (operator / duplicator icon base) with corner rivets.
func _tile(c: Vector2, s: float, body: Color, rivet: Color) -> Rect2:
	var box := Rect2(c - Vector2(0.42, 0.42) * s, Vector2(0.84, 0.84) * s)
	_shadow(box, 0.22 * s, s)
	_rr(box, body, 0.22 * s, OUTLINE, maxf(3.0, s * 0.055))
	for k in [Vector2(0.16, 0.15), Vector2(0.84, 0.15), Vector2(0.16, 0.85), Vector2(0.84, 0.85)]:
		draw_circle(box.position + Vector2(box.size.x * k.x, box.size.y * k.y), s * 0.038, rivet)
	return box


# ------------------------------------------------------------------ icons

## Operator: teal tile + yellow glyph badge (same look as the operator tiles on the floor).
func _draw_op(c: Vector2, s: float, op: String) -> void:
	var box := _tile(c, s, TEAL, TEAL_DARK)
	var bw := box.size.x * 0.60
	var bh := box.size.y * 0.52
	var badge := Rect2(c.x - bw * 0.5, c.y - bh * 0.5, bw, bh)
	_rr(badge, YELLOW, 0.13 * s, OUTLINE, maxf(2.5, s * 0.048))
	var glyph := op
	if op == "*":
		glyph = "×"
	elif op == "/":
		glyph = "÷"
	_txt(glyph, badge, int(s * 0.38), YELLOW_TEXT)


## Belt: mini teal conveyor tube with cyan rails, sliding ribs and a numbered block riding it.
func _draw_belt(c: Vector2, s: float) -> void:
	var lane_w := 0.88 * s
	var lane_h := 0.44 * s
	var lane := Rect2(c.x - lane_w * 0.5, c.y - lane_h * 0.5 + s * 0.03, lane_w, lane_h)
	_shadow(lane, lane_h * 0.5, s)
	_rr(lane, BELT_OUTLINE, lane_h * 0.5)
	_rr(lane.grow(-s * 0.055), BELT_RAIL, lane_h * 0.5 - s * 0.055)
	_rr(lane.grow(-s * 0.12), BELT_TUBE, lane_h * 0.5 - s * 0.12)
	# two forward-bulging ribs
	for i in 2:
		var x: float = c.x + s * (0.10 + 0.16 * float(i))
		var pts := PackedVector2Array()
		for j in 7:
			var th: float = -PI * 0.42 + PI * 0.84 * float(j) / 6.0
			pts.append(Vector2(x + s * 0.085 * cos(th), lane.get_center().y + s * 0.115 * sin(th)))
		draw_polyline(pts, BELT_RIB, maxf(2.2, s * 0.052), true)
	# cream numbered block sitting on the lane
	var bs := s * 0.36
	var br := Rect2(c.x - s * 0.39, lane.get_center().y - bs * 0.5, bs, bs)
	_rr(Rect2(br.position + Vector2(0.0, s * 0.035), br.size), Color(0.03, 0.09, 0.12, 0.30), 0.14 * s)
	_rr(br, CREAM, 0.14 * s, OUTLINE, maxf(2.5, s * 0.048))
	_txt("5", br, int(s * 0.27), YELLOW_TEXT)


## Erase: tilted two-tone eraser with a few crumbs.
func _draw_erase(c: Vector2, s: float) -> void:
	var ang: float = -0.55
	var u := Vector2(cos(ang), sin(ang))
	var v := Vector2(-sin(ang), cos(ang))
	var cc: Vector2 = c + Vector2(0.0, -s * 0.03)
	var hl := s * 0.35
	var hh := s * 0.205
	# ground shadow
	var sh := Vector2(0.0, s * 0.08)
	draw_colored_polygon(PackedVector2Array([cc - u * hl - v * hh + sh, cc + u * hl - v * hh + sh, cc + u * hl + v * hh + sh, cc - u * hl + v * hh + sh]), Color(0.03, 0.09, 0.12, 0.32))
	# dark outline
	var ol := s * 0.055
	draw_colored_polygon(PackedVector2Array([cc - u * (hl + ol) - v * (hh + ol), cc + u * (hl + ol) - v * (hh + ol), cc + u * (hl + ol) + v * (hh + ol), cc - u * (hl + ol) + v * (hh + ol)]), OUTLINE)
	# pink eraser body
	draw_colored_polygon(PackedVector2Array([cc - u * hl - v * hh, cc + u * hl - v * hh, cc + u * hl + v * hh, cc - u * hl + v * hh]), ERASER_A)
	# cream paper sleeve band
	var a0 := -s * 0.15
	var a1 := s * 0.04
	draw_colored_polygon(PackedVector2Array([cc + u * a0 - v * hh, cc + u * a1 - v * hh, cc + u * a1 + v * hh, cc + u * a0 + v * hh]), CREAM)
	# darker tip + little highlight stripe
	draw_colored_polygon(PackedVector2Array([cc + u * (hl - s * 0.09) - v * hh, cc + u * hl - v * hh, cc + u * hl + v * hh, cc + u * (hl - s * 0.09) + v * hh]), ERASER_B)
	draw_line(cc - u * (hl - s * 0.06) + v * (hh * 0.45), cc + u * (hl - s * 0.06) + v * (hh * 0.45), ERASER_A.darkened(0.18), maxf(1.5, s * 0.03), true)
	# crumbs
	for k in 3:
		var cp: Vector2 = c + Vector2((0.24 + 0.09 * float(k)), (0.26 + 0.035 * float(k % 2))) * s
		draw_circle(cp, s * (0.040 - 0.006 * float(k)), ERASER_A if k != 1 else CREAM)


## Duplicator d1: orange tile with one input block splitting into two outputs.
func _draw_dup(c: Vector2, s: float) -> void:
	_tile(c, s, DUP_BODY, DUP_DARK)
	var lw := maxf(3.2, s * 0.075)
	var p_in := Vector2(c.x - s * 0.07, c.y)
	var p_fork := Vector2(c.x + s * 0.05, c.y)
	var p_top := Vector2(c.x + s * 0.20, c.y - s * 0.22)
	var p_bot := Vector2(c.x + s * 0.20, c.y + s * 0.22)
	# fork with a dark underlay so it reads on the orange tile
	for seg in [[p_in, p_fork], [p_fork, p_top], [p_fork, p_bot]]:
		draw_line(seg[0], seg[1], OUTLINE, lw + s * 0.055, true)
	for seg in [[p_in, p_fork], [p_fork, p_top], [p_fork, p_bot]]:
		draw_line(seg[0], seg[1], CREAM, lw, true)
	# one block in, two blocks out
	_rr(Rect2(c.x - s * 0.345, c.y - s * 0.13, s * 0.26, s * 0.26), CREAM, 0.075 * s, OUTLINE, maxf(2.2, s * 0.042))
	_rr(Rect2(c.x + s * 0.155, c.y - s * 0.385, s * 0.21, s * 0.21), CREAM, 0.065 * s, OUTLINE, maxf(2.2, s * 0.042))
	_rr(Rect2(c.x + s * 0.155, c.y + s * 0.175, s * 0.21, s * 0.21), CREAM, 0.065 * s, OUTLINE, maxf(2.2, s * 0.042))


## Machine: mini teal frame with input/output pins, status light and a yellow name badge.
func _draw_machine(c: Vector2, s: float) -> void:
	var w := 0.88 * s
	var h := 0.60 * s
	var box := Rect2(c.x - w * 0.5, c.y - h * 0.5, w, h)
	_shadow(box, 0.20 * s, s)
	_rr(box, TEAL, 0.20 * s, OUTLINE, maxf(3.0, s * 0.055))
	var pin_w := s * 0.20
	for i in 2:
		var py: float = box.position.y + (0.04 + float(i) * 0.32) * s
		_rr(Rect2(box.position.x - s * 0.015, py, pin_w, pin_w), PIN_IN, 0.065 * s, OUTLINE, maxf(2.0, s * 0.04))
		_rr(Rect2(box.end.x - pin_w + s * 0.015, py, pin_w, pin_w), PIN_OUT, 0.065 * s, OUTLINE, maxf(2.0, s * 0.04))
	# status light (green = built) above the name badge
	draw_circle(Vector2(c.x, c.y - s * 0.15), s * 0.045, LIGHT_OK)
	draw_arc(Vector2(c.x, c.y - s * 0.15), s * 0.045, 0.0, TAU, 14, OUTLINE, maxf(1.8, s * 0.036), true)
	# yellow name badge with a tiny name bar
	var bw := s * 0.32
	var bh := s * 0.18
	var badge := Rect2(c.x - bw * 0.5, c.y - s * 0.045, bw, bh)
	_rr(badge, YELLOW, 0.065 * s, OUTLINE, maxf(2.2, s * 0.042))
	_rr(Rect2(c.x - bw * 0.30, badge.get_center().y - s * 0.022, bw * 0.60, s * 0.044), YELLOW_TEXT, 0.022 * s)
