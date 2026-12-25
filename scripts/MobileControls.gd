extends CanvasLayer
class_name MobileControls

signal mobile_toggled(enabled: bool)
signal switch_mode_requested()

var enabled: bool = false
var context_mode: String = "foot" # "foot", "flight", "car", "drone"

# Analog & button states read by PlayerController / VehicleController
var move_vec: Vector2 = Vector2.ZERO
var _look_delta: Vector2 = Vector2.ZERO

var btn_jump_just: bool = false
var btn_sprint_toggle: bool = false
var btn_flight_just: bool = false
var btn_interact_just: bool = false

var btn_up_held: bool = false
var btn_down_held: bool = false
var btn_gas_held: bool = false
var btn_brake_held: bool = false
var btn_boost_held: bool = false

var _root: Control
var _joy_area: Control
var _joy_center: Vector2 = Vector2(115, 115)
var _joy_radius: float = 78.0
var _joy_knob: Vector2 = Vector2.ZERO
var _joy_touch_id: int = -1
var _joy_mouse_dragging: bool = false

var _look_touch_id: int = -1
var _btn_a: Button # Primary action (ПРЫЖОК / ВВЕРХ / ГАЗ)
var _btn_b: Button # Secondary (БЕГ / ВНИЗ / ТОРМОЗ)
var _btn_c: Button # Tertiary (ПОЛЁТ / БУСТ / БУСТ)
var _btn_d: Button # Interact (СЕСТЬ / ПОСАДКА / ВЫЙТИ)

func _ready() -> void:
	_build_touch_ui()
	set_mobile_enabled(DisplayServer.is_touchscreen_available())

func set_mobile_enabled(on: bool) -> void:
	enabled = on
	if _root != null:
		_root.visible = on
	if not on:
		_reset_inputs()
	mobile_toggled.emit(on)

func _reset_inputs() -> void:
	move_vec = Vector2.ZERO
	_look_delta = Vector2.ZERO
	_joy_knob = Vector2.ZERO
	_joy_touch_id = -1
	_joy_mouse_dragging = false
	_look_touch_id = -1
	btn_up_held = false
	btn_down_held = false
	btn_gas_held = false
	btn_brake_held = false
	btn_boost_held = false

func consume_look_delta() -> Vector2:
	var d := _look_delta
	_look_delta = Vector2.ZERO
	return d

func consume_jump() -> bool:
	var v := btn_jump_just
	btn_jump_just = false
	return v

func consume_flight() -> bool:
	var v := btn_flight_just
	btn_flight_just = false
	return v

func consume_interact() -> bool:
	var v := btn_interact_just
	btn_interact_just = false
	return v

func set_context(ctx: String, can_enter_car: bool = false) -> void:
	context_mode = ctx
	if _btn_a == null:
		return
	match ctx:
		"foot":
			_btn_a.text = "ПРЫЖОК"
			_btn_b.text = "БЕГ: ВКЛ" if btn_sprint_toggle else "БЕГ"
			_btn_c.text = "ПОЛЁТ"
			_btn_d.text = "СЕСТЬ"
			_btn_d.modulate = Color(0.45, 1.0, 0.55, 1.0) if can_enter_car else Color(1.0, 1.0, 1.0, 0.45)
		"flight":
			_btn_a.text = "ВВЕРХ"
			_btn_b.text = "ВНИЗ"
			_btn_c.text = "БУСТ"
			_btn_d.text = "ПОСАДКА"
			_btn_d.modulate = Color(0.55, 0.88, 1.0, 1.0)
		"car":
			_btn_a.text = "ГАЗ"
			_btn_b.text = "ТОРМОЗ"
			_btn_c.text = "БУСТ"
			_btn_d.text = "ВЫЙТИ"
			_btn_d.modulate = Color(1.0, 0.65, 0.45, 1.0)
		"drone":
			_btn_a.text = "ВВЕРХ"
			_btn_b.text = "ВНИЗ"
			_btn_c.text = "БУСТ"
			_btn_d.text = "ПЕРСОНАЖ"
			_btn_d.modulate = Color(0.95, 0.85, 0.45, 1.0)

func _make_btn_style(bg: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = Color(0.65, 0.80, 0.98, 0.55)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(24)
	return sb

func _build_touch_ui() -> void:
	_root = Control.new()
	_root.name = "MobileRoot"
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	# 1. Left-thumb virtual joystick container (bottom-left)
	_joy_area = Control.new()
	_joy_area.name = "VirtualJoystick"
	_joy_area.anchor_left = 0.0
	_joy_area.anchor_top = 1.0
	_joy_area.anchor_right = 0.0
	_joy_area.anchor_bottom = 1.0
	_joy_area.offset_left = 24
	_joy_area.offset_top = -260
	_joy_area.offset_right = 254
	_joy_area.offset_bottom = -30
	_joy_area.mouse_filter = Control.MOUSE_FILTER_STOP
	_joy_area.draw.connect(_draw_joystick)
	_joy_area.gui_input.connect(_on_joystick_gui_input)
	_root.add_child(_joy_area)

	# 2. Right-side context-aware action buttons (2x2 grid, bottom-right)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.anchor_left = 1.0
	grid.anchor_top = 1.0
	grid.anchor_right = 1.0
	grid.anchor_bottom = 1.0
	grid.offset_left = -258
	grid.offset_top = -214
	grid.offset_right = -20
	grid.offset_bottom = -30
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	_root.add_child(grid)

	_btn_c = _create_touch_btn("ПОЛЁТ", Color(0.10, 0.24, 0.42, 0.72))
	_btn_d = _create_touch_btn("СЕСТЬ", Color(0.12, 0.34, 0.22, 0.72))
	_btn_b = _create_touch_btn("БЕГ", Color(0.16, 0.18, 0.24, 0.72))
	_btn_a = _create_touch_btn("ПРЫЖОК", Color(0.16, 0.32, 0.52, 0.78))

	grid.add_child(_btn_c)
	grid.add_child(_btn_d)
	grid.add_child(_btn_b)
	grid.add_child(_btn_a)

	# Button press / release hooks
	_btn_a.button_down.connect(func():
		if context_mode == "foot":
			btn_jump_just = true
		elif context_mode == "flight" or context_mode == "drone":
			btn_up_held = true
		elif context_mode == "car":
			btn_gas_held = true
	)
	_btn_a.button_up.connect(func():
		btn_up_held = false
		btn_gas_held = false
	)

	_btn_b.button_down.connect(func():
		if context_mode == "foot":
			btn_sprint_toggle = not btn_sprint_toggle
			set_context("foot")
		elif context_mode == "flight" or context_mode == "drone":
			btn_down_held = true
		elif context_mode == "car":
			btn_brake_held = true
	)
	_btn_b.button_up.connect(func():
		btn_down_held = false
		btn_brake_held = false
	)

	_btn_c.button_down.connect(func():
		if context_mode == "foot":
			btn_flight_just = true
		else:
			btn_boost_held = true
	)
	_btn_c.button_up.connect(func():
		btn_boost_held = false
	)

	_btn_d.button_down.connect(func():
		if context_mode == "flight":
			btn_flight_just = true
		elif context_mode == "drone":
			switch_mode_requested.emit()
		else:
			btn_interact_just = true
	)

func _create_touch_btn(label: String, bg: Color) -> Button:
	var b := Button.new()
	b.text = label
	b.custom_minimum_size = Vector2(112, 82)
	b.add_theme_font_size_override("font_size", 15)
	b.add_theme_stylebox_override("normal", _make_btn_style(bg))
	b.add_theme_stylebox_override("hover", _make_btn_style(bg.lightened(0.12)))
	b.add_theme_stylebox_override("pressed", _make_btn_style(bg.lightened(0.28)))
	b.focus_mode = Control.FOCUS_NONE
	return b

func _draw_joystick() -> void:
	var c := _joy_center
	_joy_area.draw_circle(c, _joy_radius, Color(0.08, 0.12, 0.18, 0.55))
	_joy_area.draw_arc(c, _joy_radius, 0.0, TAU, 40, Color(0.65, 0.82, 1.0, 0.65), 2.5)
	_joy_area.draw_circle(c + _joy_knob, 30.0, Color(0.35, 0.68, 1.0, 0.78))
	_joy_area.draw_arc(c + _joy_knob, 30.0, 0.0, TAU, 28, Color(0.92, 0.96, 1.0, 0.85), 2.0)

func _update_joy(local_pos: Vector2) -> void:
	var delta := local_pos - _joy_center
	if delta.length() > _joy_radius:
		delta = delta.normalized() * _joy_radius
	_joy_knob = delta
	move_vec = delta / _joy_radius
	_joy_area.queue_redraw()

func _on_joystick_gui_input(event: InputEvent) -> void:
	if not enabled:
		return
	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed and _joy_touch_id == -1:
			_joy_touch_id = st.index
			_update_joy(st.position)
		elif not st.pressed and st.index == _joy_touch_id:
			_joy_touch_id = -1
			_joy_knob = Vector2.ZERO
			move_vec = Vector2.ZERO
			_joy_area.queue_redraw()
	elif event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		if sd.index == _joy_touch_id:
			_update_joy(sd.position)
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_joy_mouse_dragging = mb.pressed
			if mb.pressed:
				_update_joy(mb.position)
			else:
				_joy_knob = Vector2.ZERO
				move_vec = Vector2.ZERO
				_joy_area.queue_redraw()
	elif event is InputEventMouseMotion and _joy_mouse_dragging:
		_update_joy((event as InputEventMouseMotion).position)

func _unhandled_input(event: InputEvent) -> void:
	if not enabled:
		return
	var vp_w := get_viewport().get_visible_rect().size.x
	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed and st.position.x > vp_w * 0.40 and _look_touch_id == -1:
			_look_touch_id = st.index
		elif not st.pressed and st.index == _look_touch_id:
			_look_touch_id = -1
	elif event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		if sd.index == _look_touch_id:
			_look_delta += sd.relative
