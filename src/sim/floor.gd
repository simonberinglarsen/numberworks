class_name FactoryFloor
extends RefCounted
## One grid floor. Pure simulation data + per-tick logic. No rendering here.
##
## Tick order:
##   A. belts move / deliver (follow-the-leader: a packed train advances 1 tile/tick)
##   B. sources push into adjacent empty belts (pools, op outbufs, dup outbufs, machine pin buffers)
##   C. operators and duplicators fire (inputs -> outbufs)

const W := 10
const H := 16
const DIRS := [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]  # N E S W

var depth: int = 0
var parent_machine: MachineData = null
var cells: Array = []       # W*H GridCell
var machines: Array = []    # MachineData placed on this floor
var events: Array = []      # fx events produced during the last tick (drained by Sim for the view)


func _init(p_depth: int = 0, p_machine: MachineData = null) -> void:
	depth = p_depth
	parent_machine = p_machine
	cells.resize(W * H)
	for i in W * H:
		cells[i] = GridCell.new()


## Break the RefCounted reference cycles (floor <-> machines <-> cells) so a discarded floor and
## its machines can actually be freed by ref-counting (old levels / erased machines used to leak).
func dispose() -> void:
	for m in machines:
		if m != null:
			if m.floor != null and m.floor != self:
				m.floor.dispose()
			m.floor = null
			m.parent_floor = null
	machines.clear()
	for c in cells:
		if c != null:
			c.machine = null
	events.clear()
	parent_machine = null


# ------------------------------------------------------------------ helpers

func idx(p: Vector2i) -> int:
	return p.y * W + p.x


func in_bounds(p: Vector2i) -> bool:
	return p.x >= 0 and p.y >= 0 and p.x < W and p.y < H


func cell(p: Vector2i) -> GridCell:
	return cells[p.y * W + p.x]


func set_cell(p: Vector2i, c: GridCell) -> void:
	cells[p.y * W + p.x] = c


static func dir_between(p: Vector2i, q: Vector2i) -> int:
	var d: Vector2i = q - p
	for i in 4:
		if DIRS[i] == d:
			return i
	return -1


# ------------------------------------------------------------------ builders

func make_pool(p: Vector2i, digit: int) -> void:
	var c := GridCell.new()
	c.type = GridCell.T.POOL
	c.digit = digit
	set_cell(p, c)


func make_bucket(p: Vector2i, target: int, need: int, color_name: String) -> void:
	var c := GridCell.new()
	c.type = GridCell.T.BUCKET
	c.target = target
	c.need = need
	c.color_name = color_name
	set_cell(p, c)


func make_trash(p: Vector2i) -> void:
	var c := GridCell.new()
	c.type = GridCell.T.TRASH
	set_cell(p, c)


func make_belt(p: Vector2i, dir: int) -> GridCell:
	var c := GridCell.new()
	c.type = GridCell.T.BELT
	c.dir = dir
	set_cell(p, c)
	return c


func make_op(p: Vector2i, op: String) -> void:
	var c := GridCell.new()
	c.type = GridCell.T.OP
	c.op = op
	set_cell(p, c)


func make_dup(p: Vector2i) -> void:
	var c := GridCell.new()
	c.type = GridCell.T.DUP
	set_cell(p, c)


# ------------------------------------------------------------------ arithmetic

## Binary order-independent operators:
##  +  a + b
##  -  |a - b|
##  *  a * b
##  /  integer division, larger / smaller, rounded down (int mode: 23 / 2 = 11);
##     only dividing by 0 returns null (the operator holds its inputs)
static func apply_op(op: String, a: int, b: int):
	match op:
		"+":
			return a + b
		"-":
			return absi(a - b)
		"*":
			return a * b
		"/":
			var hi: int = maxi(a, b)
			var lo: int = mini(a, b)
			if lo <= 0:
				return null
			return hi / lo
	return null


## n-ary operators, fed with ALL blocks held by the operator's input slots:
##  +  sum of every input (2..4 inputs)
##  *  product of every input (2..4 inputs)
##  -  and  /  are binary only (exactly 2 inputs); with any other count the operator
##     keeps waiting (returns null) so the player sees it is misconfigured.
##  /  is integer division rounded down (larger / smaller: 23 / 2 = 11).
static func apply_op_n(op: String, vals: Array):
	if vals.size() < 2:
		return null
	match op:
		"+":
			var s: int = 0
			for v in vals:
				s += int(v)
			return s
		"*":
			var p: int = 1
			for v in vals:
				p *= int(v)
			return p
		"-", "/":
			if vals.size() != 2:
				return null
			return apply_op(op, int(vals[0]), int(vals[1]))
	return null


## Which sides of an operator tile at p are fed by a belt pointing into it.
## Indexed by side / direction: 0=N 1=E 2=S 3=W.
func op_connected(p: Vector2i) -> Array:
	var res := [false, false, false, false]
	for d in 4:
		var np: Vector2i = p + DIRS[d]
		if not in_bounds(np):
			continue
		var nc := cell(np)
		if nc.type != GridCell.T.BELT:
			continue
		var into: int = (d + 2) % 4
		if nc.dir == into or nc.alt_dir == into:
			res[d] = true
	return res


## True when cell c is one of the pin tiles belonging to THIS floor's parent machine
## (the fixed in/out tiles of an interior floor). Pins of machines placed on this floor
## (world machines, or nested machines on an interior floor) are not "own".
func _pin_is_own(c: GridCell) -> bool:
	return parent_machine != null and c.machine == parent_machine


# ------------------------------------------------------------------ tick

func tick() -> void:
	events.clear()
	# Items that do NOT move this tick must render stationary: reset every belt item's
	# "came from" cell to its own cell. Moves / pushes below overwrite it again, so only
	# blocks that actually moved this tick glide in from their previous cell.
	for y in H:
		for x in W:
			var c0 := cell(Vector2i(x, y))
			if c0.type == GridCell.T.BELT:
				c0.blocked = false
				if c0.item != null:
					c0.item_from = Vector2i(x, y)

	# ---- Phase A: belts move / deliver ----
	var visited := {}
	for y in H:
		for x in W:
			var p := Vector2i(x, y)
			if visited.has(idx(p)):
				continue
			var c := cell(p)
			if c.type == GridCell.T.BELT and c.item != null:
				_move_belt(p, visited)

	# ---- Phase B: sources push into adjacent empty belts ----
	var claimed := {}
	for y in H:
		for x in W:
			var p := Vector2i(x, y)
			var c := cell(p)
			match c.type:
				GridCell.T.POOL:
					if _push_from_source(p, c.digit, claimed, [2, 1, 3, 0]):
						events.append({"k": "pool", "p": p})
				GridCell.T.OP:
					if c.outbuf[0] != null:
						if _push_from_source(p, c.outbuf[0], claimed, [1, 2, 3, 0]):
							c.outbuf[0] = null
				GridCell.T.DUP:
					for k in 2:
						if c.outbuf[k] != null:
							if _push_from_source(p, c.outbuf[k], claimed, [1, 2, 3, 0]):
								c.outbuf[k] = null
				GridCell.T.PIN_OUT:
					# source for pins of machines PLACED ON this floor (world out pins, or
					# nested machines' out pins on an interior floor): push the outbox out
					var m = c.machine
					if m != null and not _pin_is_own(c) and m.outbox[c.pin_idx] != null:
						if _push_from_source(p, m.outbox[c.pin_idx], claimed, [1, 2, 3, 0]):
							m.outbox[c.pin_idx] = null
							events.append({"k": "pin_out", "p": p})
				GridCell.T.PIN_IN:
					# source only for this floor's OWN in pin tiles: push the parent machine's inbox in
					if _pin_is_own(c):
						var mi = c.machine
						if mi.inbox[c.pin_idx] != null:
							if _push_from_source(p, mi.inbox[c.pin_idx], claimed, [1, 2, 3, 0]):
								mi.inbox[c.pin_idx] = null

	# ---- Phase B2: belt animation clocks (only tiles that actually move advance; stalled ones freeze) ----
	for y in H:
		for x in W:
			var ca := cell(Vector2i(x, y))
			if ca.type == GridCell.T.BELT and not ca.blocked:
				ca.anim_t += 1.0

	# ---- Phase C: operators and duplicators fire ----
	for y in H:
		for x in W:
			var p := Vector2i(x, y)
			var c := cell(p)
			if c.type == GridCell.T.OP:
				# An operator fires only when EVERY side fed by a belt holds its block
				# (minimum 2 blocks) and its single output slot is free. It then consumes
				# all of those blocks and emits exactly one result.
				if c.outbuf[0] == null:
					var conn := op_connected(p)
					var filled := 0
					var ready := true
					for d in 4:
						if c.inval[d] != null:
							filled += 1
						elif conn[d]:
							ready = false
					if ready and filled >= 2:
						var vals: Array = []
						for d in 4:
							if c.inval[d] != null:
								vals.append(c.inval[d])
						var res = apply_op_n(c.op, vals)
						if res != null:
							c.outbuf[0] = res
							for d in 4:
								c.inval[d] = null
							events.append({"k": "op", "p": p, "val": res})
			elif c.type == GridCell.T.DUP:
				if c.inbuf[0] != null:
					var cands := _out_candidates(p)
					var conn0: bool = cands.size() >= 1
					var conn1: bool = cands.size() >= 2
					if conn0 and c.outbuf[0] == null and ((not conn1) or c.outbuf[1] == null):
						var v = c.inbuf[0]
						c.outbuf[0] = v
						if conn1:
							c.outbuf[1] = v
						c.inbuf[0] = null
						events.append({"k": "dup", "p": p, "val": v})


## Try to move the item on belt cell p one step forward.
## If the next cell is an occupied belt, that item is asked to move first (follow-the-leader),
## so a packed train advances 1 tile per tick and sources can refill the vacated cell.
##
## Branches consume nothing: one block in -> exactly one block out (never duplicated).
##  - While both arms can accept, turns strictly alternate (main, branch, main, ...), so
##    each arm carries half as many blocks per tick as the incoming belt.
##  - If the arm whose turn it is is STUCK (blocked downstream / not connected yet), the
##    block takes the other arm instead - a stuck arm stays stuck, the open arm keeps
##    delivering at full pace. The turn token still flips, so the stuck arm is first in
##    line again as soon as it frees up (fair alternation resumes).
##  - If both arms refuse, the block waits at the branch (backpressure).
## Returns true if the item that was on p moved away / was delivered.
func _move_belt(p: Vector2i, visited: Dictionary) -> bool:
	var pi := idx(p)
	if visited.has(pi):
		return false
	visited[pi] = true
	var c := cell(p)
	if c.type != GridCell.T.BELT or c.item == null:
		return false
	var first: int = c.dir
	if c.alt_dir != -1 and c.rr != 0:
		first = c.alt_dir
	var ok := _try_move_dir(p, c, first, visited)
	if not ok and c.alt_dir != -1:
		var other: int = c.alt_dir if first == c.dir else c.dir
		if other != first:
			ok = _try_move_dir(p, c, other, visited)
	c.blocked = not ok
	if ok and c.alt_dir != -1:
		c.rr = 1 - c.rr
	return ok


## Attempt to move the item on belt cell p toward direction d (one step).
func _try_move_dir(p: Vector2i, c: GridCell, d: int, visited: Dictionary) -> bool:
	if d < 0:
		return false
	var np: Vector2i = p + DIRS[d]
	if not in_bounds(np):
		return false
	var nc := cell(np)
	var val = c.item
	match nc.type:
		GridCell.T.BELT:
			if nc.item != null:
				if not _move_belt(np, visited):
					return false
			c.item = null
			nc.item = val
			nc.item_from = p
			visited[idx(np)] = true
			return true
		GridCell.T.OP:
			# One input slot per side. The block enters from the side opposite to the
			# belt's movement direction. If that side already holds a block, the belt
			# is refused: the item stays put and the whole line behind it stops until
			# the operator fires and frees the slot.
			var side: int = (d + 2) % 4
			if nc.inval[side] == null:
				nc.inval[side] = val
				c.item = null
				return true
		GridCell.T.DUP:
			if nc.inbuf[0] == null:
				nc.inbuf[0] = val
				c.item = null
				return true
		GridCell.T.PIN_IN:
			# consumer for pins of machines PLACED ON this floor (world machines, or nested
			# machines on an interior floor): belt delivers into that machine's inbox
			if not _pin_is_own(nc) and nc.machine != null:
				var m = nc.machine
				if m.inbox[nc.pin_idx] == null:
					m.inbox[nc.pin_idx] = val
					c.item = null
					return true
		GridCell.T.PIN_OUT:
			# consumer only for this floor's OWN out pin tiles (sink of an interior floor):
			# fills the parent machine's outbox
			if _pin_is_own(nc):
				var m = nc.machine
				if m.outbox[nc.pin_idx] == null:
					m.outbox[nc.pin_idx] = val
					c.item = null
					return true
		GridCell.T.BUCKET:
			# Buckets accept their number forever and simply count it (+1 per delivered block).
			# Any other number is refused: the block stays on the belt and backs the line up.
			if val == nc.target:
				nc.count += 1
				c.item = null
				events.append({"k": "bucket", "p": np, "col": nc.color_name, "val": val})
				return true
		GridCell.T.TRASH:
			c.item = null
			return true
	return false


## Adjacent belt cells that can receive from a source at p (not pointing back into p).
func _out_candidates(p: Vector2i) -> Array:
	var res: Array = []
	for d in [1, 2, 3, 0]:  # E S W N
		var np: Vector2i = p + DIRS[d]
		if not in_bounds(np):
			continue
		var nc := cell(np)
		if nc.type != GridCell.T.BELT:
			continue
		if nc.dir == (d + 2) % 4:
			continue
		res.append(np)
	return res


func _push_from_source(src_pos: Vector2i, value, claimed: Dictionary, order: Array) -> bool:
	for d in order:
		var np: Vector2i = src_pos + DIRS[d]
		if not in_bounds(np):
			continue
		var nc := cell(np)
		if nc.type != GridCell.T.BELT:
			continue
		if nc.item != null:
			continue
		if nc.dir == (d + 2) % 4 or nc.alt_dir == (d + 2) % 4:
			continue
		var ni := idx(np)
		if claimed.has(ni):
			continue
		claimed[ni] = true
		nc.item = value
		nc.item_from = src_pos
		return true
	return false
