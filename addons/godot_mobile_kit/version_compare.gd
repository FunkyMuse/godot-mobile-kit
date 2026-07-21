class_name MobileKitVersion
extends RefCounted

## Pure dotted-version comparison — no engine state, no nodes, so it can be
## unit-tested headless. Ported from k-kmp's IosUpdateManager.isNewerVersion.


## True when [param candidate] is a strictly newer release than [param current].
##
## Shorter versions are zero-padded, so "1.2" and "1.2.0" compare equal. If
## either side contains a non-numeric part the whole comparison degrades to an
## inequality check, which errs toward offering the update rather than hiding it.
static func is_newer(current: String, candidate: String) -> bool:
	var cur := _parts(current)
	var cand := _parts(candidate)

	if cur.is_empty() or cand.is_empty():
		return candidate.strip_edges() != current.strip_edges()

	var length: int = maxi(cur.size(), cand.size())
	for i in length:
		var a: int = cur[i] if i < cur.size() else 0
		var b: int = cand[i] if i < cand.size() else 0
		if b > a:
			return true
		if b < a:
			return false

	return false


## Splits "1.2.3" into [1, 2, 3]; empty when any part is not a plain integer.
static func _parts(version: String) -> Array[int]:
	var out: Array[int] = []
	var trimmed := version.strip_edges()
	if trimmed.is_empty():
		return out

	for chunk in trimmed.split(".", false):
		var part := chunk.strip_edges()
		if not part.is_valid_int():
			return [] as Array[int]
		out.append(part.to_int())

	return out
