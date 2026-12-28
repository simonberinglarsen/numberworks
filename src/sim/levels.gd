class_name Levels
extends RefCounted
## 100 deterministic draft levels for Numberworks.
##
## Rules used to generate the draft (every level is fixed, no runtime randomness):
##   input digit : levels 1-5 -> 4; levels 6-100 -> random around the level number:
##                 clamp(level + rng(-5..+5), 1, 99)  (so it grows with the level, +-5 jitter)
##   outputs     : levels 1-5 -> 1 output, 6-14 -> 2, 15-19 -> 3, 20-100 -> 4
##                 (boundary overlaps resolved as 1-5 / 6-14 / 15-19 / 20-100)
##   target values: random 0..99, all distinct within a level; every level with 2+ outputs
##                 has 1 or 2 prime targets, single-output levels 2-5 ask for a prime.
##                 Level 1 is the belt-only tutorial (input 4 -> output 4, need 10) and
##                 level 100 is the classic finale (51, 79, 0, 99 -> one prime: 79).
##   needs       : main bucket need climbs 10 -> 72 with the level (+15 on every 9th level,
##                 capped at 90); other buckets scale x0.65 / x0.5 / x0.4; clamped 3..99.
##   unlocks     : 1 belt+erase only; 2 machine tool + all 4 operators; 3 + d1;
##                 6 + nested machines.

const TOTAL := 100
const COLORS := ["RED", "YEL", "WHT", "BLK"]
const SLOTS := {
	1: [5],
	2: [3, 6],
	3: [1, 4, 7],
	4: [1, 3, 5, 7],
}
const PRIMES := [2, 3, 5, 7, 11, 13, 17, 19, 23, 29, 31, 37, 41, 43, 47, 53, 59, 61, 67, 71, 73, 79, 83, 89, 97]
const FINAL_TARGETS := [51, 79, 0, 99]
const FINAL_NEEDS := [30, 20, 20, 15]


## Tool unlocks for level n (1..100).
static func unlock_for(n: int) -> Dictionary:
	if n <= 1:
		return {"machine": false, "d1": false, "ops": [], "nest": false}
	return {"machine": n >= 2, "d1": n >= 3, "ops": ["+", "-", "*", "/"], "nest": n >= 6}


## Number of output buckets for level n.
static func output_count(n: int) -> int:
	if n <= 5:
		return 1
	if n <= 14:
		return 2
	if n <= 19:
		return 3
	return 4


## Full definition of level n:
##   {"level": n, "title": String, "input": int,
##    "buckets": [{"target": int, "need": int, "color": String}, ...]}
static func get_level(n: int) -> Dictionary:
	n = clampi(n, 1, TOTAL)
	if n == 1:
		return {"level": 1, "title": "FIRST RUN", "input": 4, "buckets": _mk_buckets([[4, 10]])}
	var rng := RandomNumberGenerator.new()
	rng.seed = n * 104729 + 7919          # fixed seed per level -> same draft every run
	var input_digit: int = _roll_input(n, rng)
	if n == 100:
		var fpairs: Array = []
		for i in 4:
			fpairs.append([int(FINAL_TARGETS[i]), int(FINAL_NEEDS[i])])
		return {"level": 100, "title": "GRAND FINALE", "input": input_digit, "buckets": _mk_buckets(fpairs)}

	var count: int = output_count(n)
	var targets: Array = _roll_outputs(count, rng)
	var main_need: int = clampi(8 + int(floor(float(n) * 0.6)), 10, 72)
	if n % 9 == 0:
		main_need = mini(90, main_need + 15)
	var factors: Array = [1.0, 0.65, 0.5, 0.4]
	var pairs: Array = []
	for i in count:
		var need: int = clampi(int(round(float(main_need) * float(factors[i % factors.size()]))), 3, 99)
		pairs.append([int(targets[i]), need])
	return {"level": n, "title": "", "input": input_digit, "buckets": _mk_buckets(pairs)}


static func bucket_slots(count: int) -> Array:
	return SLOTS.get(count, SLOTS[4])


## Input digit: 4 for levels 1-5, then level number +-5 (clamped 1..99).
static func _roll_input(n: int, rng: RandomNumberGenerator) -> int:
	if n <= 5:
		return 4
	return clampi(mini(n, 99) + rng.randi_range(-5, 5), 1, 99)


## Distinct targets 0..99; 1 or 2 primes (single-output levels get 1 prime).
static func _roll_outputs(count: int, rng: RandomNumberGenerator) -> Array:
	var out: Array = []
	var primes_wanted: int = 1
	if count == 1:
		primes_wanted = 1
	elif count == 2:
		primes_wanted = 1 if rng.randf() < 0.6 else 2
	else:
		primes_wanted = 1 if rng.randf() < 0.5 else 2
	while out.size() < primes_wanted:
		var p: int = int(PRIMES[rng.randi_range(0, PRIMES.size() - 1)])
		if not out.has(p):
			out.append(p)
	while out.size() < count:
		var v: int = rng.randi_range(0, 99)
		if out.has(v) or _is_prime(v):
			continue
		out.append(v)
	# deterministic Fisher-Yates shuffle so primes land in random bucket slots
	for i in range(out.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var tmp = out[i]
		out[i] = out[j]
		out[j] = tmp
	return out


static func _is_prime(v: int) -> bool:
	return PRIMES.has(v)


static func _mk_buckets(pairs: Array) -> Array:
	var out: Array = []
	var used: Array = []
	for i in pairs.size():
		var t: int = clampi(int(pairs[i][0]), 0, 99)
		var need: int = clampi(int(pairs[i][1]), 1, 99)
		var col: String = _pick_color(t, used)
		used.append(col)
		out.append({"target": t, "need": need, "color": col})
	return out


## 51/79/0/99 keep their iconic colours when present; every other target takes the next free
## colour in RED, YEL, WHT, BLK order so a level's buckets always have distinct colours.
static func _pick_color(target: int, used: Array) -> String:
	var pref := ""
	if target == 51:
		pref = "RED"
	elif target == 79:
		pref = "YEL"
	elif target == 0:
		pref = "WHT"
	elif target == 99:
		pref = "BLK"
	if pref != "" and not used.has(pref):
		return pref
	for c in COLORS:
		if not used.has(c):
			return c
	return COLORS[0]
