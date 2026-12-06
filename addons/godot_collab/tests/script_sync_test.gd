extends SceneTree

const Session := preload("res://addons/godot_collab/core/session.gd")
const ScriptSync := preload("res://addons/godot_collab/editor/script_sync.gd")
const Log := preload("res://addons/godot_collab/core/log.gd")
const Util := preload("res://addons/godot_collab/core/util.gd")
const OT := preload("res://addons/godot_collab/core/ot.gd")
const TextDoc := preload("res://addons/godot_collab/core/text_doc.gd")

const PORT := 47933
const SCRIPT := "res://addons/godot_collab/tests/_doc.gd"
const NEWFILE := "res://addons/godot_collab/tests/_doc_new.gd"
const FIRST_SYNC := "res://addons/godot_collab/tests/_doc_first_sync.gd"
const STALE_RELOAD := "res://addons/godot_collab/tests/_doc_stale_reload.gd"

var _failed := 0
var _checks := 0
var _peers: Array = []
var _tmp_state := ""


class TextEnv:
	extends RefCounted
	var editors: Array = []
	var rescans: Array = []
	var current_path := ""

	func script_editors() -> Array:
		return editors

	func rescan_file(p: String) -> void:
		rescans.append(p)

	func current_script_path() -> String:
		return current_path


class Peer:
	extends RefCounted
	var name := ""
	var session
	var sync
	var env
	var codes := {}
	var joined_before := false


func _initialize() -> void:
	Log.console = false
	call_deferred("_run")


func _expect(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_failed += 1
		printerr("FAIL: " + msg)


func _pump(cond: Callable, timeout_s: float = 5.0) -> bool:
	var end := Time.get_ticks_msec() + int(timeout_s * 1000.0)
	while Time.get_ticks_msec() < end:
		_tick()
		if cond.call():
			return true
		await create_timer(0.01).timeout
	_tick()
	return cond.call()


func _tick() -> void:
	for p in _peers:
		p.session.poll()
		p.sync.process()


func _settle(ms: int = 200) -> void:
	var end := Time.get_ticks_msec() + ms
	while Time.get_ticks_msec() < end:
		_tick()
		await create_timer(0.01).timeout


func _make_peer(peer_name: String, is_host: bool) -> Peer:
	var p := Peer.new()
	p.name = peer_name
	p.session = Session.new()
	p.env = TextEnv.new()
	p.sync = ScriptSync.new()
	p.sync.blocked_prefixes = ["res://.godot/"]
	p.sync.setup(p.session, p.env)
	p.session.message.connect(p.sync.on_message)
	p.session.joined.connect(func():
		if p.joined_before:
			p.sync.session_resumed()
		else:
			p.joined_before = true
			p.sync.session_started())
	p.session.link_lost.connect(func(_r): p.sync.session_lost())
	if is_host:
		p.session.docs.text_provider = func(path: String) -> Variant:
			var abs := ProjectSettings.globalize_path(path)
			if FileAccess.file_exists(abs):
				return FileAccess.get_file_as_string(abs)
			return null
	_peers.append(p)
	return p


func _open_tab(p: Peer, path: String, text: String) -> CodeEdit:
	var code := CodeEdit.new()
	code.text = text
	p.codes[path] = code
	p.env.editors.append({"path": path, "code": code})
	return code


func _type(code: CodeEdit, line: int, col: int, s: String) -> void:
	code.set_caret_line(line)
	code.set_caret_column(col)
	code.insert_text_at_caret(s)


func _connect(p: Peer) -> void:
	p.session.join("127.0.0.1", PORT, "k", p.name)
	await _pump(func(): return p.session.joined_ok)


func _run() -> void:
	if OS.get_environment("GODOT_COLLAB_RESET_ONLY") == "1":
		_scenario_session_tracker_reset()
		quit(1 if _failed > 0 else 0)
		return
	_tmp_state = ProjectSettings.globalize_path("res://").path_join(".godot").path_join("collab_test_state")
	Util.state_dir_override = _tmp_state
	_scenario_session_tracker_reset()
	await _scenario_comment_anchors_and_bubbles()
	var abs := ProjectSettings.globalize_path(SCRIPT)
	var f := FileAccess.open(abs, FileAccess.WRITE)
	f.store_string("extends Node\n\nfunc a():\n\tpass\n\nfunc b():\n\tpass\n")
	f.close()
	await _scenario_live_typing()
	await _scenario_offline_typing()
	await _scenario_host_disk()
	await _scenario_first_sync_preserves_unsaved_delete()
	await _scenario_stale_disk_reload_is_not_sent()
	await _scenario_first_sync_and_new_file()
	for p in _peers:
		p.sync.teardown()
		p.session.shutdown()
		for c in p.codes.values():
			c.free()
	for path in [SCRIPT, NEWFILE, FIRST_SYNC, STALE_RELOAD]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	if DirAccess.dir_exists_absolute(_tmp_state):
		_remove_dir(_tmp_state)
	if _failed > 0:
		printerr("script sync tests failed: %d of %d" % [_failed, _checks])
		quit(1)
	else:
		print("script sync tests passed (%d checks)." % _checks)
		quit()


func _remove_dir(path: String) -> void:
	for fl in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(fl))
	for d in DirAccess.get_directories_at(path):
		_remove_dir(path.path_join(d))
	DirAccess.remove_absolute(path)


func _scenario_session_tracker_reset() -> void:
	var p := _make_peer("Reset", false)
	var code := _open_tab(p, SCRIPT, "extends Node\n")
	p.sync._start(SCRIPT, code, false)
	var old_cb: Callable = p.sync.trackers[SCRIPT].cb_text
	_expect(code.text_changed.is_connected(old_cb), "live script tracker connects its edit callback")
	p.sync.reset_session_trackers()
	_expect(not p.sync.trackers.has(SCRIPT) and not code.text_changed.is_connected(old_cb), "switching sessions disconnects the old live-edit callback")
	p.sync._start(SCRIPT, code, false)
	var new_cb: Callable = p.sync.trackers[SCRIPT].cb_text
	var new_callback_count := 0
	for connection in code.text_changed.get_connections():
		if connection.get("callable") == new_cb:
			new_callback_count += 1
	_expect(code.text_changed.is_connected(new_cb) and new_callback_count == 1, "reopening the same editor tab installs exactly one callback")
	p.env.editors.clear()
	p.sync._scan_editors(true)
	_expect(p.sync.trackers.has(SCRIPT) and p.sync.is_open(SCRIPT), "a transient missing-tab scan keeps the live tracker and protects the file from disk sync")
	p.env.editors.append({"path": SCRIPT, "code": code})
	p.sync._scan_editors(true)
	_expect(p.sync.trackers[SCRIPT].missing_since_ms == 0, "the tracker resumes normally when the editor tab is visible again")
	p.sync.teardown()
	p.session.shutdown()
	code.free()
	_peers.erase(p)


func _scenario_comment_anchors_and_bubbles() -> void:
	var p := _make_peer("Commenter", false)
	var code := _open_tab(p, SCRIPT, "alpha\nbeta line\ngamma\n")
	root.add_child(code)
	code.size = Vector2(800, 600)
	p.sync._start(SCRIPT, code, false)
	await process_frame

	var old_text := code.text
	var comment := {"id": "comment-1", "pid": 7, "name": "Commenter", "text": "Review this", "line": 1, "column": 5}
	p.sync._script_comments[SCRIPT] = {"comment-1": comment}
	p.sync._update_cursor_overlay(SCRIPT)
	var doc: TextDoc = TextDoc.new(SCRIPT, old_text)
	doc.comments["comment-1"] = comment.duplicate()

	var inserted_above := OT.diff(old_text, "new line\n" + old_text)
	p.sync._transform_comment_anchors(SCRIPT, old_text, inserted_above)
	doc.receive(0, inserted_above, "peer", 1, "first")
	doc.transform_comments(inserted_above, old_text)
	_expect(comment.line == 2 and doc.comments["comment-1"].line == 2, "comment anchors follow their code line when text is inserted above")

	var before_line_text := doc.text
	var inserted_in_line := OT.diff(before_line_text, "new line\nalpha\nXYbeta line\ngamma\n")
	p.sync._transform_comment_anchors(SCRIPT, before_line_text, inserted_in_line)
	doc.receive(1, inserted_in_line, "peer", 2, "second")
	doc.transform_comments(inserted_in_line, before_line_text)
	_expect(comment.line == 2 and comment.column == 7 and doc.comments["comment-1"].column == 7, "comment anchors follow inserted characters on their line")

	var overlay: ScriptSync.CursorOverlay = p.sync.trackers[SCRIPT].overlay
	overlay.local_pid = 7
	var second_comment := comment.duplicate()
	second_comment["id"] = "comment-2"
	second_comment["pid"] = 8
	second_comment["stamp"] = 1
	p.sync._script_comments[SCRIPT]["comment-2"] = second_comment
	p.sync._update_cursor_overlay(SCRIPT)
	var second_box := overlay._comment_box(second_comment)
	var box_before := overlay._comment_box(comment)
	_expect(absf(second_box.position.y - box_before.position.y) >= 26.0, "comments on the same line are stacked instead of covering one another")
	var long_comment := comment.duplicate()
	long_comment["text"] = "note ".repeat(100).strip_edges()
	var long_lines := overlay._comment_lines(long_comment, 120.0)
	_expect(long_lines.size() > 1 and " ".join(long_lines).ends_with("note"), "long comments wrap into a box without truncating their text")
	var start := box_before.position + Vector2(8, 8)
	var move_events: Array = []
	overlay.comment_move_requested.connect(func(cid: String, offset: Vector2): move_events.append([cid, offset]))
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = start
	overlay._gui_input(press)
	var motion := InputEventMouseMotion.new()
	motion.position = start + Vector2(30, 20)
	overlay._gui_input(motion)
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.position = motion.position
	overlay._gui_input(release)
	var box_after := overlay._comment_box(comment)
	_expect(box_after.position.distance_to(box_before.position + Vector2(30, 20)) < 1.0, "comment bubble can be dragged without moving its line anchor")
	_expect(move_events.size() == 1 and move_events[0][0] == "comment-1" and move_events[0][1] == overlay.comment_offsets["comment-1"], "releasing a dragged bubble requests a synchronized position update")
	var saved_offset: Vector2 = overlay.comment_offsets["comment-1"]
	comment.line = 1
	var repositioned := overlay._comment_box(comment)
	_expect(overlay.comment_offsets["comment-1"] == saved_offset and repositioned.position == overlay._comment_origin(comment) + saved_offset, "dragged bubble retains its page-relative offset when its line position changes")

	var removed_ids: Array[String] = []
	overlay.comment_remove_requested.connect(func(cid: String): removed_ids.append(cid))
	var remove := InputEventMouseButton.new()
	remove.button_index = MOUSE_BUTTON_RIGHT
	remove.pressed = true
	remove.position = repositioned.position + Vector2(8, 8)
	overlay._gui_input(remove)
	_expect(removed_ids == ["comment-1"], "right-clicking your comment requests its removal")
	comment.pid = 8
	overlay._gui_input(remove)
	_expect(removed_ids == ["comment-1"], "right-clicking another person's comment does not remove it")

	var many_lines := PackedStringArray()
	for i in 40:
		many_lines.append("line %d" % i)
	code.text = "\n".join(many_lines)
	code.size = Vector2(800, 72)
	await process_frame
	var old_scroll := float(code.scroll_vertical)
	code.scroll_vertical = old_scroll + 200.0
	await process_frame
	overlay._process(0.0)
	_expect(code.scroll_vertical > old_scroll and overlay.last_code_scroll_vertical == float(code.scroll_vertical), "overlay redraw tracking follows editor scrolling")
	_expect(overlay._layout_comment_boxes().is_empty(), "comments whose anchor lines scrolled offscreen are hidden, not pinned at the top")
	code.scroll_vertical = 0.0
	await process_frame
	overlay._process(0.0)
	_expect(overlay._layout_comment_boxes().size() == 2, "offscreen comments reappear at their anchors when scrolled back")

	p.sync.teardown()
	p.session.shutdown()
	_peers.erase(p)
	code.free()


func _scenario_live_typing() -> void:
	var host := _make_peer("Hana", true)
	host.session.start_host(PORT, "k", "Hana")
	host.sync.session_started()
	host.joined_before = true
	var cole := _make_peer("Cole", false)
	var dana := _make_peer("Dana", false)
	await _connect(cole)
	await _connect(dana)
	var disk_text := FileAccess.get_file_as_string(ProjectSettings.globalize_path(SCRIPT))
	var ca := _open_tab(cole, SCRIPT, disk_text)
	var cb := _open_tab(dana, SCRIPT, disk_text)
	var ok: bool = await _pump(func(): return cole.sync.trackers.has(SCRIPT) and cole.sync.trackers[SCRIPT].ready and dana.sync.trackers[SCRIPT].ready)
	_expect(ok, "both tabs become live")
	_expect(ca.text == disk_text and cb.text == disk_text, "identical text needs no change")
	_expect(not ca.editable and not cb.editable, "existing host scripts begin read-only")
	_expect(cole.sync.request_control(SCRIPT), "the first client must request control")
	await _pump(func(): return ca.editable and not cb.editable)
	cole.env.current_path = SCRIPT
	dana.env.current_path = SCRIPT
	ca.select(2, 1, 2, 4)
	ok = await _pump(func():
		var peer_cursors: Dictionary = dana.sync._remote_cursors.get(SCRIPT, {})
		return peer_cursors.has(cole.session.my_pid))
	var cursor_data: Dictionary = dana.sync._remote_cursors.get(SCRIPT, {}).get(cole.session.my_pid, {})
	_expect(ok and cursor_data.get("selection", []) == [2, 1, 2, 4], "a teammate's script caret and selection arrive with the live cursor")
	_expect(dana.sync.trackers[SCRIPT].overlay.entries.size() == 1, "the remote cursor is shown in the matching script editor")
	ca.deselect()
	# Typing shows up live, before any save.
	_type(ca, 0, 12, " # cole")
	ok = await _pump(func(): return cb.text.contains("# cole"))
	_expect(ok, "typing in one tab appears in the other without saving")
	# The reader's caret is not disturbed by a remote edit above it.
	cb.set_caret_line(6)
	cb.set_caret_column(5)
	var caret_text := cb.get_line(6)
	_type(ca, 1, 0, "# new comment line\n")
	ok = await _pump(func(): return cb.text.contains("# new comment line"))
	_expect(ok and cb.get_caret_line() == 7 and cb.get_line(cb.get_caret_line()) == caret_text and cb.get_caret_column() == 5, "remote edit above keeps the caret on the same text: line %d col %d" % [cb.get_caret_line(), cb.get_caret_column()])
	# A viewer explicitly requests control; the owner releases before edits move to them.
	_expect(dana.sync.request_control(SCRIPT), "a viewer can request script control")
	await _pump(func(): return host.session.docs.texts[SCRIPT].control_queue.has(dana.session.my_pid))
	_expect(not cb.editable, "requesting control does not enable the viewer until release")
	_expect(cole.sync.release_control(SCRIPT), "the current writer can save and release control")
	ok = await _pump(func(): return cb.editable and not ca.editable)
	_expect(ok, "control transfers to the next requesting writer")
	_type(cb, 3, 0, "\t# B1\n")
	_type(cb, 8, 5, "BBB")
	ok = await _pump(func(): return ca.text == cb.text and ca.text.contains("B1") and not dana.sync.trackers[SCRIPT].client.has_pending())
	_expect(ok, "the transferred writer's edits reach the view-only editor: " + ca.text.c_escape())
	_expect(ca.text.contains("BBB"), "the new owner's keystrokes survive")
	# Deleting works too.
	cb.select(0, 0, 0, 12)
	cb.delete_selection()
	ok = await _pump(func(): return ca.text == cb.text)
	_expect(ok and not cb.text.begins_with("extends Node"), "deletions sync")
	var text_before_comment := cb.text
	_expect(cole.sync.add_comment(SCRIPT, "Please check this line"), "a view-only peer can comment")
	ok = await _pump(func(): return dana.sync._script_comments.get(SCRIPT, {}).size() == 1)
	_expect(ok and cb.text == text_before_comment and dana.sync.trackers[SCRIPT].overlay.comments.size() == 1, "script comments broadcast without changing source text")
	var comment_id := String(dana.sync._script_comments[SCRIPT].keys()[0])
	var comment_line := int(dana.sync._script_comments[SCRIPT][comment_id].line)
	_type(cb, 0, 0, "# anchor shift\n")
	ok = await _pump(func():
		var host_comment: Dictionary = host.session.docs.texts[SCRIPT].comments.get(comment_id, {})
		var viewer_comment: Dictionary = cole.sync._script_comments.get(SCRIPT, {}).get(comment_id, {})
		return not host_comment.is_empty() and not viewer_comment.is_empty() and int(host_comment.line) == comment_line + 1 and int(viewer_comment.line) == comment_line + 1
	)
	_expect(ok, "the host and every viewer move comment anchors with inserted text")
	# A third reader joining late gets the current text.
	var late_code := CodeEdit.new()
	late_code.text = disk_text
	cole.codes["late"] = late_code
	# Host's doc must equal the editors.
	var doc = host.session.docs.texts[SCRIPT]
	_expect(doc.text == ca.text, "the host's document equals what the editors show")
	await _settle(300)
	var save_event := InputEventKey.new()
	save_event.pressed = true
	save_event.keycode = KEY_S
	save_event.ctrl_pressed = true
	dana.sync._on_gui_input(save_event, dana.sync.trackers[SCRIPT])
	await _pump(func(): return host.session.docs.texts[SCRIPT].owner_pid == 0)
	var sent: int = cole.sync._ops_sent + dana.sync._ops_sent
	await _settle(300)
	_expect(cole.sync._ops_sent + dana.sync._ops_sent == sent, "no echo once everybody agrees")


func _scenario_offline_typing() -> void:
	var host: Peer = _peers[0]
	var cole: Peer = _peers[1]
	var dana: Peer = _peers[2]
	var ca: CodeEdit = cole.codes[SCRIPT]
	var cb: CodeEdit = dana.codes[SCRIPT]
	_expect(cole.sync.request_control(SCRIPT), "a reconnect scenario starts with an explicit control request")
	await _pump(func(): return ca.editable)
	cole.session.leave()
	await _settle(100)
	cole.sync.session_lost()
	_expect(not ca.editable, "a disconnected client becomes view-only")
	_expect(dana.sync.request_control(SCRIPT), "the remaining viewer requests control after disconnect")
	await _pump(func(): return cb.editable)
	_type(cb, cb.get_line_count() - 1, 0, "# dana wrote this while cole was away\n")
	await _settle(200)
	_expect(not ca.text.contains("dana wrote this"), "the disconnected viewer does not receive live updates")
	await _connect(cole)
	var ok: bool = await _pump(func(): return ca.text == cb.text and ca.text.contains("dana wrote this") and not ca.editable)
	_expect(ok, "the reconnecting client adopts the host script and remains view-only")
	var doc = host.session.docs.texts[SCRIPT]
	_expect(doc.text == ca.text, "document equals the merged text")


func _scenario_host_disk() -> void:
	var host: Peer = _peers[0]
	var dana: Peer = _peers[2]
	var cb: CodeEdit = dana.codes[SCRIPT]
	# Nobody has a tab open on the host, so the host writes the live text to its own disk.
	_type(cb, 0, 0, "# written through to the host's disk\n")
	var abs := ProjectSettings.globalize_path(SCRIPT)
	var ok: bool = await _pump(func(): return FileAccess.get_file_as_string(abs).contains("written through to the host's disk"), 4.0)
	_expect(ok, "the host persists live text for files it has no tab for")
	_expect(host.env.rescans.has(SCRIPT), "the host tells the editor to refresh the file")


func _scenario_first_sync_and_new_file() -> void:
	var host: Peer = _peers[0]
	var eve := _make_peer("Eve", false)
	await _connect(eve)
	# Eve opens a tab whose unsaved buffer differs from both the disk and the host.
	var abs := ProjectSettings.globalize_path(SCRIPT)
	var host_text: String = host.session.docs.texts[SCRIPT].text
	var eve_code := _open_tab(eve, SCRIPT, host_text + "# eve's unsaved work\n")
	var ok: bool = await _pump(func(): return eve.sync.trackers.has(SCRIPT) and eve.sync.trackers[SCRIPT].ready)
	_expect(ok and not eve_code.editable and eve_code.text == host_text, "a first-sync viewer is replaced by the host's exact script buffer")
	ok = await _pump(func(): return host.session.docs.texts[SCRIPT].text == host_text)
	_expect(ok, "view-only first-sync buffers cannot alter the host document")
	# A brand-new file typed in an editor becomes a document on the host.
	var new_code := _open_tab(eve, NEWFILE, "extends Node\n# brand new\n")
	await _pump(func(): return eve.sync.trackers.has(NEWFILE) and eve.sync.trackers[NEWFILE].ready)
	await _settle(300)
	var ndoc = host.session.docs.texts.get(NEWFILE)
	_expect(ndoc != null and ndoc.text == "extends Node\n# brand new\n", "a new file is shared as a new document")
	_type(new_code, 1, 0, "# more\n")
	ok = await _pump(func(): return FileAccess.file_exists(ProjectSettings.globalize_path(NEWFILE)) and FileAccess.get_file_as_string(ProjectSettings.globalize_path(NEWFILE)).contains("# more"), 4.0)
	_expect(ok, "the host writes the new file to disk")


func _scenario_first_sync_preserves_unsaved_delete() -> void:
	var host: Peer = _peers[0]
	var base := "extends Node\nprint(\"hello\")\n"
	var abs := ProjectSettings.globalize_path(FIRST_SYNC)
	var file := FileAccess.open(abs, FileAccess.WRITE)
	file.store_string(base)
	file.close()

	var friend := _make_peer("FreshTab", false)
	await _connect(friend)
	var local := "extends Node\n# my unsaved edit\n"
	var code := _open_tab(friend, FIRST_SYNC, local)
	var ok: bool = await _pump(func(): return friend.sync.trackers.has(FIRST_SYNC) and friend.sync.trackers[FIRST_SYNC].ready and not friend.sync.trackers[FIRST_SYNC].client.has_pending() and code.text == base)
	_expect(ok and not code.editable and host.session.docs.texts.has(FIRST_SYNC) and host.session.docs.texts[FIRST_SYNC].text == base, "an existing host script replaces a stale unsaved first-sync buffer")
	_expect(host.session.docs.texts[FIRST_SYNC].text == base, "view-only first sync cannot alter the host script")
	friend.sync.teardown()
	friend.session.shutdown()
	code.free()
	_peers.erase(friend)


func _scenario_stale_disk_reload_is_not_sent() -> void:
	var host: Peer = _peers[0]
	var base := "extends Node\nprint(\"saved\")\n"
	var abs := ProjectSettings.globalize_path(STALE_RELOAD)
	var file := FileAccess.open(abs, FileAccess.WRITE)
	file.store_string(base)
	file.close()

	var friend := _make_peer("TabReload", false)
	await _connect(friend)
	var code := _open_tab(friend, STALE_RELOAD, base)
	var ok: bool = await _pump(func():
		return friend.sync.trackers.has(STALE_RELOAD) and friend.sync.trackers[STALE_RELOAD].ready
	)
	_expect(ok, "the script is live before simulating an editor disk reload")
	_expect(friend.sync.request_control(STALE_RELOAD), "the test writer requests control of the existing script")
	await _pump(func(): return code.editable)

	_type(code, 1, code.get_line(1).length(), "# unsaved live edit\n")
	var live_text := code.text
	ok = await _pump(func():
		return host.session.docs.texts.has(STALE_RELOAD) and host.session.docs.texts[STALE_RELOAD].text == live_text
	)
	_expect(ok, "the unsaved live edit reaches the host document")
	var sent_before_reload: int = friend.sync._ops_sent

	# Simulate Godot restoring the on-disk buffer when focus returns to the script.
	code.text = base
	await _settle(100)
	_expect(code.text == live_text, "a stale disk reload is replaced by the current live buffer")
	_expect(host.session.docs.texts[STALE_RELOAD].text == live_text, "the stale disk snapshot is not broadcast as a live edit")
	_expect(friend.sync._ops_sent == sent_before_reload, "blocking the stale snapshot sends no OT operation")

	# An explicit user edit to that same text remains shareable.
	var key_event := InputEventKey.new()
	key_event.pressed = true
	friend.sync._on_gui_input(key_event, friend.sync.trackers[STALE_RELOAD])
	code.text = base
	ok = await _pump(func():
		return host.session.docs.texts[STALE_RELOAD].text == base and not friend.sync.trackers[STALE_RELOAD].client.has_pending()
	)
	_expect(ok, "an intentional user edit back to the saved text still syncs")

	friend.sync.teardown()
	friend.session.shutdown()
	code.free()
	_peers.erase(friend)
