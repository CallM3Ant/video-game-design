@tool
extends RefCounted
## Live script co-editing: everybody types in the same file at once (operational transformation, as
## in Google Docs). Works for scripts open in Godot's script editor and for the add-on's own C++
## editor tab (anything that exposes a CodeEdit).
##
## Each open tab becomes an STracker with an OT client. Typing is turned into small operations as
## you type - nothing waits for a save. Teammates' operations are applied to the buffer without
## moving your caret. If the link drops while you keep typing, the buffer is merged three ways
## (last agreed text / your buffer / the host's text) when it returns.

const Log := preload("res://addons/godot_collab/core/log.gd")
const Util := preload("res://addons/godot_collab/core/util.gd")
const OT := preload("res://addons/godot_collab/core/ot.gd")
const OTClient := preload("res://addons/godot_collab/core/ot_client.gd")
const Diff3 := preload("res://addons/godot_collab/core/diff3.gd")

signal text_applied(path: String)
signal control_changed(path: String, owner_name: String, can_edit: bool, queue_position: int)
signal comment_added(path: String, author: String, text: String)
signal activity(text: String)

const MAX_LIVE_CHARS := 600000
const MAX_COMMENT_CHARS := 2000
const DISK_WRITE_DELAY_MS := 800
const EDITOR_MISSING_GRACE_MS := 2000
const USER_INPUT_INTENT_TIMEOUT_MS := 300
const CURSOR_SEND_MS := 120
const CURSOR_EXPIRE_MS := 5000


class CursorOverlay:
	extends Control
	signal comment_remove_requested(comment_id: String)
	signal comment_move_requested(comment_id: String, offset: Vector2)
	var code: CodeEdit
	var entries: Array = []
	var comments: Array = []
	var comment_offsets: Dictionary = {}
	var local_pid := 0
	var dragging_comment := ""
	var drag_start := Vector2.ZERO
	var drag_origin := Vector2.ZERO
	var last_code_scroll_vertical := -1.0
	var last_code_scroll_horizontal := -1
	var last_code_size := Vector2(-1, -1)

	func _ready() -> void:
		set_process(true)

	func _process(_delta: float) -> void:
		if not is_instance_valid(code):
			return
		var scroll_vertical := float(code.scroll_vertical)
		var scroll_horizontal := int(code.scroll_horizontal)
		if scroll_vertical == last_code_scroll_vertical and scroll_horizontal == last_code_scroll_horizontal and code.size == last_code_size:
			return
		last_code_scroll_vertical = scroll_vertical
		last_code_scroll_horizontal = scroll_horizontal
		last_code_size = code.size
		queue_redraw()

	func _draw() -> void:
		if not is_instance_valid(code):
			return
		var font := get_theme_default_font()
		var font_size := get_theme_default_font_size()
		for entry in entries:
			var color: Color = entry.get("color", Color.CYAN)
			var selection: Array = entry.get("selection", [])
			if selection.size() == 4:
				var from_line := clampi(int(selection[0]), 0, code.get_line_count() - 1)
				var from_col := clampi(int(selection[1]), 0, code.get_line(from_line).length())
				var to_line := clampi(int(selection[2]), 0, code.get_line_count() - 1)
				var to_col := clampi(int(selection[3]), 0, code.get_line(to_line).length())
				if from_line > to_line or from_line == to_line and from_col > to_col:
					var swap_line := from_line
					var swap_col := from_col
					from_line = to_line
					from_col = to_col
					to_line = swap_line
					to_col = swap_col
				var tint := color
				tint.a = 0.22
				for line in range(from_line, to_line + 1):
					var left_col := from_col if line == from_line else 0
					var right_col := to_col if line == to_line else code.get_line(line).length()
					var left := code.get_rect_at_line_column(line, left_col)
					var right := code.get_rect_at_line_column(line, right_col)
					if left.position.x < 0 or left.position.y < 0:
						continue
					var width := maxf(3.0, float(right.position.x - left.position.x))
					draw_rect(Rect2(left.position, Vector2(width, maxf(2.0, left.size.y))), tint)
			var line := clampi(int(entry.get("line", 0)), 0, code.get_line_count() - 1)
			var column := clampi(int(entry.get("column", 0)), 0, code.get_line(line).length())
			var caret_rect := code.get_rect_at_line_column(line, column)
			if caret_rect.position.x < 0 or caret_rect.position.y < 0:
				continue
			var caret := Vector2(caret_rect.position)
			var height := maxf(12.0, float(caret_rect.size.y))
			draw_line(caret, caret + Vector2(0, height), color, 2.0, true)
			var label := String(entry.get("name", "Teammate"))
			var label_width := maxf(48.0, font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x + 12.0)
			var label_pos := caret + Vector2(2, -18)
			if label_pos.y < 0:
				label_pos.y = caret.y + height
			draw_rect(Rect2(label_pos, Vector2(label_width, 18)), color)
			draw_string(font, label_pos + Vector2(6, 13), label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color.WHITE)
		var comment_boxes := _layout_comment_boxes()
		for comment in comments:
			var box: Rect2 = comment_boxes.get(String(comment.get("id", "")), Rect2())
			if box.size == Vector2.ZERO:
				continue
			draw_rect(box, Color(0.04, 0.05, 0.07, 0.94))
			draw_rect(box, Color.html(String(comment.get("color", "66ccff"))), false, 2.0)
			var lines: PackedStringArray = _comment_lines(comment, box.size.x - 14.0)
			var line_height := maxf(font.get_height(font_size), float(font_size + 2))
			for i in lines.size():
				draw_string(
					font,
					box.position + Vector2(7, 6 + line_height * (i + 1)),
					lines[i],
					HORIZONTAL_ALIGNMENT_LEFT,
					-1,
					font_size,
					Color.WHITE
				)

	func _comment_box(comment: Dictionary) -> Rect2:
		if not is_instance_valid(code):
			return Rect2()
		return _layout_comment_boxes().get(String(comment.get("id", "")), Rect2())

	func _comment_box_size(comment: Dictionary) -> Vector2:
		var font := get_theme_default_font()
		var font_size := get_theme_default_font_size()
		var width := clampf(size.x - 16.0, 120.0, 360.0)
		var lines := _comment_lines(comment, width - 14.0)
		var line_height := maxf(font.get_height(font_size), float(font_size + 2))
		return Vector2(width, line_height * lines.size() + 12.0)

	func _comment_lines(comment: Dictionary, max_width: float) -> PackedStringArray:
		var font := get_theme_default_font()
		var font_size := get_theme_default_font_size()
		var text := "%s: %s" % [
			String(comment.get("name", "Teammate")),
			String(comment.get("text", "")),
		]
		var lines := PackedStringArray()
		for paragraph in text.split("\n", true):
			var line := ""
			for word in paragraph.split(" ", false):
				var candidate := word if line.is_empty() else line + " " + word
				if font.get_string_size(candidate, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x <= max_width:
					line = candidate
					continue
				if not line.is_empty():
					lines.append(line)
					line = ""
				var piece := ""
				for i in word.length():
					var character := word.substr(i, 1)
					if not piece.is_empty() and font.get_string_size(piece + character, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > max_width:
						lines.append(piece)
						piece = character
					else:
						piece += character
				line = piece
			lines.append(line)
		return lines

	func _layout_comment_boxes() -> Dictionary:
		var ordered := comments.duplicate()
		ordered.sort_custom(_comment_precedes)
		var boxes := {}
		for comment in ordered:
			if not _comment_anchor_visible(comment):
				continue
			var cid := String(comment.get("id", ""))
			var automatic: bool = not comment_offsets.has(cid) and not comment.has("offset")
			var offset: Vector2 = comment_offsets.get(cid, comment.get("offset", Vector2.ZERO))
			var origin := _comment_origin(comment)
			var box := Rect2(origin + offset, _comment_box_size(comment))
			if automatic:
				for previous in boxes.values():
					var previous_box: Rect2 = previous
					if box.grow(3.0).intersects(previous_box.grow(3.0)):
						box.position.y = previous_box.end.y + 4.0
						offset = box.position - origin
			boxes[cid] = box
		return boxes

	func _comment_precedes(a: Dictionary, b: Dictionary) -> bool:
		var line_a := int(a.get("line", 0))
		var line_b := int(b.get("line", 0))
		if line_a != line_b:
			return line_a < line_b
		var stamp_a := int(a.get("stamp", 0))
		var stamp_b := int(b.get("stamp", 0))
		if stamp_a != stamp_b:
			return stamp_a < stamp_b
		return String(a.get("id", "")) < String(b.get("id", ""))

	func _comment_origin(comment: Dictionary) -> Vector2:
		if not is_instance_valid(code):
			return Vector2(-1, -1)
		var line := clampi(int(comment.get("line", 0)), 0, code.get_line_count() - 1)
		var column := clampi(int(comment.get("column", 0)), 0, code.get_line(line).length())
		var anchor_rect := code.get_rect_at_line_column(line, column)
		var origin := Vector2(anchor_rect.position) + Vector2(8, -22)
		if origin.y < 0:
			origin.y = anchor_rect.position.y + anchor_rect.size.y + 2
		return origin

	func _comment_anchor_visible(comment: Dictionary) -> bool:
		if not is_instance_valid(code):
			return false
		var line := clampi(int(comment.get("line", 0)), 0, code.get_line_count() - 1)
		var column := clampi(int(comment.get("column", 0)), 0, code.get_line(line).length())
		var anchor := code.get_rect_at_line_column(line, column)
		return (
			anchor.size.y > 0
			and anchor.position.x >= 0
			and anchor.position.x < code.size.x
			and anchor.position.y >= 0
			and anchor.position.y < code.size.y
		)

	func _comment_at(position: Vector2) -> Dictionary:
		var boxes := _layout_comment_boxes()
		for i in range(comments.size() - 1, -1, -1):
			var comment: Dictionary = comments[i]
			var box: Rect2 = boxes.get(String(comment.get("id", "")), Rect2())
			if box.has_point(position):
				return comment
		return {}

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			var button := event as InputEventMouseButton
			if button.button_index == MOUSE_BUTTON_RIGHT and button.pressed:
				var comment := _comment_at(button.position)
				if not comment.is_empty() and int(comment.get("pid", 0)) == local_pid:
					comment_remove_requested.emit(String(comment.get("id", "")))
					accept_event()
				return
			if button.button_index == MOUSE_BUTTON_LEFT:
				if button.pressed:
					var comment := _comment_at(button.position)
					if not comment.is_empty():
						dragging_comment = String(comment.get("id", ""))
						drag_start = button.position
						drag_origin = _comment_box(comment).position - _comment_origin(comment)
						accept_event()
				elif not dragging_comment.is_empty():
					for comment in comments:
						if String(comment.get("id", "")) == dragging_comment:
							comment_move_requested.emit(
								dragging_comment,
								comment_offsets.get(dragging_comment, drag_origin)
							)
							break
					dragging_comment = ""
					accept_event()
		elif event is InputEventMouseMotion and not dragging_comment.is_empty():
			var motion := event as InputEventMouseMotion
			for comment in comments:
				if String(comment.get("id", "")) == dragging_comment:
					var origin := _comment_origin(comment)
					var moved_position := origin + drag_origin + motion.position - drag_start
					comment_offsets[dragging_comment] = moved_position - origin
					queue_redraw()
					break
			accept_event()


class STracker:
	extends RefCounted
	var path := ""
	var code: CodeEdit = null
	var client = null
	var known := ""
	var ready := false
	var synced_once := false
	var external := false
	var seen_version := -1
	var cb_text: Callable
	var cb_gui_input: Callable
	var user_input_pending := false
	var user_input_ms := 0
	var user_edit_since_sync := false
	var can_edit := true
	var owner_pid := 0
	var owner_uid := ""
	var owner_name := ""
	var control_requested := false
	var suppress_local_changes := false
	var pending_send_causes := PackedStringArray()
	var opened_ms := 0
	var missing_since_ms := 0
	var overlay: CursorOverlay


var session
var env
var trackers: Dictionary = {}
var _last_scan := 0
var _disk_writes: Dictionary = {}
var _ops_sent := 0
var _ops_received := 0
var _remote_cursors: Dictionary = {} # path -> peer id -> cursor data
var _script_comments: Dictionary = {} # path -> comment id -> comment data
var _active_cursor_path := ""
var _last_cursor_sent := 0
var _last_cursor_payload := ""
## Paths nobody should live-edit through this module (the add-on's own sources, caches).
var blocked_prefixes: Array = ["res://addons/godot_collab/", "res://.godot/"]


func setup(p_session, p_env) -> void:
	session = p_session
	env = p_env
	if session.docs.has_signal("text_doc_changed"):
		session.docs.text_doc_changed.connect(_on_host_doc_changed)


func teardown() -> void:
	for path in trackers.keys():
		_drop(path, false)
	if session != null and session.docs != null and session.docs.text_doc_changed.is_connected(_on_host_doc_changed):
		session.docs.text_doc_changed.disconnect(_on_host_doc_changed)
	_remote_cursors.clear()


func _online() -> bool:
	return session != null and session.joined_ok and session.is_online()


func is_live(path: String) -> bool:
	return trackers.has(path)


func is_open(path: String) -> bool:
	if trackers.has(path):
		return true
	if env != null and env.has_method("is_script_open") and env.call("is_script_open", path):
		return true
	for e in env.script_editors():
		if e.path == path:
			return true
	return false


func status_text() -> String:
	var live := 0
	for p in trackers:
		if trackers[p].ready:
			live += 1
	return "%d script(s) open, %d live" % [trackers.size(), live]


# --- session lifecycle -----------------------------------------------------------------------------------

func session_started() -> void:
	_scan_editors(true)
	for path in trackers:
		var tr: STracker = trackers[path]
		if _online() and not tr.ready and tr.opened_ms == 0:
			_send_open(tr, "session-start")


func session_lost() -> void:
	for path in trackers:
		var tr: STracker = trackers[path]
		tr.ready = false
		_set_edit_access(tr, false)
	if not trackers.is_empty():
		Log.info("text", "Link lost: %d open script(s) keep working locally and will be merged on reconnect" % trackers.size())


func session_resumed() -> void:
	for path in trackers:
		var tr: STracker = trackers[path]
		_flush_pending_local(tr)
		_send_open(tr, "session-resume")


## Drops session-owned tabs cleanly before switching to a different collaboration session.
## Keep external CodeEdits (the add-on's C++ tabs) attached.
func reset_session_trackers() -> void:
	for path in trackers.keys():
		var tr: STracker = trackers[path]
		if not tr.external:
			_drop(String(path), false)


func request_control(path: String) -> bool:
	var tr: STracker = trackers.get(path)
	if tr == null or not _online():
		return false
	tr.control_requested = true
	var sent: bool = session.send({"t": "tx_claim", "path": path})
	if not sent:
		tr.control_requested = false
	return sent


func release_control(path: String) -> bool:
	var tr: STracker = trackers.get(path)
	if tr == null or not tr.can_edit or not _online():
		return false
	tr.control_requested = false
	var sent: bool = session.send({"t": "tx_release", "path": path})
	if sent:
		activity.emit("Control release requested for %s" % path.get_file())
		Log.info("text", "%s: release requested after save" % path)
	return sent


func add_comment(path: String, text: String) -> bool:
	var tr: STracker = trackers.get(path)
	var cleaned := text.strip_edges().left(MAX_COMMENT_CHARS)
	if tr == null or not is_instance_valid(tr.code) or cleaned.is_empty() or not _online():
		return false
	var cid := Util.random_hex(6)
	var sent: bool = session.send({
		"t": "tx_comment", "path": path, "id": cid, "text": cleaned,
		"line": tr.code.get_caret_line(), "column": tr.code.get_caret_column(),
	})
	if sent:
		activity.emit("Comment sent on %s" % path.get_file())
	return sent


func _set_edit_access(tr: STracker, can_edit: bool) -> void:
	tr.can_edit = can_edit
	if is_instance_valid(tr.code):
		tr.code.editable = can_edit


func _send_open(tr: STracker, reason: String = "open") -> void:
	var msg := {"t": "tx_open", "path": tr.path}
	if tr.client != null and not tr.client.epoch.is_empty() and tr.synced_once:
		msg["epoch"] = tr.client.epoch
		msg["rev"] = tr.client.rev
	if session.is_host and is_instance_valid(tr.code):
		# The host's own buffer (maybe unsaved) is what a new document starts from.
		msg["text"] = Util.norm_text(tr.code.text)
	tr.ready = false
	tr.opened_ms = Util.now_ms()
	print("[Collab TX][scripts] tx_open path=%s reason=%s host=%s resume=%s rev=%s text_chars=%d" % [
		tr.path,
		reason,
		str(session.is_host),
		str(msg.has("epoch")),
		str(msg.get("rev", "?")),
		String(msg.get("text", "")).length(),
	])
	var sent: bool = session.send(msg)
	print("[Collab TX][scripts] tx_open-result path=%s accepted=%s" % [tr.path, str(sent)])


# --- editors <-> trackers ---------------------------------------------------------------------------------------

func _syncable(path: String) -> bool:
	if not path.begins_with("res://"):
		return false
	for pre in blocked_prefixes:
		if path.begins_with(pre):
			return false
	return Util.is_safe_res_path(path)


## Starts/stops live documents to match the open script tabs.
func _scan_editors(force: bool = false) -> void:
	var now := Util.now_ms()
	if not force and now - _last_scan < 500:
		return
	_last_scan = now
	var live := {}
	for e in env.script_editors():
		if _syncable(e.path):
			live[e.path] = e.code
	for path in trackers.keys():
		var tr: STracker = trackers[path]
		if tr.external:
			continue
		if not is_instance_valid(tr.code):
			_drop(path, true)
		elif not live.has(path) or tr.code != live[path]:
			if tr.missing_since_ms == 0:
				tr.missing_since_ms = now
				print("[Collab DBG][scripts] tracker-mismatch path=%s old_code=%s new_code=%s visible=%s grace_ms=%d" % [
					path,
					str(tr.code.get_instance_id()) if is_instance_valid(tr.code) else "invalid",
					str(live[path].get_instance_id()) if live.has(path) and is_instance_valid(live[path]) else "none",
					str(live.has(path)),
					EDITOR_MISSING_GRACE_MS,
				])
			elif now - tr.missing_since_ms >= EDITOR_MISSING_GRACE_MS:
				_drop(path, true)
		else:
			tr.missing_since_ms = 0
	if not _online():
		return
	for path in live:
		if not trackers.has(path):
			_start(path, live[path], false)


## Lets another component (the C++ editor) put its own CodeEdit under live sync.
func attach(path: String, code: CodeEdit) -> void:
	if trackers.has(path):
		if trackers[path].code == code:
			return
		_drop(path, true)
	if _syncable(path):
		_start(path, code, true)


func detach(path: String) -> void:
	if trackers.has(path):
		_drop(path, true)


func _start(path: String, code: CodeEdit, external: bool) -> void:
	# The editor can report the same script editor through both its tab scan and
	# an external attach path. Keep tracking idempotent so one CodeEdit gets only
	# one live text callback and overlay.
	if trackers.has(path):
		var existing: STracker = trackers[path]
		if existing.code == code and is_instance_valid(code):
			return
		_drop(path, true)
	if code.text.length() > MAX_LIVE_CHARS:
		Log.warn("text", "%s is too large for live editing (%d chars); it syncs on save instead" % [path, code.text.length()])
		return
	var tr := STracker.new()
	tr.path = path
	tr.code = code
	tr.external = external
	tr.known = Util.norm_text(code.text)
	tr.client = OTClient.new()
	var me := tr
	tr.client.send_op.connect(func(rev: int, op: RefCounted, cseq: int):
		_ops_sent += 1
		var causes := ", ".join(me.pending_send_causes)
		me.pending_send_causes.clear()
		if causes.is_empty():
			causes = "ack-or-resend"
		var encoded: Array = op.to_array()
		print("[Collab TX][scripts] tx_op path=%s source=%s rev=%d cseq=%d cid=%s op={%s}" % [
			me.path, causes, rev, cseq, me.client.cid, _op_shape(encoded),
		])
		var sent: bool = session.send({"t": "tx_op", "path": me.path, "rev": rev, "op": encoded, "cseq": cseq, "cid": me.client.cid, "epoch": me.client.epoch})
		print("[Collab TX][scripts] tx_op-result path=%s cseq=%d cid=%s accepted=%s" % [
			me.path, cseq, me.client.cid, str(sent),
		])
		if not sent:
			Log.warn("text", "%s: live edit send is pending until the connection resumes" % me.path))
	tr.cb_text = _on_text_changed.bind(tr)
	if not code.text_changed.is_connected(tr.cb_text):
		code.text_changed.connect(tr.cb_text)
	tr.cb_gui_input = _on_gui_input.bind(tr)
	if not code.gui_input.is_connected(tr.cb_gui_input):
		code.gui_input.connect(tr.cb_gui_input)
	tr.overlay = CursorOverlay.new()
	tr.overlay.code = code
	tr.overlay.local_pid = int(session.my_pid)
	tr.overlay.mouse_filter = Control.MOUSE_FILTER_PASS
	tr.overlay.focus_mode = Control.FOCUS_NONE
	tr.overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	tr.overlay.comment_remove_requested.connect(_on_overlay_remove_comment.bind(path))
	tr.overlay.comment_move_requested.connect(_on_overlay_move_comment.bind(path))
	code.add_child(tr.overlay)
	trackers[path] = tr
	Log.info("text", "Live editing %s" % path)
	print("[Collab DBG][scripts] tracker-start path=%s code=%s external=%s local_chars=%d cid=%s" % [
		path, str(code.get_instance_id()), str(external), tr.known.length(), tr.client.cid,
	])
	if _online():
		_send_open(tr, "tracker-start")


func _drop(path: String, notify: bool) -> void:
	var tr: STracker = trackers.get(path)
	trackers.erase(path)
	if tr == null:
		return
	print("[Collab DBG][scripts] tracker-stop path=%s code=%s notify=%s ready=%s cid=%s" % [
		path,
		str(tr.code.get_instance_id()) if is_instance_valid(tr.code) else "invalid",
		str(notify),
		str(tr.ready),
		String(tr.client.cid) if tr.client != null else "none",
	])
	if is_instance_valid(tr.code) and tr.code.text_changed.is_connected(tr.cb_text):
		tr.code.text_changed.disconnect(tr.cb_text)
	if is_instance_valid(tr.code) and tr.code.gui_input.is_connected(tr.cb_gui_input):
		tr.code.gui_input.disconnect(tr.cb_gui_input)
	if is_instance_valid(tr.overlay):
		tr.overlay.queue_free()
	if _active_cursor_path == path:
		_active_cursor_path = ""
	_remote_cursors.erase(path)
	_script_comments.erase(path)
	if notify and _online():
		var sent: bool = session.send({"t": "tx_close", "path": path})
		print("[Collab TX][scripts] tx_close path=%s accepted=%s" % [path, str(sent)])
	Log.info("text", "Stopped live editing %s" % path)


# --- local edits ----------------------------------------------------------------------------------------------------

func _on_text_changed(tr: STracker) -> void:
	if tr.suppress_local_changes:
		return
	if tr.user_input_pending:
		tr.user_edit_since_sync = true
		tr.user_input_pending = false
		tr.user_input_ms = 0
	_flush_local(tr)


func _on_gui_input(event: InputEvent, tr: STracker) -> void:
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		var key := event as InputEventKey
		if key.keycode == KEY_S and (key.ctrl_pressed or key.meta_pressed) and tr.can_edit:
			release_control(tr.path)
			return
		tr.user_input_pending = true
		tr.user_input_ms = Util.now_ms()


func _flush_pending_local(_tr: STracker) -> void:
	pass


## Turns whatever changed in the editor since we last looked into an operation.
func _flush_local(tr: STracker) -> void:
	if not tr.ready or not is_instance_valid(tr.code) or not tr.can_edit:
		return
	var v := tr.code.get_version()
	if tr.user_input_pending:
		if v != tr.seen_version:
			tr.user_edit_since_sync = true
		tr.user_input_pending = false
		tr.user_input_ms = 0
	if v == tr.seen_version:
		return
	tr.seen_version = v
	var now_text := Util.norm_text(tr.code.text)
	if now_text == tr.known:
		tr.user_edit_since_sync = false
		return
	if _is_stale_saved_snapshot(tr, now_text, tr.known):
		print("[Collab RX][scripts] blocked stale disk reload path=%s chars=%d live_chars=%d" % [
			tr.path, now_text.length(), tr.known.length(),
		])
		_set_text_keep_view(tr, tr.known)
		return
	var cursor := _lc_to_offset(now_text, tr.code.get_caret_line(), tr.code.get_caret_column())
	var op: RefCounted = OT.diff(tr.known, now_text, cursor)
	_transform_comment_anchors(tr.path, tr.known, op)
	tr.known = now_text
	_queue_local_op(tr, op, "keyboard-edit" if tr.user_edit_since_sync else "editor-buffer-change")
	tr.user_edit_since_sync = false


func _queue_local_op(tr: STracker, op: RefCounted, source: String) -> void:
	var disposition := "send-now"
	if tr.client.outstanding != null:
		disposition = "buffer" if tr.client.buffer == null else "compose-buffer"
	tr.pending_send_causes.append(source)
	print("[Collab TX][scripts] op-decision path=%s source=%s disposition=%s rev=%d next_cseq=%d cid=%s op={%s}" % [
		tr.path,
		source,
		disposition,
		tr.client.rev,
		tr.client.cseq + 1,
		tr.client.cid,
		_op_shape(op.to_array()),
	])
	if not tr.client.apply_client(op):
		Log.error("text", "%s: pending edits could not be composed; requesting a full resync" % tr.path)
		_resync(tr, "pending operations did not compose")


func _op_shape(encoded: Variant) -> String:
	if not encoded is Array:
		return "invalid"
	var retained := 0
	var deleted := 0
	var inserted := 0
	var other := 0
	for part in encoded:
		if typeof(part) == TYPE_INT or typeof(part) == TYPE_FLOAT:
			var amount := int(part)
			if amount > 0:
				retained += amount
			else:
				deleted += -amount
		elif typeof(part) == TYPE_STRING:
			inserted += String(part).length()
		else:
			other += 1
	return "retain=%d delete=%d insert=%d parts=%d other=%d" % [
		retained, deleted, inserted, encoded.size(), other,
	]


func _is_stale_saved_snapshot(tr: STracker, candidate: String, live_text: String) -> bool:
	if tr.user_edit_since_sync or candidate == live_text:
		return false
	var abs_path := Util.rel_to_abs(Util.res_to_rel(tr.path))
	if not FileAccess.file_exists(abs_path):
		return false
	return candidate == Util.norm_text(Util.read_text(abs_path))


# --- messages from the host ---------------------------------------------------------------------------------------------

func on_message(m: Dictionary) -> void:
	var message_type := String(m.get("t", ""))
	if message_type == "tx_cursor":
		_on_remote_cursor(m)
		return
	var path := String(m.get("path", ""))
	var tr: STracker = trackers.get(path)
	if tr == null or not is_instance_valid(tr.code):
		print("[Collab RX][scripts] dropped type=%s path=%s tracker=%s" % [
			message_type, path, str(tr != null),
		])
		return
	if message_type == "tx_state":
		print("[Collab RX][scripts] state path=%s rev=%s text_chars=%d local_chars=%d missing=%s synced_once=%s" % [
			path,
			str(m.get("rev", "?")),
			String(m.get("text", "")).length(),
			tr.code.text.length(),
			str(m.get("missing", false)),
			str(tr.synced_once),
		])
	elif message_type == "tx_op":
		print("[Collab RX][scripts] op path=%s by=%s rev=%s cseq=%s cid=%s own=%s local_chars=%d known_chars=%d op={%s}" % [
			path,
			String(m.get("by", "")),
			str(m.get("rev", "?")),
			str(m.get("cseq", "?")),
			String(m.get("cid", "")),
			str(tr.client.is_own(String(m.get("by", "")), session.my_uid, String(m.get("cid", "")), int(m.get("cseq", 0)))),
			tr.code.text.length(),
			tr.known.length(),
			_op_shape(m.get("op", [])),
		])
	match message_type:
		"tx_state":
			_on_state(tr, m)
		"tx_control":
			_on_control(tr, m)
		"tx_comment":
			_on_comment(m)
		"tx_comment_move":
			_on_comment_moved(m)
		"tx_comment_remove":
			_on_comment_removed(m)
		"tx_op":
			if not tr.ready:
				return
			_ops_received += 1
			if tr.client.is_own(String(m.get("by", "")), session.my_uid, String(m.get("cid", "")), int(m.get("cseq", 0))):
				tr.client.server_ack()
			else:
				var op: RefCounted = OT.from_array(m.get("op"))
				var local_op: RefCounted = tr.client.apply_server(op) if op != null else null
				if local_op == null:
					_resync(tr, "operations did not line up")
					return
				_apply_to_editor(tr, local_op)
		"tx_reject":
			_resync(tr, String(m.get("reason", "rejected")))


func _resync(tr: STracker, why: String) -> void:
	Log.warn("text", "%s: re-syncing the whole file (%s)" % [tr.path, why])
	tr.client.reset(0, "")
	tr.pending_send_causes.clear()
	tr.synced_once = false if why == "epoch" else tr.synced_once
	_send_open(tr, "resync:" + why)


func _on_state(tr: STracker, m: Dictionary) -> void:
	_on_control(tr, m)
	_set_comments(tr.path, m.get("comments", []))
	# Resume: the host replays what we missed while the link was down.
	var since: Variant = m.get("since")
	var epoch := String(m.get("epoch", ""))
	if since is Array and tr.client.epoch == epoch and int(m.get("from_rev", -1)) == tr.client.rev:
		print("[Collab RX][scripts] state-decision path=%s decision=resume from_rev=%d missed_ops=%d local_chars=%d known_chars=%d user_edit=%s" % [
			tr.path, tr.client.rev, since.size(), tr.code.text.length(), tr.known.length(), str(tr.user_edit_since_sync),
		])
		tr.ready = true
		_catch_up_local(tr)
		var me := String(session.my_uid)
		for h in since:
			if not h is Array or h.size() < 4:
				_resync(tr, "malformed resume history")
				return
			var own: bool = h.size() >= 4 and String(h[1]) == me and String(h[3]) == tr.client.cid
			if own and tr.client.is_own(me, me, tr.client.cid, int(h[2])):
				tr.client.server_ack()
			else:
				var incoming: RefCounted = OT.from_array(h[0])
				var lop: RefCounted = tr.client.apply_server(incoming) if incoming != null else null
				if lop == null:
					_resync(tr, "replay did not line up")
					return
				_apply_to_editor(tr, lop)
		if tr.client.has_pending():
			tr.pending_send_causes.append("resume-resend")
			print("[Collab TX][scripts] resend-pending path=%s cseq=%d cid=%s op={%s}" % [
				tr.path,
				tr.client.outstanding_cseq,
				tr.client.cid,
				_op_shape(tr.client.outstanding.to_array()),
			])
		tr.client.resend()
		Log.info("text", "%s: resumed (%d missed operation(s) replayed)" % [tr.path, since.size()])
		return
	var doc_text := String(m.get("text", ""))
	tr.client.reset(int(m.get("rev", 0)), epoch)
	var local := Util.norm_text(tr.code.text)
	tr.ready = true
	var rel := Util.res_to_rel(tr.path)
	var disk_path := Util.rel_to_abs(rel)
	var disk_exists := FileAccess.file_exists(disk_path)
	var disk_text := Util.norm_text(Util.read_text(disk_path))
	print("[Collab RX][scripts] state-compare path=%s rev=%s local_chars=%d host_chars=%d disk_chars=%d local_eq_host=%s local_eq_disk=%s synced_once=%s user_edit=%s missing=%s" % [
		tr.path,
		str(m.get("rev", "?")),
		local.length(),
		doc_text.length(),
		disk_text.length(),
		str(local == doc_text),
		str(disk_exists and local == disk_text),
		str(tr.synced_once),
		str(tr.user_edit_since_sync),
		str(m.get("missing", false)),
	])
	if not tr.can_edit:
		if local != doc_text and local != disk_text:
			var saved := Util.backup_text(rel, local)
			Log.warn("text", "%s: read-only local changes were kept in %s" % [tr.path, saved.get_file() if not saved.is_empty() else "the session backup"])
		print("[Collab RX][scripts] state-decision path=%s decision=host-readonly owner=%s" % [tr.path, tr.owner_name])
		tr.known = doc_text
		_set_text_keep_view(tr, doc_text)
		tr.synced_once = true
		tr.user_edit_since_sync = false
		tr.seen_version = tr.code.get_version() if is_instance_valid(tr.code) else -1
		text_applied.emit(tr.path)
		return
	if local == doc_text:
		print("[Collab RX][scripts] state-decision path=%s decision=already-equal" % tr.path)
		tr.known = doc_text
	elif bool(m.get("missing", false)) and doc_text.is_empty():
		# The host has no such file yet: what we have becomes the document.
		print("[Collab RX][scripts] state-decision path=%s decision=share-new-file local_chars=%d" % [tr.path, local.length()])
		tr.known = doc_text
		_share(tr, doc_text, local, "new-file")
		Log.info("text", "%s: shared as a new file" % tr.path)
	elif tr.synced_once and _is_stale_saved_snapshot(tr, local, doc_text):
		print("[Collab RX][scripts] state-decision path=%s decision=discard-stale-disk-snapshot" % tr.path)
		tr.known = doc_text
		_set_text_keep_view(tr, doc_text)
		Log.info("text", "%s: ignored a stale saved-file snapshot during resync" % tr.path)
	elif tr.synced_once:
		# We were typing while apart: merge our buffer with the host's text.
		print("[Collab RX][scripts] state-decision path=%s decision=merge-offline-buffer" % tr.path)
		var merged := OT.merge3(tr.known, local, doc_text)
		tr.known = doc_text
		_set_text_keep_view(tr, merged)
		_share(tr, doc_text, merged, "offline-merge")
		Log.info("text", "%s: merged your offline typing with the host's text" % tr.path)
	else:
		# A tracker can be recreated when Godot changes editor tabs. Treat the local
		# saved file as the common base so unsaved edits are not discarded just
		# because this tab is establishing a fresh live document.
		if disk_exists and local != disk_text and local != doc_text:
			print("[Collab RX][scripts] state-decision path=%s decision=merge-first-sync local_chars=%d host_chars=%d disk_chars=%d" % [
				tr.path, local.length(), doc_text.length(), disk_text.length(),
			])
			var result := Diff3.merge(disk_text, local, doc_text, "local unsaved", "live session")
			var merged := String(result.text)
			if not bool(result.clean):
				var saved := Util.backup_text(rel, doc_text)
				Log.warn("text", "%s: overlapping first-sync edits were kept as conflict markers%s" % [tr.path, "; live version backup: " + saved if not saved.is_empty() else ""])
				session.notice.emit("%s has overlapping unsaved edits. Both versions were kept as conflict markers%s." % [tr.path.get_file(), " (live version backed up)" if not saved.is_empty() else ""], 1)
			tr.known = doc_text
			_set_text_keep_view(tr, merged)
			_share(tr, doc_text, merged, "first-sync-merge")
			Log.info("text", "%s: merged unsaved buffer with live text using the saved file as base" % tr.path)
		else:
			print("[Collab RX][scripts] state-decision path=%s decision=load-host-text" % tr.path)
			tr.known = doc_text
			_set_text_keep_view(tr, doc_text)
			Log.info("text", "%s: loaded the live text from the host (%d chars)" % [tr.path, doc_text.length()])
	tr.synced_once = true
	tr.user_edit_since_sync = false
	tr.seen_version = -1
	text_applied.emit(tr.path)


## While reconnecting with a resume: whatever was typed meanwhile becomes one outstanding edit.
func _catch_up_local(tr: STracker) -> void:
	var now_text := Util.norm_text(tr.code.text)
	if not tr.can_edit:
		if now_text != tr.known:
			Util.backup_text(Util.res_to_rel(tr.path), now_text)
			_set_text_keep_view(tr, tr.known)
		tr.user_edit_since_sync = false
		tr.seen_version = -1
		return
	if now_text != tr.known:
		if _is_stale_saved_snapshot(tr, now_text, tr.known):
			print("[Collab RX][scripts] blocked stale disk reload during resume path=%s chars=%d live_chars=%d" % [
				tr.path, now_text.length(), tr.known.length(),
			])
			_set_text_keep_view(tr, tr.known)
		else:
			var op: RefCounted = OT.diff(tr.known, now_text)
			_transform_comment_anchors(tr.path, tr.known, op)
			tr.known = now_text
			_queue_local_op(tr, op, "resume-local-diff")
			tr.user_edit_since_sync = false
	else:
		tr.user_edit_since_sync = false
	tr.seen_version = -1


## The editor shows `local` while the document is `doc_text`: send the difference as our edit.
func _share(tr: STracker, doc_text: String, local: String, reason: String) -> void:
	tr.known = local
	if local != doc_text:
		var op: RefCounted = OT.diff(doc_text, local)
		_transform_comment_anchors(tr.path, doc_text, op)
		_queue_local_op(tr, op, reason)
	tr.user_edit_since_sync = false


func _set_text_keep_view(tr: STracker, text: String) -> void:
	var line := tr.code.get_caret_line()
	var col := tr.code.get_caret_column()
	var scroll := tr.code.scroll_vertical
	var was_suppressed := tr.suppress_local_changes
	tr.suppress_local_changes = true
	tr.code.text = text
	tr.code.clear_undo_history()
	tr.code.set_caret_line(mini(line, tr.code.get_line_count() - 1), false)
	tr.code.set_caret_column(col, false)
	tr.code.scroll_vertical = scroll
	tr.seen_version = tr.code.get_version()
	tr.suppress_local_changes = was_suppressed


## Applies `op` (relative to tr.known) to the CodeEdit with minimal edits so carets stay in place.
func _apply_to_editor(tr: STracker, op: RefCounted) -> void:
	var old := tr.known
	var new_text: Variant = op.apply(old)
	if new_text == null:
		_resync(tr, "operation did not fit the text")
		return
	_transform_comment_anchors(tr.path, old, op)
	print("[Collab RX][scripts] apply path=%s before_chars=%d after_chars=%d op={%s}" % [
		tr.path, old.length(), String(new_text).length(), _op_shape(op.to_array()),
	])
	var edits := []
	var idx := 0
	for c in op.ops:
		if typeof(c) == TYPE_INT and c > 0:
			idx += c
		elif typeof(c) == TYPE_STRING:
			edits.append([idx, idx, c])
		else:
			if not edits.is_empty() and edits[-1][1] == idx and edits[-1][0] == idx:
				edits[-1][1] = idx - c
			else:
				edits.append([idx, idx - c, ""])
			idx -= c
	# Lines inserted or removed above the view would make the text under the reader jump.
	var first_line := tr.code.get_first_visible_line()
	var first_off := _lc_to_offset(old, first_line, 0)
	var shift := 0
	for e in edits:
		if e[0] < first_off:
			var cut_end := mini(e[1], first_off)
			shift += String(e[2]).count("\n") - (old.count("\n", e[0], cut_end) if cut_end > e[0] else 0)
	var was_suppressed := tr.suppress_local_changes
	tr.suppress_local_changes = true
	tr.code.begin_complex_operation()
	for i in range(edits.size() - 1, -1, -1):
		var e: Array = edits[i]
		var a := _offset_to_lc(old, e[0])
		if e[1] > e[0]:
			var b := _offset_to_lc(old, e[1])
			tr.code.remove_text(a.x, a.y, b.x, b.y)
		if not String(e[2]).is_empty():
			tr.code.insert_text(e[2], a.x, a.y, false, false)
	tr.code.end_complex_operation()
	tr.suppress_local_changes = was_suppressed
	# Godot's own undo must not be able to bring back text that teammates changed.
	tr.code.clear_undo_history()
	if shift != 0:
		tr.code.set_line_as_first_visible(clampi(first_line + shift, 0, tr.code.get_line_count() - 1))
	tr.known = new_text
	if Util.norm_text(tr.code.text) != new_text:
		_set_text_keep_view(tr, new_text)
	tr.seen_version = tr.code.get_version()
	text_applied.emit(tr.path)


static func _offset_to_lc(text: String, off: int) -> Vector2i:
	off = clampi(off, 0, text.length())
	var line := text.count("\n", 0, off) if off > 0 else 0
	var start := text.rfind("\n", off - 1) + 1 if off > 0 else 0
	return Vector2i(line, off - start)


static func _lc_to_offset(text: String, line: int, col: int) -> int:
	var off := 0
	for i in line:
		var nl := text.find("\n", off)
		if nl == -1:
			return text.length()
		off = nl + 1
	var eol := text.find("\n", off)
	if eol == -1:
		eol = text.length()
	return mini(off + col, eol)


# --- per-frame work ---------------------------------------------------------------------------------------------------------

func process() -> void:
	_scan_editors()
	var now := Util.now_ms()
	_sync_cursors(now)
	for path in trackers:
		var tr: STracker = trackers[path]
		if tr.user_input_pending and now - tr.user_input_ms > USER_INPUT_INTENT_TIMEOUT_MS:
			tr.user_input_pending = false
			tr.user_input_ms = 0
		if is_instance_valid(tr.code) and tr.ready:
			_flush_local(tr)
		elif _online() and not tr.ready and tr.opened_ms > 0 and now - tr.opened_ms > 4000:
			Log.warn("text", "No answer from the host for %s; asking again" % path)
			_send_open(tr, "open-timeout")
	_flush_disk_writes(now)


func _active_script_path() -> String:
	if env != null and env.has_method("current_script_path"):
		var current := String(env.call("current_script_path"))
		if trackers.has(current):
			return current
	for path in trackers:
		var tr: STracker = trackers[path]
		if is_instance_valid(tr.code) and tr.code.has_focus():
			return path
	return ""


func _cursor_payload(tr: STracker) -> Dictionary:
	var data := {
		"line": tr.code.get_caret_line(),
		"column": tr.code.get_caret_column(),
		"selection": [],
	}
	if tr.code.has_selection():
		data["selection"] = [
			tr.code.get_selection_from_line(),
			tr.code.get_selection_from_column(),
			tr.code.get_selection_to_line(),
			tr.code.get_selection_to_column(),
		]
	return data


func _sync_cursors(now: int) -> void:
	for path in _remote_cursors.keys():
		var peers: Dictionary = _remote_cursors[path]
		for pid in peers.keys():
			if now - int(peers[pid].get("seen", 0)) > CURSOR_EXPIRE_MS:
				peers.erase(pid)
				_update_cursor_overlay(String(path))
		if peers.is_empty():
			_remote_cursors.erase(path)
	var path := _active_script_path()
	if path != _active_cursor_path:
		if not _active_cursor_path.is_empty() and _online():
			session.send({"t": "tx_cursor", "path": _active_cursor_path, "active": false})
		_active_cursor_path = path
		_last_cursor_payload = ""
	if path.is_empty() or not _online() or not trackers.has(path):
		return
	var tr: STracker = trackers[path]
	if not tr.ready or not is_instance_valid(tr.code):
		return
	var payload := _cursor_payload(tr)
	var signature := JSON.stringify(payload)
	if signature == _last_cursor_payload and now - _last_cursor_sent < CURSOR_SEND_MS:
		return
	_last_cursor_payload = signature
	_last_cursor_sent = now
	session.send({"t": "tx_cursor", "path": path, "active": true, "line": payload.line, "column": payload.column, "selection": payload.selection})


func _update_cursor_overlay(path: String) -> void:
	var tr: STracker = trackers.get(path)
	if tr == null or not is_instance_valid(tr.overlay):
		return
	var peers: Dictionary = _remote_cursors.get(path, {})
	tr.overlay.entries = peers.values()
	tr.overlay.comments = _script_comments.get(path, {}).values()
	var active_comments := {}
	for comment in tr.overlay.comments:
		active_comments[String(comment.get("id", ""))] = true
	for cid in tr.overlay.comment_offsets.keys():
		if not active_comments.has(cid):
			tr.overlay.comment_offsets.erase(cid)
	tr.overlay.queue_redraw()


func _on_remote_cursor(m: Dictionary) -> void:
	var path := String(m.get("path", ""))
	var pid := int(m.get("pid", 0))
	if pid == 0 or pid == int(session.my_pid) or not trackers.has(path):
		return
	var peers: Dictionary = _remote_cursors.get(path, {})
	if not bool(m.get("active", true)):
		peers.erase(pid)
	else:
		var tr: STracker = trackers[path]
		if not is_instance_valid(tr.code):
			return
		var line := clampi(int(m.get("line", 0)), 0, tr.code.get_line_count() - 1)
		var column := clampi(int(m.get("column", 0)), 0, tr.code.get_line(line).length())
		var selection: Variant = m.get("selection", [])
		if not selection is Array or selection.size() != 4:
			selection = []
		peers[pid] = {
			"pid": pid,
			"line": line,
			"column": column,
			"selection": selection,
			"name": String(m.get("name", "Teammate")),
			"color": Color.html(String(m.get("color", "66ccff"))),
			"seen": Util.now_ms(),
		}
	if peers.is_empty():
		_remote_cursors.erase(path)
	else:
		_remote_cursors[path] = peers
	_update_cursor_overlay(path)


func _on_control(tr: STracker, m: Dictionary) -> void:
	tr.owner_pid = int(m.get("owner_pid", 0))
	tr.owner_uid = String(m.get("owner_uid", ""))
	tr.owner_name = String(m.get("owner_name", ""))
	tr.control_requested = tr.control_requested and tr.owner_uid != session.my_uid
	var can_edit := bool(m.get("can_edit", tr.owner_uid == session.my_uid))
	_set_edit_access(tr, can_edit)
	var queue: Variant = m.get("queue", [])
	var queue_position := 0
	if queue is Array:
		var index := Array(queue).find(int(session.my_pid))
		queue_position = index + 1 if index >= 0 else 0
	control_changed.emit(tr.path, tr.owner_name, can_edit, queue_position)
	activity.emit(
		"%s: %s" % [
			tr.path.get_file(),
			"you now have edit control" if can_edit else (
				"%s has edit control" % tr.owner_name if not tr.owner_name.is_empty() else "waiting for a writer"
			),
		]
	)


func _set_comments(path: String, raw: Variant) -> void:
	if not raw is Array:
		return
	var comments := {}
	for entry in raw:
		if entry is Dictionary and not String(entry.get("id", "")).is_empty():
			comments[String(entry.id)] = entry
	_script_comments[path] = comments
	_update_cursor_overlay(path)


func _transform_comment_anchors(path: String, old_text: String, op: RefCounted) -> void:
	var comments: Dictionary = _script_comments.get(path, {})
	if comments.is_empty():
		return
	var new_text: Variant = op.apply(old_text)
	if new_text == null:
		return
	for cid in comments:
		var comment: Dictionary = comments[cid]
		var offset := _lc_to_offset(
			old_text,
			int(comment.get("line", 0)),
			int(comment.get("column", 0))
		)
		var transformed: int = op.transform_index(offset, true)
		var position: Vector2i = _offset_to_lc(String(new_text), transformed)
		comment["line"] = position.x
		comment["column"] = position.y
	_update_cursor_overlay(path)


func _on_comment(m: Dictionary) -> void:
	var path := String(m.get("path", ""))
	var cid := String(m.get("id", ""))
	if path.is_empty() or cid.is_empty():
		return
	var comments: Dictionary = _script_comments.get(path, {})
	comments[cid] = m.duplicate()
	_script_comments[path] = comments
	_update_cursor_overlay(path)
	comment_added.emit(path, String(m.get("name", "Teammate")), String(m.get("text", "")))


func _on_comment_moved(m: Dictionary) -> void:
	var path := String(m.get("path", ""))
	var cid := String(m.get("id", ""))
	var comments: Dictionary = _script_comments.get(path, {})
	if not comments.has(cid) or not m.get("offset") is Vector2:
		return
	var comment: Dictionary = comments[cid]
	comment["offset"] = m.offset
	var tr: STracker = trackers.get(path)
	if tr != null and is_instance_valid(tr.overlay):
		tr.overlay.comment_offsets.erase(cid)
	_script_comments[path] = comments
	_update_cursor_overlay(path)


func _on_comment_removed(m: Dictionary) -> void:
	var path := String(m.get("path", ""))
	var comments: Dictionary = _script_comments.get(path, {})
	comments.erase(String(m.get("id", "")))
	if comments.is_empty():
		_script_comments.erase(path)
	else:
		_script_comments[path] = comments
	_update_cursor_overlay(path)


func remove_my_comment(path: String, cid: String) -> bool:
	return _online() and session.send({"t": "tx_comment_remove", "path": path, "id": cid})


func move_comment(path: String, cid: String, offset: Vector2) -> bool:
	var comment: Dictionary = _script_comments.get(path, {}).get(cid, {})
	if comment.is_empty():
		return false
	return _online() and session.send({
		"t": "tx_comment_move",
		"path": path,
		"id": cid,
		"offset": offset,
	})


func _on_overlay_remove_comment(cid: String, path: String) -> void:
	remove_my_comment(path, cid)


func _on_overlay_move_comment(cid: String, offset: Vector2, path: String) -> void:
	move_comment(path, cid, offset)


# --- host: keep files on disk in step with documents nobody has open here ---------------------------------------------------

func _on_host_doc_changed(path: String) -> void:
	if not session.is_host or trackers.has(path):
		return
	_disk_writes[path] = Util.now_ms() + DISK_WRITE_DELAY_MS


func _flush_disk_writes(now: int) -> void:
	if _disk_writes.is_empty() or not session.is_host:
		return
	for path in _disk_writes.keys():
		if now < int(_disk_writes[path]):
			continue
		_disk_writes.erase(path)
		var doc = session.docs.texts.get(path)
		if doc == null or trackers.has(path):
			continue
		var abs_path := ProjectSettings.globalize_path(path)
		if FileAccess.file_exists(abs_path) and Util.norm_text(Util.read_text(abs_path)) == doc.text:
			continue
		if FileAccess.file_exists(abs_path) and Util.backup_project_file(Util.res_to_rel(path), "live text write").is_empty():
			Log.error("text", "Could not back up %s before the live document write; the disk file was kept" % path)
			continue
		var err := Util.write_text_atomic(abs_path, doc.text)
		if err == OK:
			Log.info("text", "Wrote the live text of %s to disk (%d chars)" % [path, doc.text.length()])
			env.rescan_file(path)
		else:
			Log.error("text", "Could not write %s: %s" % [path, error_string(err)])
