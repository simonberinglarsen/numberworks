extends Node
## Autoload "Sim": world state, fixed tick, editing operations, active floor stack.
## Simulation is pure data and always runs for every floor; only the active floor is rendered.

signal changed
signal floor_changed
signal win_reached
signal fx(floor: FactoryFloor, ev: Dictionary)   # visual effects (bucket counts, op fires, d1 copies)

const W := FactoryFloor.W
const H := FactoryFloor.H
const BASE_INTERVAL := 0.5

var root: FactoryFloor = null
var path: Array = []          # floors from root down to the active floor
var tick_count: int = 0
var paused: bool = false
var speed: int = 1
var acc: float = 0.0
var machine_serial: int = 0
var win: bool = false

# progression
const SAVE_PATH := "user://numberworks.cfg"
var level: int = 1
var current_def: Dictionary = {}
var unlocks: Dictionary = {}
var save_enabled: bool = true


func _ready() -> void:
	build_level(1)


## Builds level level_num (1..100): the single input pool at (0,0) plus that level's
## 1..4 buckets (target value, colour, required count) on the bottom row.
func build_level(level_num: int = 1) -> void:
	level = clampi(level_num, 1, Levels.TOTAL)
	current_def = Levels.get_level(level)
	unlocks = Levels.unlock_for(level)
	if root != null:
		root.dispose()          # break floor<->machine reference cycles so the old level is freed
	root = FactoryFloor.new(0)
	path = [root]
	tick_count = 0
	machine_serial = 0
	win = false
	acc = 0.0
	paused = false
	speed = 1
	# the single infinite input pool at the top-left corner: 4 for levels 1-5, then a
	# per-level digit rolled around the level number (see Levels.get_level(n)["input"])
	root.make_pool(Vector2i(0, 0), int(current_def.get("input", 4)))
	# level buckets on the bottom row
	var bdefs: Array = current_def.get("buckets", [])
	var slots: Array = Levels.bucket_slots(bdefs.size())
	for i in bdefs.size():
		var b: Dictionary = bdefs[i]
		root.make_bucket(Vector2i(int(slots[i]), H - 1), int(b["target"]), int(b["need"]), String(b["color"]))
	changed.emit()
	floor_changed.emit()


func _process(delta: float) -> void:
	if paused or root == null:
		return
	acc += delta * float(speed)
	var guard := 0
	while acc >= BASE_INTERVAL and guard < 32 and not win:
		acc -= BASE_INTERVAL
		tick()
		guard += 1


## Advance the whole simulated world by one tick (every floor, recursively).
func tick() -> void:
	if root == null:
		return
	_tick_floor(root)
	_drain_fx(root)
	tick_count += 1
	if not win and all_buckets_full():
		win = true
		win_reached.emit()


func _tick_floor(f: FactoryFloor) -> void:
	f.tick()
	for m in f.machines:
		if m.floor != null:
			_tick_floor(m.floor)


## Forward this tick's fx events (every floor, recursively) to the view; keeps floors from piling up events.
func _drain_fx(f: FactoryFloor) -> void:
	for ev in f.events:
		fx.emit(f, ev)
	f.events.clear()
	for m in f.machines:
		if m.floor != null:
			_drain_fx(m.floor)


## 0..1 progress inside the current tick (for smooth block motion in the view).
func tick_progress() -> float:
	return clampf(acc / BASE_INTERVAL, 0.0, 1.0)


func active_floor() -> FactoryFloor:
	return path.back()


func all_buckets_full() -> bool:
	for c in root.cells:
		if c.type == GridCell.T.BUCKET and c.count < c.need:
			return false
	return true


# ------------------------------------------------------------------ navigation

func enter_machine(m) -> void:
	if m == null or m.floor == null:
		return
	if not path.has(m.parent_floor):
		return
	path.append(m.floor)
	floor_changed.emit()


func go_up() -> void:
	if path.size() > 1:
		path.pop_back()
		floor_changed.emit()


# ------------------------------------------------------------------ editing (active floor)

## Count operators currently on a floor (used for the "built" indicator in the view).
static func floor_has_content(f: FactoryFloor) -> bool:
	for c in f.cells:
		if c.type == GridCell.T.OP or c.type == GridCell.T.DUP or c.type == GridCell.T.BELT:
			return true
	return false


func place_op(pos: Vector2i, op: String) -> bool:
	var f := active_floor()
	if f.depth < 1:
		return false
	if not (unlocks.get("ops", []) as Array).has(op):
		return false
	if not f.in_bounds(pos):
		return false
	if f.cell(pos).type != GridCell.T.EMPTY:
		return false
	f.make_op(pos, op)
	changed.emit()
	return true


func place_dup(pos: Vector2i) -> bool:
	var f := active_floor()
	if not bool(unlocks.get("d1", false)):
		return false
	if not f.in_bounds(pos) or f.cell(pos).type != GridCell.T.EMPTY:
		return false
	f.make_dup(pos)
	changed.emit()
	return true


func place_machine(pos: Vector2i, kind: String) -> bool:
	var f := active_floor()
	if f.depth >= 2:
		return false
	if f.depth == 0 and not bool(unlocks.get("machine", false)):
		return false
	if f.depth == 1 and not bool(unlocks.get("nest", false)):
		return false
	var counts := MachineData.counts_for(kind)
	var in_c: int = counts.x
	var out_c: int = counts.y
	var h: int = maxi(maxi(in_c, out_c), 2)
	var left: int = pos.x - 1
	var top: int = pos.y
	if left < 0 or left + 2 >= W or top < 0 or top + h > H:
		return false
	for yy in h:
		for xx in 3:
			if f.cell(Vector2i(left + xx, top + yy)).type != GridCell.T.EMPTY:
				return false

	machine_serial += 1
	var m := MachineData.new()
	m.kind = kind
	m.in_count = in_c
	m.out_count = out_c
	m.size = Vector2i(3, h)
	m.top_left = Vector2i(left, top)
	m.serial = machine_serial
	m.name = MachineData.name_for_serial(machine_serial)
	m.gender = MachineData.gender_for_serial(machine_serial)
	m.parent_floor = f
	m.inbox.resize(in_c)
	m.outbox.resize(out_c)
	for k in in_c:
		m.inbox[k] = null
	for k in out_c:
		m.outbox[k] = null

	# footprint on this floor
	_write_machine_cells(f, m)

	# interior floor one nesting level down: pins become fixed source/sink tiles, vertically
	# centred on the floor (left edge = inputs, right edge = outputs)
	var inner := FactoryFloor.new(f.depth + 1, m)
	var in_row0: int = MachineData.pin_row0(in_c)
	var out_row0: int = MachineData.pin_row0(out_c)
	for k in in_c:
		var ic := GridCell.new()
		ic.type = GridCell.T.PIN_IN
		ic.machine = m
		ic.pin_idx = k
		inner.set_cell(Vector2i(MachineData.PIN_COL_IN, in_row0 + k), ic)
	for k in out_c:
		var oc := GridCell.new()
		oc.type = GridCell.T.PIN_OUT
		oc.machine = m
		oc.pin_idx = k
		inner.set_cell(Vector2i(MachineData.PIN_COL_OUT, out_row0 + k), oc)
	m.floor = inner

	f.machines.append(m)
	changed.emit()
	return true


## Writes the machine's footprint cells (body + input pins on the left, output pins on the right).
func _write_machine_cells(f: FactoryFloor, m: MachineData) -> void:
	var tl: Vector2i = m.top_left
	for yy in m.size.y:
		for xx in 3:
			var c := GridCell.new()
			c.type = GridCell.T.MACHINE
			c.machine = m
			f.set_cell(Vector2i(tl.x + xx, tl.y + yy), c)
	for k in m.in_count:
		var pc := GridCell.new()
		pc.type = GridCell.T.PIN_IN
		pc.machine = m
		pc.pin_idx = k
		f.set_cell(Vector2i(tl.x, tl.y + k), pc)
	for k in m.out_count:
		var pc2 := GridCell.new()
		pc2.type = GridCell.T.PIN_OUT
		pc2.machine = m
		pc2.pin_idx = k
		f.set_cell(Vector2i(tl.x + 2, tl.y + k), pc2)


## Can machine m be moved so its top-left corner sits at new_tl? Only empty tiles and belts
## may be under the destination (belts get wiped); pools, buckets, operators, d1 and other
## machines/pins (the fixed sources/sinks) are never overwritten. Its own old cells are free.
func can_move_machine(m: MachineData, new_tl: Vector2i) -> bool:
	if m == null or m.parent_floor == null:
		return false
	var f: FactoryFloor = m.parent_floor
	if not f.machines.has(m):
		return false
	if new_tl.x < 0 or new_tl.x + 2 >= W or new_tl.y < 0 or new_tl.y + m.size.y > H:
		return false
	for yy in m.size.y:
		for xx in 3:
			var c := f.cell(new_tl + Vector2i(xx, yy))
			if c.machine == m:
				continue
			if c.type != GridCell.T.EMPTY and c.type != GridCell.T.BELT:
				return false
	return true


## Moves machine m (whole: interior floor and buffers come along). Belts under the new footprint
## are deleted so the player has to rebuild them; returns how many belts were wiped, or -1 if
## the move is not allowed.
func move_machine(m: MachineData, new_tl: Vector2i) -> int:
	if not can_move_machine(m, new_tl):
		return -1
	var f: FactoryFloor = m.parent_floor
	# lift the machine off its old cells
	for yy in m.size.y:
		for xx in 3:
			var old_p: Vector2i = m.top_left + Vector2i(xx, yy)
			if f.cell(old_p).machine == m:
				f.set_cell(old_p, GridCell.new())
	# wipe belts under the new footprint
	var wiped := 0
	for yy in m.size.y:
		for xx in 3:
			var np: Vector2i = new_tl + Vector2i(xx, yy)
			if f.cell(np).type == GridCell.T.BELT:
				f.set_cell(np, GridCell.new())
				wiped += 1
	m.top_left = new_tl
	_write_machine_cells(f, m)
	changed.emit()
	return wiped


func erase(pos: Vector2i) -> bool:
	var f := active_floor()
	if not f.in_bounds(pos):
		return false
	var c := f.cell(pos)
	match c.type:
		GridCell.T.BELT, GridCell.T.OP, GridCell.T.DUP:
			f.set_cell(pos, GridCell.new())
			changed.emit()
			return true
		GridCell.T.MACHINE, GridCell.T.PIN_IN, GridCell.T.PIN_OUT:
			var m = c.machine
			if m == null:
				return false
			# this floor's own interior pin tiles are fixed and cannot be erased (machines
			# placed on an interior floor can be erased/moved whole, like on the world floor)
			if c.machine == f.parent_machine:
				return false
			for yy in m.size.y:
				for xx in 3:
					var fp := Vector2i(m.top_left.x + xx, m.top_left.y + yy)
					if f.cell(fp).machine == m:
						f.set_cell(fp, GridCell.new())
			f.machines.erase(m)
			if m.floor != null:
				m.floor.dispose()
				m.floor = null
			m.parent_floor = null
			changed.emit()
			return true
	return false


func lay_path(cells_path: Array) -> bool:
	if cells_path == null or cells_path.size() < 2:
		return false
	var f := active_floor()
	var c0 := f.cell(cells_path[0])
	var start_branch: bool = (c0.type == GridCell.T.BELT)
	var changed_any := false
	for i in range(0, cells_path.size() - 1):
		var p: Vector2i = cells_path[i]
		var q: Vector2i = cells_path[i + 1]
		var pd := FactoryFloor.dir_between(p, q)
		if pd == -1:
			continue
		var c := f.cell(p)
		if i == 0 and start_branch:
			# dragging forward along the belt's current direction just continues the line,
			# it does not create a redundant branch
			if pd != c.dir:
				c.alt_dir = pd
				c.rr = 0
				changed_any = true
			continue
		if c.type == GridCell.T.EMPTY:
			var nb := GridCell.new()
			nb.type = GridCell.T.BELT
			nb.dir = pd
			f.set_cell(p, nb)
			changed_any = true
		elif c.type == GridCell.T.BELT:
			if c.dir != pd:
				c.dir = pd
				changed_any = true
		# anything else is not belt-placeable: the previous belt points into it
	if changed_any:
		changed.emit()
	return changed_any


# ------------------------------------------------------------------ progress save (user://)

## Last level the player was on (1..100); 1 when there is no save yet or saving is disabled.
func load_progress() -> int:
	if not save_enabled:
		return 1
	var cf := ConfigFile.new()
	if cf.load(SAVE_PATH) != OK:
		return 1
	return clampi(int(cf.get_value("progress", "level", 1)), 1, Levels.TOTAL)


func save_progress(n: int) -> void:
	if not save_enabled:
		return
	var cf := ConfigFile.new()
	cf.load(SAVE_PATH)
	cf.set_value("progress", "level", clampi(n, 1, Levels.TOTAL))
	cf.save(SAVE_PATH)


## Audio settings (stored in the same save file): music/sfx on-off + volumes 0..1.
func load_settings() -> Dictionary:
	var s := {"music_on": true, "sfx_on": true, "music_vol": 0.7, "sfx_vol": 0.8}
	if not save_enabled:
		return s
	var cf := ConfigFile.new()
	if cf.load(SAVE_PATH) != OK:
		return s
	s["music_on"] = bool(cf.get_value("settings", "music_on", true))
	s["sfx_on"] = bool(cf.get_value("settings", "sfx_on", true))
	s["music_vol"] = clampf(float(cf.get_value("settings", "music_vol", 0.7)), 0.0, 1.0)
	s["sfx_vol"] = clampf(float(cf.get_value("settings", "sfx_vol", 0.8)), 0.0, 1.0)
	return s


func save_settings(s: Dictionary) -> void:
	if not save_enabled:
		return
	var cf := ConfigFile.new()
	cf.load(SAVE_PATH)
	cf.set_value("settings", "music_on", bool(s.get("music_on", true)))
	cf.set_value("settings", "sfx_on", bool(s.get("sfx_on", true)))
	cf.set_value("settings", "music_vol", clampf(float(s.get("music_vol", 0.7)), 0.0, 1.0))
	cf.set_value("settings", "sfx_vol", clampf(float(s.get("sfx_vol", 0.8)), 0.0, 1.0))
	cf.save(SAVE_PATH)
