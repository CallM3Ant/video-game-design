@tool
extends RefCounted
## Host-side live text document (one per file somebody has open in an editor). It orders edits and
## transforms late ones against everything that happened since the revision the sender had seen.

const OT := preload("res://addons/godot_collab/core/ot.gd")
const MAX_HISTORY := 4000

var path := ""
var epoch := ""
var text := ""
var rev := 0
## history[i] = [op, by_uid, cseq, cid] moved the document from revision (history_base + i).
var history: Array = []
var history_base := 0
var watchers := {}       # peer id -> true
var owner_pid := 0
var owner_uid := ""
var control_queue: Array[int] = []
var comments := {}       # comment id -> wire dictionary
var last_cseq := {}      # "uid|cid" -> highest cseq applied (drops duplicates after reconnects)
var missing := false     # created for a file the host does not have yet


func _init(p_path: String = "", p_text: String = "") -> void:
	path = p_path
	text = p_text.replace("\r\n", "\n")
	epoch = "%x%x" % [randi(), Time.get_ticks_usec()]


## Returns the op transformed into current-document terms, or null if it cannot be applied.
func receive(client_rev: int, op: RefCounted, by_uid: String, cseq: int, cid: String = "") -> RefCounted:
	if client_rev < history_base or client_rev > rev:
		return null
	for i in range(client_rev - history_base, history.size()):
		var pair: Array = OT.transform(op, history[i][0])
		if pair.is_empty():
			return null
		op = pair[0]
	var next_text: Variant = op.apply(text)
	if next_text == null:
		return null
	text = next_text
	history.append([op, by_uid, cseq, cid])
	rev += 1
	missing = false
	last_cseq[by_uid + "|" + cid] = cseq
	if history.size() > MAX_HISTORY:
		history.pop_front()
		history_base += 1
	return op


func transform_comments(op: RefCounted, old_text: String) -> void:
	for cid in comments:
		var comment: Dictionary = comments[cid]
		var offset := _line_column_to_offset(
			old_text,
			int(comment.get("line", 0)),
			int(comment.get("column", 0))
		)
		var position := _offset_to_line_column(text, op.transform_index(offset, true))
		comment["line"] = position.x
		comment["column"] = position.y


func _line_column_to_offset(source: String, line: int, column: int) -> int:
	var offset := 0
	for _i in range(maxi(0, line)):
		var newline := source.find("\n", offset)
		if newline < 0:
			return source.length()
		offset = newline + 1
	var line_end := source.find("\n", offset)
	if line_end < 0:
		line_end = source.length()
	return mini(offset + maxi(0, column), line_end)


func _offset_to_line_column(source: String, offset: int) -> Vector2i:
	offset = clampi(offset, 0, source.length())
	var line := source.count("\n", 0, offset) if offset > 0 else 0
	var line_start := source.rfind("\n", offset - 1) + 1 if offset > 0 else 0
	return Vector2i(line, offset - line_start)


func is_duplicate(by_uid: String, cseq: int, cid: String = "") -> bool:
	return cseq <= int(last_cseq.get(by_uid + "|" + cid, 0))


## Operations since `from_rev` as wire data, or null if that history has been dropped.
func ops_since(from_rev: int) -> Variant:
	if from_rev < history_base or from_rev > rev:
		return null
	var out := []
	for i in range(from_rev - history_base, history.size()):
		var h: Array = history[i]
		out.append([h[0].to_array(), h[1], h[2], h[3]])
	return out
