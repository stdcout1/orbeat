extends SceneTree

const DURATION := 1200
const MAP := "full.normal"

var _link := RaceLink.new()
var _url: String
var _name: String
var _race := 0
var _start := -1
var _updates := 0
var _id := -1
var _course: String


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	_url = args[0]
	_name = args[1]
	root.add_child(_link)
	_link.failed.connect(_fail)
	_link.room.connect(_room)
	_link.matched.connect(_matched)
	_link.starting.connect(_starting)
	_link.pack.connect(_pack)
	_link.result.connect(_result)
	if _name == "Bob":
		_link.received.connect(_received)
		_link.join_private(_url, _name, args[2].to_lower(), 100)
		return
	var digest := "a".repeat(64)
	var archive := _payload()
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	hash.update(archive)
	var offer := {
		"key": LibraryShare.course_key(digest, MAP),
		"digest": digest,
		"title": "Headless flight",
		"duration_ms": DURATION,
		"map_id": MAP,
		"sha256": hash.finish().hex_encode(),
		"size": archive.size()
	}
	_link.open_private(_url, _name, offer, archive, 100)


func _payload() -> PackedByteArray:
	var bytes := PackedByteArray()
	bytes.resize(RaceTransfer.WINDOW_BYTES + 19)
	for pos in range(0, bytes.size(), RaceTransfer.CHUNK):
		bytes.encode_u32(pos, pos)
	bytes[-1] = 255
	return bytes


func _received(bytes: PackedByteArray) -> void:
	if bytes != _payload():
		_fail("File mismatch")
		return
	print("Bob verified full window and tail")
	_link.loaded(_course, DURATION)


func _room(data: Dictionary) -> void:
	if _id < 0:
		_id = data.id
		if _id == 0:
			print("CODE ", data.code)
		if _id == 0 or data.offer.size == 0:
			_link.loaded(data.offer.key, data.offer.duration_ms)
		else:
			_course = data.offer.key
			_link.request_file()
	if _id == 0 and data.seats.size() == 2:
		for seat: Dictionary in data.seats:
			if seat.asking:
				_link.approve(seat.id)
		if data.seats.all(func(s: Dictionary) -> bool: return s.loaded):
			_link.lock_room()


func _matched(id: int, seats: Array) -> void:
	_id = id
	if seats.size() != 2 or seats[0].hue == seats[1].hue:
		_fail("Invalid start grid")


func _starting(lead_ms: int) -> void:
	if lead_ms < 100:
		_fail("Bad start")
	_start = Time.get_ticks_msec() + lead_ms
	_updates = 0


func _process(_delta: float) -> bool:
	if _start < 0:
		return false
	var song := Time.get_ticks_msec() - _start
	if _race == 2 and _name == "Bob" and song >= 400:
		_link.cancel()
		print("Bob dropped")
		quit()
		return false
	var speed := 75 if _name == "Alice" or _race == 1 else 20
	_link.report(song, speed * song / 1000.0, Vector2(1, -1))
	if song >= DURATION:
		_link.finish(speed * DURATION / 1000.0)
		_start = -1
	return false


func _pack(rows: Array) -> void:
	for row: Dictionary in rows:
		if row.id != _id and row.mm > 0 and row.x == 1000 and row.y == -1000:
			_updates += 1


func _result(outcome: String, rank: int, rows: Array) -> void:
	print(_name, " ", outcome, " rank=", rank, " updates=", _updates)
	if _race == 2:
		if _name == "Alice" and outcome == "forfeit_win":
			quit()
		else:
			_fail("Bad forfeit")
		return
	var expected := "win" if _name == "Alice" else "loss"
	if _race == 1:
		expected = "draw"
	if outcome != expected or rank != (2 if expected == "loss" else 1) or _updates < 2:
		_fail("Bad result or missing updates")
		return
	for row: Dictionary in rows:
		var leader: bool = row.id == _id if expected == "win" else row.id != _id
		if row.mm != (90000 if leader or expected == "draw" else 24000):
			_fail("Wrong distance")
			return
	_race += 1
	_link.queue_public(_url, _name, "b".repeat(64), DURATION, 100)


func _fail(reason: String) -> void:
	printerr(_name, " failed: ", reason)
	quit(1)
