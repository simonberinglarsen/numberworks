class_name MachineData
extends RefCounted
## A pin frame placed on a floor plus the interior floor (one nesting level down).

const PIN_COL_IN := 0
const PIN_COL_OUT := FactoryFloor.W - 1

## 50 short male names + 50 short female names. Machines get named from these lists,
## alternating male/female by serial: #1 John (m), #2 Betty (f), #3 Mike (m), #4 Mary (f), ...
## After 100 machines the list wraps around.
const MALE_NAMES := [
	"John", "Mike", "Dave", "Paul", "Mark", "Luke", "Jack", "Ryan", "Sean", "Nick",
	"Alex", "Matt", "Josh", "Sam", "Ben", "Tom", "Max", "Leo", "Eli", "Ian",
	"Carl", "Greg", "Pete", "Fred", "Hank", "Walt", "Doug", "Gary", "Neil", "Kurt",
	"Owen", "Ezra", "Milo", "Finn", "Cole", "Dean", "Gene", "Hugh", "Joel", "Kirk",
	"Lyle", "Otto", "Troy", "Rex", "Seth", "Todd", "Wade", "Zane", "Abe", "Gus",
]
const FEMALE_NAMES := [
	"Betty", "Mary", "Anna", "Lisa", "Emma", "Ruth", "Jane", "Kate", "Rose", "Judy",
	"Lucy", "Nora", "Ella", "Faye", "Gwen", "Hana", "Ines", "Jill", "Kara", "Lena",
	"Mona", "Nina", "Opal", "Pam", "Rita", "Sara", "Tess", "Uma", "Vera", "Wren",
	"Yara", "Zoe", "Abby", "Beth", "Cleo", "Dora", "Erin", "Flora", "Greta", "Hazel",
	"Iris", "Josie", "Kiki", "Lola", "Mabel", "Nell", "Olive", "Pippa", "Rosa", "Tilly",
]

var kind: String = "m1"
var in_count: int = 1
var out_count: int = 1
var size: Vector2i = Vector2i(3, 2)
var top_left: Vector2i = Vector2i.ZERO
var serial: int = 0
var name: String = ""
var gender: String = "M"    # "M" or "F" (drives the badge colour; alternates with the serial)

var inbox: Array = []      # 1-slot buffer per input pin (fed from parent floor belts)
var outbox: Array = []     # 1-slot buffer per output pin (fed from interior)

var floor: FactoryFloor = null         # interior floor (depth + 1)
var parent_floor: FactoryFloor = null  # floor this machine sits on


func display_name() -> String:
	return name if name != "" else kind


## First interior pin row for a group of `count` pins: the pins sit vertically centred on the
## 16-row interior floor, still on the left edge (inputs) / right edge (outputs).
## H=16: 1 pin -> row 7; 2 pins -> rows 7,8; 4 pins -> rows 6,7,8,9.
static func pin_row0(count: int) -> int:
	return (FactoryFloor.H - count) >> 1


## Name for machine #serial: odd serials get the next male name, even serials the next female
## name (John, Betty, Mike, Mary, ...), wrapping around every 100 machines.
static func name_for_serial(p_serial: int) -> String:
	var i: int = ((p_serial - 1) % 100 + 100) % 100
	var k: int = i >> 1
	if i % 2 == 0:
		return MALE_NAMES[k % MALE_NAMES.size()]
	return FEMALE_NAMES[k % FEMALE_NAMES.size()]


## "M" for odd serials (male names), "F" for even serials (female names).
static func gender_for_serial(p_serial: int) -> String:
	return "M" if (p_serial % 2) == 1 else "F"


## Machine frames: m1 1->1, m2 1->2, m3 2->4, m4 2->1.
static func counts_for(kind_name: String) -> Vector2i:
	match kind_name:
		"m1":
			return Vector2i(1, 1)
		"m2":
			return Vector2i(1, 2)
		"m3":
			return Vector2i(2, 4)
		"m4":
			return Vector2i(2, 1)
	return Vector2i(1, 1)


static func description(kind_name: String) -> String:
	var c := counts_for(kind_name)
	return "%d > %d" % [c.x, c.y]
