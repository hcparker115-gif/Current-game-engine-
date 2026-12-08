@tool
extends RefCounted
## Short, lossless lists of node names for replies an AI agent reads.
## Runs of names that differ only in one number counting up by one, like Crate0, Crate1 ... Crate39,
## are written once as "Crate{0..39}" (and "Props/Crate{0..39}/Mesh"). Everything else is kept as is.

const MIN_RUN := 3

static var _num: RegEx


## `names` in order, with each run of MIN_RUN or more consecutive numbers folded into "prefix{a..b}suffix".
static func compact(names: Array) -> Array:
	var out := []
	var i := 0
	while i < names.size():
		var p := _split(str(names[i]))
		var j := i + 1
		if not p.is_empty():
			while j < names.size():
				var q := _split(str(names[j]))
				if q.is_empty() or q[0] != p[0] or q[2] != p[2] or q[1] != p[1] + (j - i):
					break
				j += 1
		if j - i >= MIN_RUN:
			out.append("%s{%d..%d}%s" % [p[0], p[1], p[1] + j - i - 1, p[2]])
			i = j
		else:
			out.append(names[i])
			i += 1
	return out


## [prefix, number, suffix] around the last number in `s`, or [] when it has none
## (or the number has a leading zero, which would not round-trip).
static func _split(s: String) -> Array:
	if _num == null:
		_num = RegEx.create_from_string("(\\d+)(?!.*\\d)")
	var m := _num.search(s)
	if m == null:
		return []
	var digits := m.get_string(1)
	if digits.length() > 1 and digits.begins_with("0") or digits.length() > 9:
		return []
	return [s.substr(0, m.get_start(1)), int(digits), s.substr(m.get_end(1))]
