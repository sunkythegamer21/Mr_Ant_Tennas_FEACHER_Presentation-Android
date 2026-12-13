extends NinePatchRect

signal exit

@onready var margin_container: MarginContainer = $MarginContainer
@onready var v_box_container: VBoxContainer = $MarginContainer/ScrollContainer/VBoxContainer
@onready var scroll_container: ScrollContainer = $MarginContainer/ScrollContainer
@onready var soul: AnimatedSprite2D = $soul
#@onready var soul: AnimatedSprite2D = $MarginContainer/ScrollContainer/soul
@onready var timer: Timer = $Timer

var parent_soul: Node2D

var soul_twn: Tween = null

enum VType {
	BOOL,
	FLOAT,
	INT,
	SUB_MENU,
	KEYBIND,
}

var MAX_SETTINGS_ON_SCREEN: int = 9

# the touch entries only make sense on phones / tablets
var options: Dictionary = _build_options()

func _build_options() -> Dictionary:
	var opts: Dictionary = OPTIONS.duplicate(true)
	if not (OS.has_feature("mobile") or OS.get_cmdline_user_args().has("--touch")):
		for k in ["Touch Controls", "Touch Opacity", "Touch Size"]:
			opts.erase(k)
	return opts

# if float min,max,step needed
const OPTIONS: Dictionary = {
	"Master Volume": {"type": VType.FLOAT, "key": "master_volume", "min": 0, "max": 1, "step": 0.05},
	"Music Volume": {"type": VType.FLOAT, "key": "music_volume", "min": 0, "max": 1, "step": 0.05},
	"SFX Volume": {"type": VType.FLOAT, "key": "sfx_volume", "min": 0, "max": 1, "step": 0.05},
	"Controls": {"type": VType.SUB_MENU},
	"Fullscreen": {"type": VType.BOOL, "key": "fullscreen"},
	"V Sync": {"type": VType.BOOL, "key": "vsync"},
	"Downscroll": {"type": VType.BOOL, "key": "downscroll"},
	"Ghost Tapping": {"type": VType.BOOL, "key": "ghost_tapping"},
	"Touch Controls": {"type": VType.BOOL, "key": "touch_controls"},
	"Touch Opacity": {"type": VType.FLOAT, "key": "touch_opacity", "min": 0, "max": 1, "step": 0.05},
	"Touch Size": {"type": VType.FLOAT, "key": "touch_size", "min": 0.6, "max": 1.4, "step": 0.1},
	
	#"UI Underlay": {"type": VType.FLOAT, "key": "underlay_opacity", "min": 0, "max": 1, "step": 0.01},
	"Fps Cap": {"type": VType.INT, "key": "fps_cap", "min": 60, "max": 3000, "step": 1},
	"Cap Fps": {"type": VType.BOOL, "key": "cap_fps"},
	"Show FPS": {"type": VType.BOOL, "key": "show_performance"},
	
	"Reset Save": {"type": VType.SUB_MENU},
	"Offset": {"type": VType.FLOAT, "key": "offset", "min": -1, "max": 1, "step": 0.001},
	"Offset Calibration": {"type": VType.SUB_MENU}
	
}

const KEY_BINDS: Dictionary = {
	"Note Left": {"type": VType.KEYBIND, "key": "note_left"},
	"Note Down": {"type": VType.KEYBIND, "key": "note_down"},
	"Note Up": {"type": VType.KEYBIND, "key": "note_up"},
	"Note Right": {"type": VType.KEYBIND, "key": "note_right"},
	"Pause": {"type": VType.KEYBIND, "key": "pause"},
	"Kill": {"type": VType.KEYBIND, "key": "kill"},
	"Volume Up": {"type": VType.KEYBIND, "key": "volume_up"},
	"Volume Down": {"type": VType.KEYBIND, "key": "volume_down"},
	"Mute": {"type": VType.KEYBIND, "key": "mute"},
	"Menu Left": {"type": VType.KEYBIND, "key": "menu_left"},
	"Menu Down": {"type": VType.KEYBIND, "key": "menu_down"},
	"Menu Up": {"type": VType.KEYBIND, "key": "menu_up"},
	"Menu Right": {"type": VType.KEYBIND, "key": "menu_right"},
}

func get_controller_binds() -> Dictionary:
	var copy = KEY_BINDS.duplicate(true)
	
	for key in copy.keys():
		if key == 'Volume Up' or key == 'Volume Down' or key == "Mute":
			copy.erase(key)
	
	return copy

var controller_mode: bool = false :
	set(v):
		controller_mode = v
		refresh_options(true)
		await get_tree().create_timer(0.01).timeout
		paint_selected(true)

var in_binds_menu: bool = false
var is_binding: bool = false : 
	set(v):
		is_binding = v
		if v:
			timer.start()
		else:
			timer.stop()

var label_settings: LabelSettings
var cur_scroll: int = 0
var cur_bind: int = 0

var _pressed_elapsed: float = 0.0

var _pressed_change_elapsed: float = 0.0
const change_rate: float = 1.0 / 24.0

var can_interact: bool = true

func _ready() -> void:
	
	label_settings = LabelSettings.new()
	label_settings.font = load("res://deltamod/deltamod/assets/fonts/default.fnt")
	label_settings.font_size = 24
	
	margin_container.size = size - (Vector2(26, 26) * 2)
	margin_container.size.y = (MAX_SETTINGS_ON_SCREEN) * (label_settings.font_size + v_box_container.get_theme_constant("separation") - 1)
	
	refresh_options()
	
	soul.visible = false
	
	call_deferred("change_sel")
	
	transition_soul_to_options_ui()

func refresh_options(in_place: bool = false):
	
	for child in v_box_container.get_children():
		child.queue_free()
		v_box_container.remove_child(child)
	
	
	
	var arr = options
	if in_binds_menu:
		if controller_mode:
			arr = get_controller_binds()
		else:
			arr = KEY_BINDS
	for option in arr.keys():
		create_option(option, arr.get(option))
	
	create_option("Back", {})
	
	if in_place:
		cur_scroll = mini(cur_scroll, arr.size() - 1)
	else:
		cur_scroll = 0
	
	await get_tree().process_frame
	
	change_sel()

func _input(event: InputEvent) -> void:
	
	if not can_interact:
		return
	
	if event is InputEventJoypadButton:
		if event.is_pressed() and not controller_mode:
			controller_mode = true
	elif event is InputEventJoypadMotion:
		if absf(event.axis_value) > 0.5 and not controller_mode:
			controller_mode = true
	elif event is InputEventKey:
		if event.is_pressed() and controller_mode:
			controller_mode = false
	
	if not is_binding:
		return
	
	if event is InputEventKey:
		if not event.is_pressed():
			return
			
		if event.keycode == KEY_DELETE:
			event.keycode = KEY_NONE
		
		var bind = KEY_BINDS.get(v_box_container.get_child(cur_scroll).get_child(0).text)['key']
		
		get_binds_node().get_child(cur_bind).text = format_bind(OS.get_keycode_string(event.keycode))
		SettingsManager.set_keybind(bind, event.keycode, cur_bind)
		SettingsManager.flush()
		SoundManager.scroll.play()
		
		paint_selected(true)
		
		set_is_binding(false)
	elif event is InputEventJoypadButton:
		if not event.is_pressed():
			return
		
		if event.button_index == JOY_BUTTON_GUIDE:
			event.button_index = JOY_BUTTON_INVALID
			
		var bind = KEY_BINDS.get(v_box_container.get_child(cur_scroll).get_child(0).text)['key']
		
		
		
		SettingsManager.set_controller_bind(bind, event.button_index, cur_bind)
		SettingsManager.flush()
		SoundManager.scroll.play()
		get_binds_node().get_child(cur_bind).text = format_bind(SettingsManager.translate_joy_bind(Global.current_controller, SettingsManager.get_controller_bind(bind)[cur_scroll]))

		paint_selected(true)
		
		set_is_binding(false)
	elif event is InputEventJoypadMotion:
		if event.axis == JoyAxis.JOY_AXIS_TRIGGER_LEFT or event.axis == JoyAxis.JOY_AXIS_TRIGGER_RIGHT:
			var bind = KEY_BINDS.get(v_box_container.get_child(cur_scroll).get_child(0).text)['key']
			
			SettingsManager.set_controller_bind(bind, event.axis + 100, cur_bind)
			SettingsManager.flush()
			SoundManager.scroll.play()
			
			get_binds_node().get_child(cur_bind).text = format_bind(SettingsManager.translate_joy_bind(Global.current_controller, SettingsManager.get_controller_bind(bind)[cur_scroll]))
			
			paint_selected(true)
			
			set_is_binding(false)


func set_is_binding(v: bool):
	await get_tree().create_timer(0.1).timeout
	is_binding = v

func _process(delta: float) -> void:
	
	
	if can_interact:
		if is_binding:
			get_binds_node()
			
			if Input.is_action_just_released("menu_cancel"):
				paint_selected(true)
				is_binding = false
		else:
			var axis = Global.get_input_axis_just_pressed("menu_up", "menu_down")
			if axis:
				_pressed_elapsed = 0.0
				_pressed_change_elapsed = 0.0
				change_sel(axis)
			
			var axis_horiz = Global.get_input_axis_just_pressed("menu_left", "menu_right")
			if axis_horiz:
				SoundManager.scroll.play()
				
				if in_binds_menu:
					change_bind(axis_horiz)
					
				else:
					var label = get_current_opt_label()
					if label:
						add_to_option(label, axis_horiz)
			
			if not in_binds_menu:
				var axis_horiz_held = Input.get_axis("menu_left", "menu_right")
				if axis_horiz_held:
					var label = get_current_opt_label()
					if label:
						_pressed_elapsed += delta
						_pressed_change_elapsed += delta
						if _pressed_elapsed > 0.5 and _pressed_change_elapsed >= change_rate:
							_pressed_change_elapsed = 0.0
							add_to_option(label, axis_horiz_held)
				
				if Input.is_action_just_released("menu_left") or Input.is_action_just_released("menu_right"):
					if _pressed_elapsed > 0.5:
						SoundManager.scroll.play()
					_pressed_elapsed = 0.0
					_pressed_change_elapsed = 0.0

			if Input.is_action_just_pressed("menu_accept"):
				pressed_option()
			
			if Input.is_action_just_released("menu_cancel"):
				pressed_back()


func create_option(title: String, opt_data: Dictionary):
	var hbox = HBoxContainer.new()
	hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	
	var title_label = Label.new()
	title_label.label_settings = label_settings
	title_label.text = title
	
	var opt_node: Control = null
	var opt_range: Range = null
	
	if opt_data.has("type") and opt_data.has("key"):
		match opt_data['type']:
			VType.KEYBIND:
				opt_node = HBoxContainer.new()
				var binds = get_binds_array(opt_data['key'])
				
				for bind in binds:
					var label = Label.new()
					label.label_settings = label_settings
					label.text = bind
					opt_node.add_child(label)
				
				opt_node.alignment = BoxContainer.ALIGNMENT_END
				opt_node.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				
			VType.INT, VType.FLOAT:
				opt_range = Range.new()
				add_child(opt_range)
				
				if opt_data.has("min"):
					opt_range.min_value = opt_data["min"]
				if opt_data.has("max"):
					opt_range.max_value = opt_data["max"]
				if opt_data.has("step"):
					opt_range.step = opt_data["step"]
				
				opt_range.value = SettingsManager.data.get(opt_data['key'])
				
				if opt_data['type'] == VType.INT:
					opt_range.set_meta(&"is_int", true)
		
		if not opt_node:
			opt_node = Label.new()
			opt_node.label_settings = label_settings
			opt_node.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			opt_node.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			opt_node.text = format_display_value(opt_data['key'])
	
	hbox.add_child(title_label)
	if opt_node:
		hbox.add_child(opt_node)
	
	if opt_range:
		opt_node.set_meta(&"range", opt_range)
		opt_range.value_changed.connect(func (v: float):
			if opt_range.has_meta(&"is_int"):
				SettingsManager.data.set(opt_data['key'], int(v))
				opt_node.text = format_display_value(opt_data['key'])
			else:
				SettingsManager.data.set(opt_data['key'], v)
				opt_node.text = format_display_value(opt_data['key'])
		)
	
	v_box_container.add_child(hbox)

func add_to_option(label: Label, axis: int):
	if label.has_meta(&"range"):
		var _range: Range = label.get_meta(&"range")
		if _range.has_meta(&'is_int'):
			_range.value += int(_range.step) * axis
		else:
			_range.value += _range.step * axis

func change_bind(diff: int = 0):
	if diff:
		SoundManager.scroll.play()
	
	paint_selected(false)
	
	cur_bind = wrapi(cur_bind + diff, 0, get_binds_node().get_child_count())
	
	paint_selected(true)
	

func change_sel(diff: int = 0):
	if diff:
		SoundManager.scroll.play()
	
	
	paint_selected(false)
	
	cur_scroll = wrapi(cur_scroll + diff, 0, get_options_dict().size() + 1)
	
	paint_selected(true)
	
	var text_size = label_settings.font_size + v_box_container.get_theme_constant("separation")
	
	scroll_container.scroll_vertical = maxi(0, (cur_scroll - ((MAX_SETTINGS_ON_SCREEN) / 2)) * (text_size))
	
	await get_tree().process_frame
	
	
	soul.visible = true
	# ?????????????????????????????????????????????????????????????????
	var next_soul_pos: Vector2
	var divide: float = 1.0
	var parent = get_parent()
	if parent is CanvasLayer:
		divide = parent.scale.y
	
	next_soul_pos.y = v_box_container.get_child(cur_scroll).get_global_transform_with_canvas().get_origin().y / divide + label_settings.font_size / (2.0 * divide)
	next_soul_pos.x = margin_container.position.x + soul.sprite_frames.get_frame_texture("default", 0).get_size().x / 4
	
	if soul_twn:
		soul_twn.kill()
	
	soul_twn = create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	soul_twn.tween_property(soul, "position:x", next_soul_pos.x, 0.2)
	soul_twn.tween_property(soul, "global_position:y", next_soul_pos.y, 0.2)

func transition_soul_to_options_ui() -> void:
	if not parent_soul:
		return
	
	var offset: Vector2 = Vector2.ZERO
	
	var scalor: float = 1.0
	if parent_soul.get_parent() is CanvasLayer:
		scalor = parent_soul.get_parent().scale.y
	
	offset = parent_soul.get_global_transform_with_canvas().get_origin() / scalor
	soul.global_position = offset

func transition_soul_to_parent_position() -> Signal:

	var scalor: float = 1.0
	if parent_soul.get_parent() is CanvasLayer:
		scalor = parent_soul.get_parent().scale.y
		
	var offset: Vector2 = Vector2.ZERO
	
	offset = parent_soul.get_global_transform_with_canvas().get_origin() / scalor
	
	var twn = create_tween()
	return twn.tween_property(soul, "global_position", offset, 0.07).finished

func pressed_back():
	if in_binds_menu:
		in_binds_menu = false
		refresh_options()
		SoundManager.scroll.play()
		return
	can_interact = false
	$exit_snd.play()
	if parent_soul:
		await transition_soul_to_parent_position()
	
	queue_free()

func pressed_option():
	
	if cur_scroll > get_options_dict().size() - 1:
		pressed_back()
		return
	
	if in_binds_menu:
		change_bind()
		is_binding = true
		
		return
	var label = v_box_container.get_child(cur_scroll).get_child(0)
	var opt_data = options.get(label.text)
	match opt_data['type']:
		VType.BOOL:
			SettingsManager.data.set(opt_data['key'], not SettingsManager.data.get(opt_data["key"]))
			v_box_container.get_child(cur_scroll).get_child(1).text = format_display_value(opt_data['key'])
			SettingsManager.flush()
			SettingsManager.load_values()
		VType.SUB_MENU:
			match options.keys()[cur_scroll]:
				"Controls":
					SoundManager.scroll.play()
					in_binds_menu = true
					refresh_options()
				"Offset Calibration":
					SoundManager.music.stop()
					Global.change_scene_to(DeltaConstants.OFFSET_CALIBRATION_SCENE)
					can_interact = false
				"Reset Save":
					DeltaruneSave.clear_all_flags()
					SaveManager.clear_save()
					GameManager.song_scene = ''
					Global.change_scene_to("res://deltamod/splash_screen/mama_splash_scene.tscn")
					
					

func paint_selected(active: bool):
	var col = Color.WHITE if not active else Color.YELLOW
	if not in_binds_menu:
		v_box_container.get_child(cur_scroll).modulate = col
	else:
		var object = v_box_container.get_child(cur_scroll)
		object.get_child(0).modulate = col
		if object.get_child_count() > 1:
			cur_bind = min(cur_bind, object.get_child(1).get_child_count() - 1)
			object.get_child(1).get_child(cur_bind).modulate = col
		
		
func _exit_tree() -> void:

	SettingsManager.flush()
	SettingsManager.load_values()
	SettingsManager.load_keybinds()
	exit.emit()

func format_display_value(key: String) -> String:
	if in_binds_menu:
		return get_bind_string(key)
	
	var v = SettingsManager.data.get(key)
	
	if key == 'offset':
		return str(int(v * 1000))
	if v is float:
		return str(roundi(v * 100)) + '%'
	if v is bool:
		return "ON" if v else "OFF"
	
	return str(v)

func get_bind_string(action: String):
	var strings: PackedStringArray
	
	if not controller_mode:
		var keycodes: Array = SettingsManager.get_keybind(action)
		for keycode in keycodes:
			var bind = OS.get_keycode_string(keycode)
			match bind:
				"Backspace":
					bind = "Bckspc"
				"Escape":
					bind = "Esc"
			strings.append(bind)
	else:
		var actions: Array = SettingsManager.get_controller_bind(action)
		for _action in actions:
			strings.append(SettingsManager.translate_joy_bind(-1, _action))
	
	return ",".join(strings)

func get_binds_array(action: String) -> PackedStringArray:
	var strings: PackedStringArray
	
	if not controller_mode:
		var keycodes: Array = SettingsManager.get_keybind(action)
		for keycode in keycodes:
			var bind = format_bind(OS.get_keycode_string(keycode))

			strings.append(bind)
	else:
		var actions: Array = SettingsManager.get_controller_bind(action)
		for _action in actions:
			strings.append(SettingsManager.translate_joy_bind(-1, _action))
	
	return strings

func format_bind(bind: String) -> String:
	if bind.is_empty() or bind == '?':
		return "None"
	match bind:
		"Backspace":
			bind = "Bckspc"
		"Escape":
			bind = "Esc"
	return bind

func get_options_dict() -> Dictionary:
	if not in_binds_menu:
		return options
	if controller_mode:
		return get_controller_binds()
	
	return KEY_BINDS

func get_binds_node() -> Control:
	return v_box_container.get_child(cur_scroll).get_child(1)
	
func get_current_opt_label() -> Label:
	if v_box_container.get_child(cur_scroll).get_child_count() < 2:
		return null
	return v_box_container.get_child(cur_scroll).get_child(1) as Label


func _on_timer_timeout() -> void:
	if in_binds_menu and is_binding:
		var a = get_binds_node().get_child(cur_bind).modulate.a
		get_binds_node().get_child(cur_bind).modulate.a = 1.0 if a < 0.1 else 0.0
	
