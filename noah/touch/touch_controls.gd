extends CanvasLayer
## Android touch overlay.
##
## The game reads everything through InputMap actions, so this overlay only has to press/release
## those actions with Input.parse_input_event(InputEventAction).
##
## Layout is picked automatically (everything is drawn inside the 4:3 game area):
##   GAME - a song is running: 4 translucent full-screen lanes (note_left/down/up/right) + a pause button
##   MENU - menus, pause menu, game over, credits: d-pad (menu_* / soul_*) + A (menu_accept) + B (menu_cancel)
##   WALK - the first-person level (group "touch_walk"): floating stick, look-drag, jump, sprint, B
## Coordinates are "virtual" (the 640x480 canvas).

enum Mode { MENU, GAME, WALK }

const LANE_ACTIONS: Array[StringName] = [&"note_left", &"note_down", &"note_up", &"note_right"]
const LANE_COLORS: Array[Color] = [Color("E3C5E5"), Color("C5D5E5"), Color("C7E5C5"), Color("E9C1E8")]
const BTN_R: float = 36.0
const LOOK_SENSITIVITY: float = 1.6

var enabled: bool = false
var opacity: float = 0.6
var mode: Mode = Mode.MENU

var full: Rect2 = Rect2(0, 0, 640, 480)   # 4:3 game area in virtual coords
var buttons: Array[Dictionary] = []

var held: Dictionary = {}       # action -> how many fingers hold it
var touches: Dictionary = {}    # finger index -> {role, btn, lane, actions}
var joy_finger: int = -1
var joy_origin: Vector2 = Vector2.ZERO
var joy_pos: Vector2 = Vector2.ZERO
var joy_sent: Dictionary = {}   # direction action -> strength currently sent

var _canvas: Node2D
var _s: float = 1.0
var _active: bool = true
var _last_win: Vector2i = Vector2i.ZERO
var _mode_timer: float = 0.0


func _ready() -> void:
	layer = 128
	process_mode = Node.PROCESS_MODE_ALWAYS
	enabled = OS.has_feature("mobile") or OS.get_cmdline_user_args().has("--touch")
	if not enabled:
		set_process(false)
		set_process_input(false)
		return
	_canvas = Node2D.new()
	add_child(_canvas)
	_canvas.draw.connect(_draw_overlay)
	_update_layout()
	_set_mode(_detect_mode(), true)


func _process(delta: float) -> void:
	_apply_settings()
	if not _active:
		return
	var win := get_window().size
	if win != _last_win:
		_update_layout()
	_mode_timer += delta
	if _mode_timer >= 0.1:
		_mode_timer = 0.0
		var m := _detect_mode()
		if m != mode:
			_set_mode(m)


# ---------------------------------------------------------------- options (Options menu)

func _apply_settings() -> void:
	var d = SettingsManager.data
	if d == null:
		return
	# turning the controls off is ignored when no gamepad is connected, so nobody gets locked out
	var want: bool = d.touch_controls or Input.get_connected_joypads().is_empty()
	var op: float = clampf(d.touch_opacity, 0.0, 1.0)
	var sz: float = clampf(d.touch_size, 0.6, 1.4)
	if want != _active:
		_active = want
		visible = want
		if not want:
			_release_all()
		else:
			_build_buttons()
		_canvas.queue_redraw()
	if op != opacity:
		opacity = op
		_canvas.queue_redraw()
	if sz != _s:
		_s = sz
		_build_buttons()
		_canvas.queue_redraw()


# ---------------------------------------------------------------- mode / layout

func _detect_mode() -> Mode:
	var tree := get_tree()
	if tree.paused:
		return Mode.MENU
	if tree.get_first_node_in_group(&"playstate") != null:
		return Mode.GAME
	if tree.get_first_node_in_group(&"touch_walk") != null:
		return Mode.WALK
	return Mode.MENU


func _set_mode(m: Mode, force: bool = false) -> void:
	if m == mode and not force:
		return
	_release_all()
	mode = m
	# in the first-person level the camera needs real drag deltas, not emulated mouse clicks
	Input.emulate_mouse_from_touch = (mode != Mode.WALK)
	_build_buttons()
	_canvas.queue_redraw()


func _update_layout() -> void:
	var win := get_window()
	_last_win = win.size
	var wsz := Vector2(win.size)
	var base := Vector2(win.content_scale_size)
	if base.x <= 0.0 or base.y <= 0.0:
		base = wsz
	# the viewport only renders the 4:3 game area (the letterbox bars are outside of it),
	# so everything is laid out inside that area to stay visible
	full = Rect2(Vector2.ZERO, base)
	_build_buttons()
	if _canvas:
		_canvas.queue_redraw()


func _btn(id: String, center: Vector2, r: float, action: StringName, extra: Array = []) -> Dictionary:
	return {"id": id, "center": center, "r": r, "action": action, "extra": extra}


func _build_buttons() -> void:
	buttons.clear()
	var l := full.position.x
	var r := full.end.x
	var t := full.position.y
	var b := full.end.y
	var m := 18.0
	match mode:
		Mode.MENU:
			var c := Vector2(l + (BTN_R * _s) * 2.0 + 30.0 + m, b - (BTN_R * _s) * 2.0 - 30.0 - m)
			var d := (BTN_R * _s) * 1.7
			buttons.append(_btn("up", c + Vector2(0, -d), (BTN_R * _s), &"menu_up", [&"soul_up", &"ui_up"]))
			buttons.append(_btn("down", c + Vector2(0, d), (BTN_R * _s), &"menu_down", [&"soul_down", &"ui_down"]))
			buttons.append(_btn("left", c + Vector2(-d, 0), (BTN_R * _s), &"menu_left", [&"soul_left", &"ui_left"]))
			buttons.append(_btn("right", c + Vector2(d, 0), (BTN_R * _s), &"menu_right", [&"soul_right", &"ui_right"]))
			buttons.append(_btn("A", Vector2(r - (BTN_R * _s) - m, b - (BTN_R * _s) * 2.6 - m), (BTN_R * _s) * 1.1, &"menu_accept", [&"ui_accept"]))
			buttons.append(_btn("B", Vector2(r - (BTN_R * _s) * 3.2 - m, b - (BTN_R * _s) - m), (BTN_R * _s) * 1.1, &"menu_cancel", [&"ui_cancel"]))
		Mode.GAME:
			buttons.append(_btn("pause", Vector2(r - (34.0 * _s) - m, t + (34.0 * _s) + m), (34.0 * _s), &"pause"))
			# advances the dialogue boxes inside songs (they listen to menu_accept)
			buttons.append(_btn("A", Vector2(r - (34.0 * _s) - m, t + (34.0 * _s) * 3.4 + m), (34.0 * _s), &"menu_accept", [&"ui_accept"]))
		Mode.WALK:
			buttons.append(_btn("jump", Vector2(r - (BTN_R * _s) * 1.3 - m, b - (BTN_R * _s) * 1.5 - m), (BTN_R * _s) * 1.2, &"jumop"))
			buttons.append(_btn("run", Vector2(r - (BTN_R * _s) * 3.6 - m, b - (BTN_R * _s) * 1.0 - m), (BTN_R * _s) * 0.95, &"shift"))
			buttons.append(_btn("B", Vector2(r - (34.0 * _s) - m, t + (34.0 * _s) + m), (34.0 * _s), &"menu_cancel"))


# ---------------------------------------------------------------- input

func _input(event: InputEvent) -> void:
	if not _active:
		return
	if event is InputEventScreenTouch:
		if event.pressed:
			_touch_down(event.index, event.position)
		else:
			_touch_up(event.index)
	elif event is InputEventScreenDrag:
		_touch_move(event.index, event.position, event.relative)


func _hit_button(pos: Vector2) -> Dictionary:
	var best: Dictionary = {}
	var best_d: float = INF
	for bt in buttons:
		var d: float = pos.distance_to(bt["center"])
		# generous hit area so thumbs don't miss
		if d <= bt["r"] * 1.25 and d < best_d:
			best = bt
			best_d = d
	return best


func _lane_at(pos: Vector2) -> int:
	return clampi(int((pos.x - full.position.x) / full.size.x * 4.0), 0, 3)


func _touch_down(idx: int, pos: Vector2) -> void:
	var t := {"role": "", "btn": "", "lane": -1, "actions": []}
	var bt := _hit_button(pos)
	if not bt.is_empty():
		t["role"] = "btn"
		t["btn"] = bt["id"]
		t["actions"] = _actions_of(bt)
	elif mode == Mode.GAME:
		t["role"] = "lane"
		t["lane"] = _lane_at(pos)
		t["actions"] = [LANE_ACTIONS[t["lane"]]]
	elif mode == Mode.WALK:
		if joy_finger == -1 and pos.x < full.position.x + full.size.x * 0.45:
			t["role"] = "joy"
			joy_finger = idx
			joy_origin = pos
			joy_pos = pos
		else:
			t["role"] = "look"
	touches[idx] = t
	for a in t["actions"]:
		_hold(a)
	_canvas.queue_redraw()


func _touch_move(idx: int, pos: Vector2, rel: Vector2) -> void:
	if not touches.has(idx):
		return
	var t: Dictionary = touches[idx]
	match t["role"]:
		"lane":
			var lane := _lane_at(pos)
			if lane != t["lane"]:
				for a in t["actions"]:
					_unhold(a)
				t["lane"] = lane
				t["actions"] = [LANE_ACTIONS[lane]]
				for a in t["actions"]:
					_hold(a)
				_canvas.queue_redraw()
		"btn":
			var bt := _hit_button(pos)
			var id: String = bt.get("id", "")
			if id != t["btn"]:
				for a in t["actions"]:
					_unhold(a)
				t["btn"] = id
				t["actions"] = _actions_of(bt) if not bt.is_empty() else []
				for a in t["actions"]:
					_hold(a)
				_canvas.queue_redraw()
		"joy":
			joy_pos = pos
			_update_joy()
			_canvas.queue_redraw()
		"look":
			var ev := InputEventMouseMotion.new()
			ev.relative = rel * LOOK_SENSITIVITY
			ev.position = pos
			Input.parse_input_event(ev)


func _touch_up(idx: int) -> void:
	if not touches.has(idx):
		return
	var t: Dictionary = touches[idx]
	for a in t["actions"]:
		_unhold(a)
	if t["role"] == "joy":
		joy_finger = -1
		_clear_joy()
	touches.erase(idx)
	_canvas.queue_redraw()


func _actions_of(bt: Dictionary) -> Array:
	var out: Array = [bt["action"]]
	for a in bt["extra"]:
		if InputMap.has_action(a):
			out.append(a)
	return out


# ---------------------------------------------------------------- action plumbing

func _send(action: StringName, pressed: bool, strength: float = 1.0) -> void:
	if not InputMap.has_action(action):
		return
	var ev := InputEventAction.new()
	ev.action = action
	ev.pressed = pressed
	ev.strength = strength if pressed else 0.0
	Input.parse_input_event(ev)


func _hold(action: StringName) -> void:
	held[action] = held.get(action, 0) + 1
	if held[action] == 1:
		_send(action, true)


func _unhold(action: StringName) -> void:
	if not held.has(action):
		return
	held[action] -= 1
	if held[action] <= 0:
		held.erase(action)
		_send(action, false)


func _update_joy() -> void:
	var v := (joy_pos - joy_origin)
	var maxlen := 70.0
	if v.length() > maxlen:
		v = v.normalized() * maxlen
		joy_pos = joy_origin + v
	var n := v / maxlen
	var dirs := {
		&"menu_left": maxf(-n.x, 0.0), &"menu_right": maxf(n.x, 0.0),
		&"menu_up": maxf(-n.y, 0.0), &"menu_down": maxf(n.y, 0.0),
	}
	for a in dirs:
		var s: float = dirs[a]
		if s < 0.25:
			s = 0.0
		if s > 0.0:
			if absf(joy_sent.get(a, 0.0) - s) > 0.02:
				_send(a, true, s)
				joy_sent[a] = s
		elif joy_sent.has(a):
			_send(a, false)
			joy_sent.erase(a)


func _clear_joy() -> void:
	for a in joy_sent:
		_send(a, false)
	joy_sent.clear()


func _release_all() -> void:
	for a in held.keys():
		_send(a, false)
	held.clear()
	_clear_joy()
	touches.clear()
	joy_finger = -1


# ---------------------------------------------------------------- drawing

func _draw_overlay() -> void:
	if mode == Mode.GAME:
		_draw_lanes()
	for bt in buttons:
		_draw_button(bt)
	if mode == Mode.WALK and joy_finger != -1:
		_canvas.draw_circle(joy_origin, 70.0, Color(1, 1, 1, 0.10 * opacity * 2.0))
		_canvas.draw_arc(joy_origin, 70.0, 0, TAU, 40, Color(1, 1, 1, 0.5 * opacity), 3.0)
		_canvas.draw_circle(joy_pos, 30.0, Color(1, 1, 1, 0.55 * opacity))


func _lane_down(lane: int) -> bool:
	return held.get(LANE_ACTIONS[lane], 0) > 0


func _draw_lanes() -> void:
	if opacity <= 0.0:
		return
	var w := full.size.x / 4.0
	for i in 4:
		var rect := Rect2(full.position.x + w * i, full.position.y, w, full.size.y)
		var c: Color = LANE_COLORS[i]
		c.a = opacity * (0.55 if _lane_down(i) else 0.20)
		_canvas.draw_rect(rect, c, true)
		var edge := c.darkened(0.35)
		edge.a = opacity * 0.5
		_canvas.draw_rect(rect, edge, false, 2.0)


func _draw_button(bt: Dictionary) -> void:
	if opacity <= 0.0:
		return
	var c: Vector2 = bt["center"]
	var r: float = bt["r"]
	var down: bool = held.get(bt["action"], 0) > 0
	var fill := Color(1, 1, 1, opacity * (0.45 if down else 0.18))
	var line := Color(1, 1, 1, opacity * 0.85)
	_canvas.draw_circle(c, r, fill)
	_canvas.draw_arc(c, r, 0, TAU, 40, line, 3.0)
	match bt["id"]:
		"up": _arrow(c, 0.0, r, line)
		"right": _arrow(c, 90.0, r, line)
		"down": _arrow(c, 180.0, r, line)
		"left": _arrow(c, 270.0, r, line)
		"pause":
			_canvas.draw_rect(Rect2(c + Vector2(-10, -12), Vector2(7, 24)), line, true)
			_canvas.draw_rect(Rect2(c + Vector2(3, -12), Vector2(7, 24)), line, true)
		"jump": _arrow(c, 0.0, r * 1.1, line)
		"run":
			_arrow(c + Vector2(0, -8), 0.0, r * 0.7, line)
			_arrow(c + Vector2(0, 8), 0.0, r * 0.7, line)
		_:
			var f := ThemeDB.fallback_font
			var s := 34 if r > 40.0 else 26
			var sz := f.get_string_size(bt["id"], HORIZONTAL_ALIGNMENT_LEFT, -1, s)
			_canvas.draw_string(f, c + Vector2(-sz.x / 2.0, sz.y / 4.0), bt["id"], HORIZONTAL_ALIGNMENT_LEFT, -1, s, line)


func _arrow(c: Vector2, deg: float, r: float, col: Color) -> void:
	var k := r * 0.42
	var pts := PackedVector2Array([Vector2(0, -k), Vector2(k, k * 0.7), Vector2(-k, k * 0.7)])
	var rot := deg_to_rad(deg)
	for i in pts.size():
		pts[i] = c + pts[i].rotated(rot)
	_canvas.draw_colored_polygon(pts, col)
