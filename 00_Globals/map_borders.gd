## The map borders that change with the story.
##
## MetSys draws every cell border from a number authored in the map editor, and that
## number never changes on its own. Two of this map's borders are meant to: a secret
## passage that has to read as a plain wall until the player has been through it, and
## a security latch that has to read as shut until whatever opens it has happened.
##
## Both are still authored once, in the map editor, as the border they [i]really[/i]
## are. What this holds is a runtime override on each of them (see
## [method MetroidvaniaSystem.get_cell_override]) saying what to draw instead, and it
## rebuilds every one of those overrides from the save whenever the player spawns.
##
## A border belongs to the two cells either side of it and both are written, always,
## because the theme shares borders and either cell may be the one on screen. See
## [method _set_both_sides], which is the whole of that reasoning.
##
## [b]Secret passages[/b] ([constant SECRET], the dithered wall) need no code at all.
## They are found by reading the map, so drawing one in the editor is the whole job:
## it is a plain wall until the player crosses it — from either side — and the
## dithered wall from then on.
##
## [b]Security latches[/b] ([constant LOCKED]) are found by reading the map too, but
## [i]what opens one[/i] is a decision rather than a fact about the map, so each lock in
## [constant LOCKS] says which latches are its own: every latch inside a region of the
## map, or latches named one by one. Opening that lock turns every latch it owns into
## [constant UNLOCKED]. A latch no lock owns stays shut forever and says so in a
## warning (see [method _validate_table]).
##
## [b]Saving.[/b] There is no save format here. A revealed passage and an opened lock
## are each a flag [SaveManager] keeps ([method SaveManager.reveal_map_secret] and
## [method SaveManager.open_map_lock]), written with the rest of the save and read
## back with it, and every spawn rebuilds the map from those flags. That is what makes
## the two things the player expects fall out for free: a
## passage found and then died on before saving is a wall again on the reload, and a
## save whose locks were open comes back with them open — including in rooms the
## player has not returned to yet, since none of this needs the room to be loaded. A
## lock opened by doors keeps no flag at all: it is open when its doors are, so it is
## saved, and taken back, along with them. The airlock keeps none either: it is open
## while the save has the airlock open.
extends Node

#region What the border numbers mean

## Border values as they are authored in the MetSys map editor. [code]0[/code] and
## [code]1[/code] are MetSys' own wall and passage; anything higher indexes
## [member MapTheme.borders], so [constant LOCKED] is [code]borders[0][/code],
## [constant UNLOCKED] is [code]borders[1][/code] and [constant SECRET] is
## [code]borders[2][/code].
const WALL := 0
## An ordinary opening between two cells.
const PASSAGE := 1
## A security latch, shut: the border the player cannot pass yet. Authored on both
## sides of the latch.
const LOCKED := 2
## A security latch, open. Never authored — this is only ever what a
## [constant LOCKED] border becomes.
const UNLOCKED := 3
## A secret passage, revealed: the dithered wall. Authored on both sides of the
## passage, and drawn as a plain [constant WALL] until the player crosses it.
const SECRET := 4

#endregion

#region Which lock opens which latch

## The station's main power. Everything the fuse brings back to life.
const STATION_POWER := &"station_power"

## The airlock to the player's own ship. Not on the station's power, and not opened with
## [method open_lock]: it is drawn open exactly while the save has the airlock open
## ([method SaveManager.is_airlock_open]). That is from when the console in Limbo's
## control room is destroyed until the player passes the point of no return in the
## service hall, where it shuts behind them for good.
const SHIP_AIRLOCK := &"ship_airlock"

## The way out of the Crew Quarters at the end of the theater: four doors in a row, the
## small one on the theater's own button and the three-part one behind it on the
## kitchen's, the storage room's and the recycling center's.
const BRS_ACCESS := &"brs_access"

## Every lock, and the security latches it owns.
##
## A lock owns latches in either or both of two ways:
## [br]- [code]"region"[/code]: every latch with that region of the map on [i]both[/i]
## sides. Regions are read off the map's cell groups the way the music reads them (see
## [CellGroupParser]), so a latch drawn between two of the region's rooms is the lock's
## with no change here, and moving the region about the map takes its latches along. A
## latch on the region's edge leads somewhere else, and is left to whatever opens that.
## [br]- [code]"borders"[/code]: latches named one by one, as the cell a latch belongs to
## and the side of that cell it is on: [code]"x,y,layer:R"[/code], with
## [code]R D L U[/code] for right, down, left and up. A latch sits between two cells and
## so has two names — either will do, they are folded together on load. A latch named
## here is this lock's even if it lies inside another lock's region.
##
## A lock is opened by code, with [method open_lock], unless it lists:
## [br]- [code]"doors"[/code]: doors by the name they are saved under (their
## [code]door_name[/code]). The lock is open exactly when every one of them is, and the
## map catches up as the last of them finishes opening (see
## [signal GlobalSignals.door_opened]).
##
## The airlock ([constant SHIP_AIRLOCK]) is the one lock that is neither: it follows the
## airlock itself.
##
## [b]To add a latch:[/b] draw it in the map editor as [constant LOCKED] on both sides.
## Inside a region a lock already owns, that is the whole job. Anywhere else, name it
## here under the lock that should open it. A latch no lock owns can never open, and
## says so in a warning at startup.
const LOCKS := {
	# The docking bay. Dead until the fuse goes in, and then all of it opens at once.
	STATION_POWER: {
		"region": &"Docking Bay",
	},
	# The one door into the docking bay the power does not open. It is on the bay's
	# edge, so the region above leaves it out already; this names it, and
	# SHIP_AIRLOCK says what opens it.
	SHIP_AIRLOCK: {
		"borders": ["1,-2,0:R"], # boarding tunnel -> bay alpha
	},
	BRS_ACCESS: {
		"borders": ["8,0,0:R"], # theater -> BRS access
		"doors": ["BRS Front Access", "BRS Access Door"],
	},
}

## The keys a lock in [constant LOCKS] may have. Any other is a typo, and is reported.
const LOCK_KEYS : Array[String] = ["region", "borders", "doors"]

#endregion

#region Internals

## Direction index [b]->[/b] the step to the cell on the other side of that border.
## Matches [enum MetroidvaniaSystem.R] and friends, which is the order MetSys stores
## a cell's four borders in.
const FWD : Array[Vector3i] = [
	Vector3i(1, 0, 0), # R
	Vector3i(0, 1, 0), # D
	Vector3i(-1, 0, 0), # L
	Vector3i(0, -1, 0), # U
]

## Direction index [b]->[/b] its letter in a border name, as written in
## [constant LOCKS].
const DIR_NAMES : Array[String] = ["R", "D", "L", "U"]

## No border at all: the two cells either side of it are open to each other, and
## MetSys draws nothing between them. Never written over — see
## [method _set_both_sides].
const NO_BORDER := -1

## Every secret passage in the map, by border name. Read out of the map once, at
## startup, since the map itself never changes at runtime.
var _secrets : Dictionary[String, Vector4i]

## Every security latch in the map, by border name.
var _latches : Dictionary[String, Vector4i]

## Border name [b]->[/b] the lock that opens it, worked out from [constant LOCKS] and
## the map once, at startup.
var _lock_of : Dictionary[String, StringName]

## The cell the player was in before the one they are in now, which is what says which
## border they just crossed. [constant Vector3i.MAX] until they have moved since
## spawning.
var _previous_cell := Vector3i.MAX

#endregion

func _ready() -> void:
	_read_map()
	_read_table()
	_validate_table()
	# A spawn is the one moment that follows both a load and a new game, and it lands
	# before the load screen lifts, so it is where the save becomes the authority
	# again — including after a death, which reloads the save from disk and so takes
	# back everything found since it was written.
	GlobalSignals.player_spawned.connect(_on_player_spawned)
	GlobalSignals.RestoreStationPower.connect(open_lock.bind(STATION_POWER))
	GlobalSignals.door_opened.connect(_on_door_opened)
	GlobalSignals.airlock_changed.connect(_redraw_lock.bind(SHIP_AIRLOCK))
	MetSys.cell_changed.connect(_on_cell_changed)
	# Anything that redraws the map announces itself here first, and every map view
	# listens to the same signal. Being an autoload we are connected before any of
	# them, so correcting the borders now means no view can draw a border we have not
	# brought up to date yet — including the moment a save is restored, which puts
	# back the overrides as they were written and emits nothing at all.
	#
	# This cannot loop: a pass that changes nothing emits nothing, and a pass that
	# does emits only on the next frame (see CellOverride._queue_commit).
	MetSys.map_updated.connect(_apply_all)

#region Public API

## Reveals the secret passage on the given side of the given cell, as though the
## player had crossed it. Done for you when they actually do; this is for a passage
## that should also open some other way.
func reveal_secret(coords: Vector3i, direction: int) -> void:
	var id := _name_of(_canonical(coords, direction))
	if not id in _secrets:
		push_warning("MapBorders: no secret passage at %s, so there is nothing to reveal." % id)
		return
	if not SaveManager.reveal_map_secret(id):
		return
	_apply_secret(id)

## Whether the secret passage on the given side of the given cell has been revealed.
func is_secret_revealed(coords: Vector3i, direction: int) -> bool:
	return SaveManager.is_map_secret_revealed(_name_of(_canonical(coords, direction)))

## Opens a lock, and with it every latch it owns (see [constant LOCKS]). Saved from
## this moment with the rest of the game, so it survives a save and is taken back if
## the player dies before making one.
##
## Safe to call again on a lock that is already open.
func open_lock(lock: StringName) -> void:
	if not lock in LOCKS:
		push_warning("MapBorders: no lock named \"%s\" in LOCKS, so opening it does nothing." % lock)
		return
	if lock == SHIP_AIRLOCK:
		push_warning("MapBorders: the airlock is drawn as the save has it, so open_lock() does nothing to it. Use SaveManager.open_airlock().")
		return
	if not SaveManager.is_loaded():
		return
	# Written down and drawn even when the lock already reads as open. What makes it read
	# so can be a fact [method is_lock_open] looks at that another listener to the same
	# signal wrote a moment ago -- [SaveManager] hears the fusebox before we do and puts
	# the power down first -- and the latches still have to be drawn open now.
	SaveManager.open_map_lock(lock)
	_apply_lock(lock, true)

## Whether a lock is open.
func is_lock_open(lock: StringName) -> bool:
	# The airlock is a fact the save keeps for itself, and the one lock that shuts again.
	# So it is that fact alone, read ahead of the flag, which could only hold it open.
	if lock == SHIP_AIRLOCK:
		return SaveManager.is_airlock_open()
	if SaveManager.is_map_lock_open(lock):
		return true
	# The station's power is a fact the save keeps for itself, and a [CustomSaveData]
	# can set that and nothing else, so it is read as well as the flag. Without this,
	# powering the station that way would light the bay up and leave its doors drawn
	# shut.
	if lock == STATION_POWER:
		return SaveManager.is_station_powered()
	# A lock that lists doors is open exactly when all of them are. Their own saved state
	# is the whole of it, so a save written before the lock was in the table, with the
	# doors already open, still comes back with the way through drawn open.
	var doors: Array = LOCKS.get(lock, {}).get("doors", [])
	return not doors.is_empty() and doors.all(SaveManager.is_item_id_collected)

#endregion

#region Watching the player cross

## Puts the map back into the state the save describes, and takes the cell the player
## has just been placed in as their new starting point — they were put there rather
## than walking there, so it is no crossing.
func _on_player_spawned() -> void:
	_previous_cell = _player_cell()
	_apply_all()

## Reveals a secret passage the moment the player steps through it.
##
## A step only counts as a crossing if it lands on a neighbouring cell of the same
## layer. Anything further is a teleport — a respawn, a load, a lift between layers —
## and is noted as the new starting point without revealing anything.
func _on_cell_changed(new_cell: Vector3i) -> void:
	var from := _previous_cell
	_previous_cell = new_cell
	if from == Vector3i.MAX or from == new_cell or from.z != new_cell.z:
		return

	for direction in 4:
		if from + FWD[direction] != new_cell:
			continue
		if _name_of(_canonical(from, direction)) in _secrets:
			reveal_secret(from, direction)
		return

## The cell the player is standing in, worked out from their position exactly the way
## [method MetroidvaniaSystem.set_player_position] does.
##
## MetSys' own [member MetroidvaniaSystem.last_player_position] is still describing
## wherever the player was before a spawn — they are teleported and the load screen
## lifts before the next physics frame reports where they landed — so priming from it
## would leave the cell they spawned in unknown, and a passage crossed on their first
## step out of it unrevealed.
func _player_cell() -> Vector3i:
	var room: MetroidvaniaSystem.RoomInstance = MetSys.get_current_room_instance()
	var player := PlayerManager.player
	if room == null or player == null:
		return Vector3i.MAX
	var flat: Vector2i = Vector2i((player.position / MetSys.settings.in_game_cell_size).floor()) + room.min_cell
	return Vector3i(flat.x, flat.y, MetSys.current_layer)

#endregion

#region Putting the map into the state the save describes

## Rebuilds the override on every special border in the map from the save flags.
##
## Cheap enough to do outright — there are a few dozen such borders in the whole map —
## and doing it outright is what makes it idempotent: it is the same pass whether the
## game has just started, just loaded, or just watched a door open, so nothing can
## drift out of step with the save.
func _apply_all() -> void:
	if not SaveManager.is_loaded():
		return
	for id in _secrets:
		_apply_secret(id)

	# Each lock is read once for the whole pass rather than once per latch on it. The
	# answer is the same for every latch under a lock, and reading it can reach into
	# [GameManager], which is not always there to ask.
	var open: Dictionary[StringName, bool]
	for lock: StringName in LOCKS:
		open[lock] = is_lock_open(lock)

	for id in _latches:
		_apply_latch(id, open.get(_lock_of.get(id, &""), false))

## Redraws the latches a door is one of the keys to, once it has finished opening.
##
## In the ordinary run of play this is what draws such a latch open, so the minimap
## shows the way through as the last door stops moving. A door can be saved as it
## [i]starts[/i] to move (the small theater door is), and that is when
## [method is_lock_open] says yes; it is only that the map is seldom redrawn for any
## other reason in the second between.
func _on_door_opened(door_name: String) -> void:
	for lock: StringName in LOCKS:
		if door_name in LOCKS[lock].get("doors", []):
			_redraw_lock(lock)

## Draws every latch [param lock] owns as open or shut, whichever it is now.
func _redraw_lock(lock: StringName) -> void:
	_apply_lock(lock, is_lock_open(lock))

## Draws every latch [param lock] owns as open or shut.
func _apply_lock(lock: StringName, open: bool) -> void:
	for id in _latches:
		if _lock_of.get(id, &"") == lock:
			_apply_latch(id, open)

## Draws a secret passage as itself once it has been found, and as a plain wall until
## then.
func _apply_secret(id: String) -> void:
	_set_both_sides(_secrets[id], SECRET if SaveManager.is_map_secret_revealed(id) else WALL)

## Draws a security latch as open or shut.
func _apply_latch(id: String, open: bool) -> void:
	_set_both_sides(_latches[id], UNLOCKED if open else LOCKED)

## Writes [param value] onto both sides of a border, which is what makes it look the
## same whichever of the two cells the player has discovered.
##
## The theme shares borders, so the one line drawn between two cells is drawn from
## whichever of them is on screen. MetSys folds the two facing values together with
## max(), but only for a neighbour the player has [i]already discovered[/i] (see
## CellView._draw_shared_borders) — a cell discovered on its own draws its own value
## and nothing else. Writing one side and trusting max() to carry it therefore only
## works if the player happens to have found the room on the side that was written,
## which for a door between two rooms is a coin toss.
##
## Writing both sides also settles the borders authored differently on each side, in
## favour of the special one: a passage facing a secret is a wall while the secret is
## hidden, and the secret once it is found.
##
## A side the map editor left empty is the one thing not written. There is no border
## drawn there to correct, and putting one in would draw a wall through the middle of
## a room.
func _set_both_sides(border: Vector4i, value: int) -> void:
	var near := Vector3i(border.x, border.y, border.z)
	var direction: int = border.w
	_set_side(near, direction, value)
	_set_side(near + FWD[direction], _opposite(direction), value)

## Overrides one side of one border.
func _set_side(coords: Vector3i, direction: int, value: int) -> void:
	var cell: MetroidvaniaSystem.MapData.CellData = MetSys.map_data.get_cell_at(coords)
	if cell == null or cell.borders[direction] == NO_BORDER:
		return
	var override: MetroidvaniaSystem.MapData.CellOverride = cell.get_override()
	if override == null:
		override = MetSys.get_cell_override(coords)
	override.set_border(direction, value)

#endregion

#region Border names

## The canonical form of a border. The two cells either side of one both name it, so
## both are folded onto the lower cell's [constant MetroidvaniaSystem.R] or
## [constant MetroidvaniaSystem.D] side and a border ends up with exactly one name.
func _canonical(coords: Vector3i, direction: int) -> Vector4i:
	if direction == MetroidvaniaSystem.L or direction == MetroidvaniaSystem.U:
		coords += FWD[direction]
		direction = _opposite(direction)
	return Vector4i(coords.x, coords.y, coords.z, direction)

func _name_of(border: Vector4i) -> String:
	return "%d,%d,%d:%s" % [border.x, border.y, border.z, DIR_NAMES[border.w]]

## Reads a border written the way [constant LOCKS] writes them, canonicalised. Returns
## a [Vector4i] with a negative [code]w[/code] if the text is not a border name.
func _parse_name(text: String) -> Vector4i:
	const NOT_A_BORDER := Vector4i(0, 0, 0, -1)

	var parts := text.split(":")
	if parts.size() != 2:
		return NOT_A_BORDER

	var direction := DIR_NAMES.find(parts[1].strip_edges().to_upper())
	if direction < 0:
		return NOT_A_BORDER

	var numbers := parts[0].split(",")
	if numbers.size() != 3:
		return NOT_A_BORDER

	var coords := Vector3i.ZERO
	for i in 3:
		var number := numbers[i].strip_edges()
		if not number.is_valid_int():
			return NOT_A_BORDER
		coords[i] = number.to_int()

	return _canonical(coords, direction)

func _opposite(direction: int) -> int:
	return (direction + 2) % 4

#endregion

#region Reading the map and checking the table

## Finds every secret passage and every security latch in the map, once, at startup.
## The map data itself is fixed from then on — only the overrides on top of it ever
## move — so there is nothing to keep up to date afterwards.
func _read_map() -> void:
	for coords in MetSys.map_data.cells:
		var cell: MetroidvaniaSystem.MapData.CellData = MetSys.map_data.cells[coords]
		for direction in 4:
			match cell.borders[direction]:
				SECRET:
					var border := _canonical(coords, direction)
					_secrets[_name_of(border)] = border
				LOCKED:
					var border := _canonical(coords, direction)
					_latches[_name_of(border)] = border

## Works out which lock owns each latch.
func _read_table() -> void:
	# Regions first, so that a latch a lock names border by border goes to that lock even
	# when it lies inside another lock's region.
	for id in _latches:
		var lock := _region_lock_of(_latches[id])
		if not lock.is_empty():
			_lock_of[id] = lock

	for lock: StringName in LOCKS:
		for text: String in LOCKS[lock].get("borders", []):
			var border := _parse_name(text)
			if border.w < 0:
				push_warning("MapBorders: \"%s\" under lock \"%s\" is not a border name. Expected \"x,y,layer:R\", with R D L U for the side of the cell." % [text, lock])
				continue
			_lock_of[_name_of(border)] = lock

## The lock owning the region a border has on both sides, or an empty name if its two
## sides are in different regions or no lock owns theirs.
func _region_lock_of(border: Vector4i) -> StringName:
	var near := Vector3i(border.x, border.y, border.z)
	var region := _region_of(near)
	if region != _region_of(near + FWD[border.w]):
		return &""
	for lock: StringName in LOCKS:
		var wanted: StringName = LOCKS[lock].get("region", &"")
		if not wanted.is_empty() and wanted == region:
			return lock
	return &""

## The region the cell at [param coords] is in, read off its cell groups exactly as the
## music reads it. A cell with no region, or no cell at all, is
## [code]"NONE"[/code].
##
## [MSGroups] is an autoload further down the list than this one and so not in the tree
## yet at startup, which does not matter: it is all lookups and holds no state.
func _region_of(coords: Vector3i) -> StringName:
	return MSGroups.get_region_from_groups(MetSys.get_cell_groups(coords))

## Reports every way the table and the map can disagree, once, at startup. Each of
## these is otherwise invisible until you are standing in front of the door it names,
## still shut.
func _validate_table() -> void:
	if not OS.is_debug_build():
		return

	# Gathered up and reported as one warning per kind of problem. A map still being
	# drawn has whole areas of latches waiting for the lock that will open them, and a
	# warning apiece would bury everything else in the log.
	var missing : PackedStringArray
	var not_a_latch : PackedStringArray
	var contradictory : PackedStringArray

	for lock: StringName in LOCKS:
		for key in LOCKS[lock]:
			if not key in LOCK_KEYS:
				push_warning("MapBorders: lock \"%s\" has a \"%s\", which means nothing here. A lock can have: %s." % [lock, key, ", ".join(LOCK_KEYS)])

		# The one mistake a region cannot report for itself: a misspelt region, or a group
		# renamed in the map editor, owns no latch and so opens nothing, silently.
		var region: StringName = LOCKS[lock].get("region", &"")
		if region.is_empty():
			continue
		var owns_any := _latches.values().any(func(border: Vector4i) -> bool:
			return _region_lock_of(border) == lock)
		if not owns_any:
			push_warning("MapBorders: lock \"%s\" owns the region \"%s\", but no security latch has that region on both sides, so the region opens nothing. Check the region against CellGroupParser.REGION_IDENTIFIERS and the cell groups in the map editor." % [lock, region])

	for id in _lock_of:
		if id in _latches:
			continue
		not_a_latch.append("%s (claimed by \"%s\"%s)" % [id, _lock_of[id],
			", and drawn as a secret passage" if id in _secrets else ""])

	for id in _latches:
		if not id in _lock_of:
			missing.append(id)
		if id in _secrets:
			contradictory.append(id)

	if not not_a_latch.is_empty():
		push_warning("MapBorders: LOCKS names %d border(s) that are not security latches. Check them against the map editor: %s" % [not_a_latch.size(), ", ".join(not_a_latch)])

	if not missing.is_empty():
		push_warning("MapBorders: %d security latch(es) are under no lock, so nothing can ever open them. Name them in LOCKS under the lock that opens them, or give a lock their region: %s" % [missing.size(), ", ".join(missing)])

	if not contradictory.is_empty():
		push_warning("MapBorders: %d border(s) are drawn as a secret passage on one side and a security latch on the other. Pick one: %s" % [contradictory.size(), ", ".join(contradictory)])

#endregion
