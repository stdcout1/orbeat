class_name RaceWire
extends RefCounted
## Protocol v2. Normalize JSON numbers only after checking type, integrality and range.

const MAX_DURATION_MS := 600000
const MAX_SPEED_MPS := 75
const MAX_BYTES := 83886080
const MAX_PACKET := 8192
const MESSAGES := {
	"waiting": [],
	"room": ["id", "host", "code", "offer", "seats"],
	"notice": ["reason"],
	"ticket": ["token", "upload"],
	"matched": ["id", "seats"],
	"pong": ["client_ms", "server_ms"],
	"start": ["start_ms"],
	"pack": ["rows"],
	"result": ["outcome", "rank", "rows"],
	"error": ["reason"],
}
const MAP_IDS := ["full.easy", "full.normal", "full.hard", "full.expert"]

static var name_pattern := RegEx.create_from_string(r"^[A-Za-z0-9_-]{1,16}\z")
static var code_pattern := RegEx.create_from_string(r"^[A-HJ-NP-Z2-9]{6}\z")
static var sha_pattern := RegEx.create_from_string(r"^[0-9a-f]{64}\z")
static var controls := RegEx.create_from_string(r"[\p{Cc}\p{Cf}\p{Zl}\p{Zp}]")
static var _strings := RegEx.create_from_string(
	r'"(?:[^"\\\x00-\x1f]++|\\(?:["\\/bfnrt]|u(?!0000)[0-9A-Fa-f]{4}))*+"'
)
static var _invalid := RegEx.create_from_string(r'[".+]|\d[eE]|(?<!\d)0\d|,\s*[}\]]')


static func decode(packet: PackedByteArray, limit := MAX_PACKET) -> Variant:
	if packet.size() > limit:
		return null
	var text := packet.get_string_from_utf8()
	# JSON.parse accepts trailing commas, silently replaces duplicate keys and
	# erases the difference between 1, 1.0 and 1e0. Check outside strings first.
	var tokens := _strings.sub(text, "_", true)
	var json := JSON.new()
	if text.to_utf8_buffer() != packet or _invalid.search(tokens) or json.parse(text) != OK:
		return null
	if not json.data is Dictionary:
		return null
	var fields: int = json.data.size()
	for value: Variant in json.data.values():
		if value is Dictionary:
			fields += value.size()
		elif value is Array:
			for row: Variant in value:
				if row is Dictionary:
					fields += row.size()
	return json.data if tokens.count(":") == fields else null


static func integer(value: Variant, low := 0, high := 9007199254740991) -> bool:
	return (
		(value is int or value is float)
		and value >= low
		and value <= high
		and floorf(value) == value
	)


static func sha(value: Variant) -> bool:
	return value is String and sha_pattern.search(value) != null


static func plain(value: Variant) -> bool:
	return value is String and not value.strip_edges().is_empty() and not controls.search(value)


static func envelope(message: Variant) -> bool:
	return (
		message is Dictionary
		and integer(message.get("v"), 2, 2)
		and message.get("type") is String
		and MESSAGES.has(message.type)
		and message.size() == MESSAGES[message.type].size() + 2
		and message.has_all(MESSAGES[message.type])
	)


static func offer(info: Variant) -> bool:
	if not (
		info is Dictionary
		and info.size() == 7
		and plain(info.get("title"))
		and info.title.length() <= 160
		and info.get("map_id") in MAP_IDS
		and sha(info.get("digest"))
		and sha(info.get("key"))
		and info.key == LibraryShare.course_key(info.digest, info.map_id)
		and integer(info.get("duration_ms"), 1, MAX_DURATION_MS)
		and integer(info.get("size"), 0, MAX_BYTES)
		and info.get("sha256") is String
		and (info.sha256.is_empty() if info.size == 0 else sha(info.sha256))
	):
		return false
	info.size = int(info.size)
	info.duration_ms = int(info.duration_ms)
	return true


static func roster(seats: Variant, previous: Dictionary, shareable: bool) -> Dictionary:
	var by_id := {}
	var hues := {}
	if not seats is Array or seats.size() > 16:
		return {}
	for seat: Variant in seats:
		if not (
			seat is Dictionary
			and integer(seat.get("id"), 0, 15)
			and not by_id.has(int(seat.id))
			and seat.get("name") is String
			and name_pattern.search(seat.name)
			and integer(seat.get("hue"), 0, 359)
			and not hues.has(int(seat.hue))
			and seat.get("loaded") is bool
			and seat.get("asking") is bool
			and seat.size() == (6 if seat.asking else 5)
			and (
				not seat.asking
				or (
					shareable
					and seat.id != 0
					and not seat.loaded
					and integer(seat.get("request_id"), 1)
				)
			)
		):
			return {}
		seat.id = int(seat.id)
		seat.hue = int(seat.hue)
		if seat.asking:
			seat.request_id = int(seat.request_id)
		if previous.has(seat.id):
			var old: Dictionary = previous[seat.id]
			if old.name != seat.name or old.hue != seat.hue or (old.loaded and not seat.loaded):
				return {}
		by_id[seat.id] = seat
		hues[seat.hue] = true
	return by_id


static func standings(
	rows: Variant, seats: Dictionary, duration_ms: int, previous: Dictionary
) -> Dictionary:
	var by_id := {}
	if not rows is Array or rows.size() != seats.size():
		return {}
	for row: Variant in rows:
		if not (
			row is Dictionary
			and row.size() == 6
			and integer(row.get("id"), 0, 15)
			and seats.has(int(row.id))
			and not by_id.has(int(row.id))
			and integer(row.get("song_ms"), 0, duration_ms)
			and integer(row.get("mm"), 0, MAX_SPEED_MPS * (int(row.song_ms) + 1))
			and integer(row.get("x"), -4500, 4500)
			and integer(row.get("y"), -2000, 2000)
			and row.get("dnf") is bool
		):
			return {}
		for key in ["id", "song_ms", "mm", "x", "y"]:
			row[key] = int(row[key])
		if previous.has(row.id):
			var old: Dictionary = previous[row.id]
			if row.song_ms < old.song_ms or row.mm < old.mm or (old.dnf and not row.dnf):
				return {}
		by_id[row.id] = row
	return by_id


static func result(message: Dictionary, rows: Dictionary, id: int, duration_ms: int) -> bool:
	if not integer(message.rank, 1, rows.size()) or not message.outcome is String:
		return false
	if message.outcome == "forfeit_loss":
		return rows[id].dnf
	var ahead := 0
	var tied := 0
	var active := 0
	for row: Dictionary in rows.values():
		if row.dnf:
			continue
		active += 1
		if row.mm > rows[id].mm:
			ahead += 1
		elif row.mm == rows[id].mm:
			tied += 1
		if message.outcome != "forfeit_win" and row.song_ms != duration_ms:
			return false
	if rows[id].dnf or message.rank != ahead + 1:
		return false
	if active == 1:
		return message.outcome == "forfeit_win"
	if ahead > 0:
		return message.outcome == "loss"
	return message.outcome == ("draw" if tied > 1 else "win")
