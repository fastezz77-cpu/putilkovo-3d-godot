extends CanvasLayer
class_name HUD

@export var world_manager_path: NodePath
@export var time_manager_path: NodePath
@export var weather_manager_path: NodePath
@export var camera_path: NodePath
@export var player_path: NodePath
@export var car_manager_path: NodePath
@export var mobile_controls_path: NodePath
@export var world_environment_path: NodePath
@export var sun_light_path: NodePath

var _world_mgr: WorldManager
var _time_mgr: TimeOfDayManager
var _weather_mgr: WeatherManager
var _cam: CameraController
var _player: PlayerController
var _car_mgr: CarManager
var _mobile: MobileControls
var _world_env: WorldEnvironment
var _sun: DirectionalLight3D

var _player_mode: bool = true

var _fps_label: Label
var _mode_badge: Label
var _mode_btn: Button
var _mobile_btn: Button
var _car_prompt_panel: PanelContainer
var _car_prompt_label: Label
var _hint_panel: PanelContainer

var _stats_panel: PanelContainer
var _stats_label: Label
var _menu_panel: PanelContainer
var _toggle_menu_btn: Button

var _time_value_label: Label
var _time_slider: HSlider
var _updating_time_ui: bool = false

var _stats_visible: bool = false
var _stats_timer: float = 0.0

func _ready() -> void:
	_world_mgr = get_node_or_null(world_manager_path) as WorldManager
	_time_mgr = get_node_or_null(time_manager_path) as TimeOfDayManager
	_weather_mgr = get_node_or_null(weather_manager_path) as WeatherManager
	_cam = get_node_or_null(camera_path) as CameraController
	_player = get_node_or_null(player_path) as PlayerController
	_car_mgr = get_node_or_null(car_manager_path) as CarManager
	_mobile = get_node_or_null(mobile_controls_path) as MobileControls
	_world_env = get_node_or_null(world_environment_path) as WorldEnvironment
	_sun = get_node_or_null(sun_light_path) as DirectionalLight3D

	if not OS.has_feature("web"):
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	_apply_fsr2(true, 0.82)

	_build_ui()
	_set_camera_mode(true)

	# Auto-collapse right panel on mobile / narrow viewports so gameplay is unobstructed
	if DisplayServer.is_touchscreen_available() or get_viewport().get_visible_rect().size.x < 1050:
		_menu_panel.visible = false
		_toggle_menu_btn.text = "Меню [H]"

	if _time_mgr != null:
		_time_mgr.time_changed.connect(_on_time_changed)
	if _world_mgr != null:
		_world_mgr.scene_loaded.connect(_on_scene_loaded)
	if _mobile != null:
		_mobile.switch_mode_requested.connect(func(): _set_camera_mode(true))
		_mobile.mobile_toggled.connect(_on_mobile_toggled)
		_on_mobile_toggled(_mobile.enabled)

func _on_mobile_toggled(on: bool) -> void:
	if _mobile_btn != null:
		_mobile_btn.text = "Моб. управление: ВКЛ" if on else "Моб. управление: ВЫКЛ"
	if _hint_panel != null:
		_hint_panel.visible = not on

func _set_camera_mode(use_player: bool) -> void:
	if not use_player and _car_mgr != null and _car_mgr.active_car != null:
		_car_mgr.exit_current_car()
	_player_mode = use_player
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if _player != null:
		_player.set_active(use_player)
	if _cam != null:
		if not use_player and _player != null:
			_cam.teleport_to(_player.global_position + Vector3(0.0, 12.0, 14.0), _player.global_position + Vector3(0.0, 2.0, 0.0))
		_cam.set_active(not use_player)
	if _mode_btn != null:
		_mode_btn.text = "Режим: Персонаж (3-е лицо) [V]" if use_player else "Режим: Свободный дрон [V]"
	if _mobile != null:
		_mobile.set_context("foot" if use_player else "drone")

func _apply_fsr2(enable: bool, scale_val: float) -> void:
	var vp := get_viewport()
	if vp == null:
		return
	if enable and scale_val < 0.99 and not OS.has_feature("web"):
		vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2
		vp.scaling_3d_scale = clampf(scale_val, 0.5, 1.0)
		vp.msaa_3d = Viewport.MSAA_DISABLED
	else:
		vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
		vp.scaling_3d_scale = clampf(scale_val, 0.5, 1.0)

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_menu"):
		_toggle_menu()
	elif event.is_action_pressed("toggle_camera_mode"):
		_set_camera_mode(not _player_mode)
	elif event.is_action_pressed("toggle_stats"):
		_stats_visible = not _stats_visible
		if _stats_panel != null:
			_stats_panel.visible = _stats_visible

func _process(delta: float) -> void:
	# Update car interaction prompt every frame
	if _car_prompt_panel != null:
		if _car_mgr != null and _car_mgr.active_car != null:
			var kmh := int(round(absf(_car_mgr.active_car.current_speed) * 3.6))
			_car_prompt_label.text = "%s  •  %d км/ч  •  [E] Выйти" % [_car_mgr.active_car.car_display_name, kmh]
			_car_prompt_panel.visible = true
		elif _player_mode and _player != null and _player.nearby_car != null:
			_car_prompt_label.text = "[E] Сесть в авто: %s" % _player.nearby_car.car_display_name
			_car_prompt_panel.visible = true
		else:
			_car_prompt_panel.visible = false

	_stats_timer += delta
	if _stats_timer < 0.2:
		return
	_stats_timer = 0.0

	var fps := Engine.get_frames_per_second()
	var frame_ms := 1000.0 / maxf(float(fps), 1.0)
	if _fps_label != null:
		_fps_label.text = "FPS: %d  |  %.1f мс" % [fps, frame_ms]
		if fps >= 90:
			_fps_label.add_theme_color_override("font_color", Color(0.29, 0.92, 0.52))
		elif fps >= 50:
			_fps_label.add_theme_color_override("font_color", Color(0.98, 0.84, 0.14))
		else:
			_fps_label.add_theme_color_override("font_color", Color(0.97, 0.44, 0.44))

	if _mode_badge != null:
		if _car_mgr != null and _car_mgr.active_car != null:
			_mode_badge.text = "ЗА РУЛЁМ"
			_mode_badge.add_theme_color_override("font_color", Color(1.0, 0.65, 0.30))
		elif _player_mode:
			if _player != null and _player.is_flying:
				_mode_badge.text = "ПОЛЁТ [F]"
				_mode_badge.add_theme_color_override("font_color", Color(0.35, 0.85, 1.0))
			else:
				_mode_badge.text = "ПЕРСОНАЖ"
				_mode_badge.add_theme_color_override("font_color", Color(0.75, 0.95, 0.80))
		else:
			_mode_badge.text = "ДРОН [V]"
			_mode_badge.add_theme_color_override("font_color", Color(1.0, 0.80, 0.40))

	if _stats_visible and _stats_label != null:
		var draws := int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		var prims := int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
		var vram_mb := Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / (1024.0 * 1024.0)
		var ram_mb := Performance.get_monitor(Performance.MEMORY_STATIC) / (1024.0 * 1024.0)
		var pos := _player.global_position if (_player_mode and _player != null) else (_cam.global_position if _cam != null else Vector3.ZERO)
		if _car_mgr != null and _car_mgr.active_car != null:
			pos = _car_mgr.active_car.global_position
		var mm_cnt := _world_mgr.batched_multimesh_count if _world_mgr != null else 0
		var mm_inst := _world_mgr.batched_instance_count if _world_mgr != null else 0
		var occ_cnt := _world_mgr.occluder_box_count if _world_mgr != null else 0
		_stats_label.text = "Draw Calls: %d  |  Примитивы: %d\nMultiMesh: %d батчей (%d объектов)\nОкклюдеры: %d зданий\nVRAM: %.1f МБ  |  RAM: %.1f МБ\nПозиция: (%.0f, %.0f, %.0f)" % [
			draws, prims, mm_cnt, mm_inst, occ_cnt, vram_mb, ram_mb, pos.x, pos.y, pos.z
		]

func _make_panel_style(bg: Color = Color(0.07, 0.09, 0.13, 0.86)) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = Color(0.28, 0.36, 0.48, 0.55)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(8)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	return sb

func _build_ui() -> void:
	# 1. Top-left FPS + Mode badge
	var top_left := VBoxContainer.new()
	top_left.position = Vector2(14, 14)
	top_left.add_theme_constant_override("separation", 6)
	add_child(top_left)

	var fps_panel := PanelContainer.new()
	fps_panel.add_theme_stylebox_override("panel", _make_panel_style(Color(0.05, 0.07, 0.10, 0.88)))
	top_left.add_child(fps_panel)

	var fps_hbox := HBoxContainer.new()
	fps_hbox.add_theme_constant_override("separation", 10)
	fps_panel.add_child(fps_hbox)

	_fps_label = Label.new()
	_fps_label.text = "FPS: --  |  -- мс"
	_fps_label.add_theme_font_size_override("font_size", 16)
	fps_hbox.add_child(_fps_label)

	_mode_badge = Label.new()
	_mode_badge.text = "ПЕРСОНАЖ"
	_mode_badge.add_theme_font_size_override("font_size", 13)
	fps_hbox.add_child(_mode_badge)

	var stats_btn := Button.new()
	stats_btn.text = "F3"
	stats_btn.pressed.connect(func():
		_stats_visible = not _stats_visible
		_stats_panel.visible = _stats_visible
	)
	fps_hbox.add_child(stats_btn)

	_stats_panel = PanelContainer.new()
	_stats_panel.add_theme_stylebox_override("panel", _make_panel_style(Color(0.05, 0.07, 0.10, 0.84)))
	_stats_panel.visible = false
	top_left.add_child(_stats_panel)

	_stats_label = Label.new()
	_stats_label.add_theme_font_size_override("font_size", 12)
	_stats_label.add_theme_color_override("font_color", Color(0.84, 0.89, 0.96))
	_stats_panel.add_child(_stats_label)

	# 2. Top-center car interaction / speedometer prompt
	_car_prompt_panel = PanelContainer.new()
	_car_prompt_panel.add_theme_stylebox_override("panel", _make_panel_style(Color(0.06, 0.12, 0.18, 0.90)))
	_car_prompt_panel.anchor_left = 0.5
	_car_prompt_panel.anchor_right = 0.5
	_car_prompt_panel.offset_left = -190
	_car_prompt_panel.offset_right = 190
	_car_prompt_panel.offset_top = 14
	_car_prompt_panel.offset_bottom = 52
	_car_prompt_panel.visible = false
	add_child(_car_prompt_panel)

	_car_prompt_label = Label.new()
	_car_prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_car_prompt_label.add_theme_font_size_override("font_size", 15)
	_car_prompt_label.add_theme_color_override("font_color", Color(0.45, 0.96, 0.62))
	_car_prompt_panel.add_child(_car_prompt_label)

	# 3. Top-right toggle menu button
	_toggle_menu_btn = Button.new()
	_toggle_menu_btn.text = "Скрыть меню [H]"
	_toggle_menu_btn.anchor_left = 1.0
	_toggle_menu_btn.anchor_right = 1.0
	_toggle_menu_btn.offset_left = -168
	_toggle_menu_btn.offset_right = -14
	_toggle_menu_btn.offset_top = 14
	_toggle_menu_btn.offset_bottom = 44
	_toggle_menu_btn.pressed.connect(_toggle_menu)
	add_child(_toggle_menu_btn)

	# 4. Right-side collapsible control panel
	_menu_panel = PanelContainer.new()
	_menu_panel.add_theme_stylebox_override("panel", _make_panel_style())
	_menu_panel.anchor_left = 1.0
	_menu_panel.anchor_right = 1.0
	_menu_panel.anchor_top = 0.0
	_menu_panel.anchor_bottom = 1.0
	_menu_panel.offset_left = -356
	_menu_panel.offset_right = -14
	_menu_panel.offset_top = 52
	_menu_panel.offset_bottom = -14
	add_child(_menu_panel)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_menu_panel.add_child(scroll)

	var root_vb := VBoxContainer.new()
	root_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root_vb.add_theme_constant_override("separation", 8)
	scroll.add_child(root_vb)

	# --- CAMERA & MOBILE CONTROLS ---
	_mode_btn = Button.new()
	_mode_btn.text = "Режим: Персонаж (3-е лицо) [V]"
	_mode_btn.pressed.connect(func(): _set_camera_mode(not _player_mode))
	root_vb.add_child(_mode_btn)

	_mobile_btn = Button.new()
	_mobile_btn.text = "Моб. управление: ВЫКЛ"
	_mobile_btn.pressed.connect(func():
		if _mobile != null:
			_mobile.set_mobile_enabled(not _mobile.enabled)
	)
	root_vb.add_child(_mobile_btn)

	# --- TIME OF DAY ---
	_add_section_header(root_vb, "ВРЕМЯ СУТОК")

	var time_row := HBoxContainer.new()
	root_vb.add_child(time_row)
	var tl := Label.new()
	tl.text = "Время:"
	time_row.add_child(tl)
	_time_value_label = Label.new()
	_time_value_label.text = "13:30"
	_time_value_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_time_value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	time_row.add_child(_time_value_label)

	_time_slider = HSlider.new()
	_time_slider.min_value = 0.0
	_time_slider.max_value = 24.0
	_time_slider.step = 0.05
	_time_slider.value = 13.5
	_time_slider.value_changed.connect(func(v: float):
		if _updating_time_ui:
			return
		if _time_mgr != null:
			_time_mgr.set_time(v)
	)
	root_vb.add_child(_time_slider)

	var time_grid := GridContainer.new()
	time_grid.columns = 3
	time_grid.add_theme_constant_override("h_separation", 4)
	time_grid.add_theme_constant_override("v_separation", 4)
	root_vb.add_child(time_grid)

	for tp in [["Рассвет", 6.0], ["Утро", 9.0], ["День", 13.5], ["Закат", 19.5], ["Сумерки", 21.0], ["Ночь", 23.5]]:
		var b := Button.new()
		b.text = tp[0]
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var h: float = tp[1]
		b.pressed.connect(func():
			if _time_mgr != null:
				_time_mgr.set_time(h)
		)
		time_grid.add_child(b)

	var cycle_cb := CheckBox.new()
	cycle_cb.text = "Авто-смена времени суток"
	cycle_cb.toggled.connect(func(on: bool):
		if _time_mgr != null:
			_time_mgr.auto_cycle = on
	)
	root_vb.add_child(cycle_cb)

	var spd_lbl := Label.new()
	spd_lbl.text = "Скорость цикла: 10x"
	spd_lbl.add_theme_font_size_override("font_size", 12)
	root_vb.add_child(spd_lbl)

	var spd_slider := HSlider.new()
	spd_slider.min_value = 1.0
	spd_slider.max_value = 60.0
	spd_slider.step = 1.0
	spd_slider.value = 10.0
	spd_slider.value_changed.connect(func(v: float):
		spd_lbl.text = "Скорость цикла: %dx" % int(v)
		if _time_mgr != null:
			_time_mgr.cycle_speed = v
	)
	root_vb.add_child(spd_slider)

	# --- WEATHER ---
	_add_section_header(root_vb, "ПОГОДА")

	var weather_grid := GridContainer.new()
	weather_grid.columns = 3
	weather_grid.add_theme_constant_override("h_separation", 4)
	weather_grid.add_theme_constant_override("v_separation", 4)
	root_vb.add_child(weather_grid)

	for wp in [
		["Ясно", WeatherManager.WeatherType.CLEAR],
		["Облачно", WeatherManager.WeatherType.CLOUDY],
		["Туман", WeatherManager.WeatherType.FOG],
		["Дождь", WeatherManager.WeatherType.RAIN],
		["Гроза", WeatherManager.WeatherType.STORM],
		["Снег", WeatherManager.WeatherType.SNOW],
	]:
		var b := Button.new()
		b.text = wp[0]
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var wt: WeatherManager.WeatherType = wp[1]
		b.pressed.connect(func():
			if _weather_mgr != null:
				_weather_mgr.set_weather(wt)
		)
		weather_grid.add_child(b)

	var fog_lbl := Label.new()
	fog_lbl.text = "Доп. туман: 0%"
	fog_lbl.add_theme_font_size_override("font_size", 12)
	root_vb.add_child(fog_lbl)

	var fog_slider := HSlider.new()
	fog_slider.min_value = 0.0
	fog_slider.max_value = 1.0
	fog_slider.step = 0.02
	fog_slider.value = 0.0
	fog_slider.value_changed.connect(func(v: float):
		fog_lbl.text = "Доп. туман: %d%%" % int(round(v * 100.0))
		if _weather_mgr != null:
			_weather_mgr.set_manual_fog_boost(v)
	)
	root_vb.add_child(fog_slider)

	# --- GRAPHICS & 100+ FPS ---
	_add_section_header(root_vb, "ГРАФИКА И 100+ FPS")

	var gfx_grid := GridContainer.new()
	gfx_grid.columns = 4
	gfx_grid.add_theme_constant_override("h_separation", 4)
	root_vb.add_child(gfx_grid)

	var view_dist_lbl := Label.new()
	view_dist_lbl.text = "Дальность прорисовки: 1800 м"
	view_dist_lbl.add_theme_font_size_override("font_size", 12)

	var view_dist_slider := HSlider.new()
	view_dist_slider.min_value = 700.0
	view_dist_slider.max_value = 4000.0
	view_dist_slider.step = 100.0
	view_dist_slider.value = 1800.0
	view_dist_slider.value_changed.connect(func(v: float):
		view_dist_lbl.text = "Дальность прорисовки: %d м" % int(v)
		if _cam != null:
			_cam.far = v
		if _player != null:
			_player.set_camera_far(v)
		if _car_mgr != null:
			_car_mgr.set_camera_far(v)
	)

	var fsr_cb := CheckBox.new()
	fsr_cb.text = "AMD FSR 2.2 (апскейл + AA)"
	fsr_cb.button_pressed = true

	var scale_lbl := Label.new()
	scale_lbl.text = "Масштаб рендера: 82%"
	scale_lbl.add_theme_font_size_override("font_size", 12)

	var scale_slider := HSlider.new()
	scale_slider.min_value = 0.50
	scale_slider.max_value = 1.00
	scale_slider.step = 0.02
	scale_slider.value = 0.82
	scale_slider.value_changed.connect(func(v: float):
		scale_lbl.text = "Масштаб рендера: %d%%" % int(round(v * 100.0))
		_apply_fsr2(fsr_cb.button_pressed, v)
	)
	fsr_cb.toggled.connect(func(on: bool):
		_apply_fsr2(on, scale_slider.value)
	)

	var prop_lbl := Label.new()
	prop_lbl.text = "Дальность мелких объектов: 100%"
	prop_lbl.add_theme_font_size_override("font_size", 12)

	var prop_slider := HSlider.new()
	prop_slider.min_value = 0.3
	prop_slider.max_value = 1.6
	prop_slider.step = 0.1
	prop_slider.value = 1.0
	prop_slider.value_changed.connect(func(v: float):
		prop_lbl.text = "Дальность мелких объектов: %d%%" % int(round(v * 100.0))
		if _world_mgr != null:
			_world_mgr.set_prop_distance_scale(v)
	)

	var shadows_cb := CheckBox.new()
	shadows_cb.text = "Тени (2-split оптимиз.)"
	shadows_cb.button_pressed = true
	shadows_cb.toggled.connect(func(on: bool):
		if _sun != null:
			_sun.shadow_enabled = on
		if _world_mgr != null:
			_world_mgr.set_shadows_enabled(on)
	)

	var occ_cb := CheckBox.new()
	occ_cb.text = "Occlusion Culling"
	occ_cb.button_pressed = true
	occ_cb.toggled.connect(func(on: bool):
		if _world_mgr != null:
			_world_mgr.set_occlusion_enabled(on)
	)

	var glow_cb := CheckBox.new()
	glow_cb.text = "Glow / Блум"
	glow_cb.button_pressed = true
	glow_cb.toggled.connect(func(on: bool):
		if _world_env != null and _world_env.environment != null:
			_world_env.environment.glow_enabled = on
	)

	var ssao_cb := CheckBox.new()
	ssao_cb.text = "SSAO (тяжёлое затенение)"
	ssao_cb.button_pressed = false
	ssao_cb.toggled.connect(func(on: bool):
		if _world_env != null and _world_env.environment != null:
			_world_env.environment.ssao_enabled = on
	)

	var vsync_cb := CheckBox.new()
	vsync_cb.text = "VSync (ограничить 60 FPS)"
	vsync_cb.button_pressed = false
	vsync_cb.toggled.connect(func(on: bool):
		if not OS.has_feature("web"):
			DisplayServer.window_set_vsync_mode(
				DisplayServer.VSYNC_ENABLED if on else DisplayServer.VSYNC_DISABLED
			)
	)

	var props_cb := CheckBox.new()
	props_cb.text = "Мелкие объекты (лавочки/кусты)"
	props_cb.button_pressed = true
	props_cb.toggled.connect(func(on: bool):
		if _world_mgr != null:
			_world_mgr.set_small_props_enabled(on)
	)

	var apply_preset := func(level: String):
		match level:
			"ultrafps":
				fsr_cb.button_pressed = true
				scale_slider.value = 0.72
				view_dist_slider.value = 1300.0
				prop_slider.value = 0.6
				shadows_cb.button_pressed = false
				occ_cb.button_pressed = true
				glow_cb.button_pressed = false
				ssao_cb.button_pressed = false
				props_cb.button_pressed = false
				vsync_cb.button_pressed = false
			"optimal":
				fsr_cb.button_pressed = true
				scale_slider.value = 0.82
				view_dist_slider.value = 1800.0
				prop_slider.value = 1.0
				shadows_cb.button_pressed = true
				occ_cb.button_pressed = true
				glow_cb.button_pressed = true
				ssao_cb.button_pressed = false
				props_cb.button_pressed = true
				vsync_cb.button_pressed = false
				if _sun != null:
					_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
					_sun.directional_shadow_max_distance = 180.0
			"high":
				fsr_cb.button_pressed = true
				scale_slider.value = 0.90
				view_dist_slider.value = 2600.0
				prop_slider.value = 1.2
				shadows_cb.button_pressed = true
				occ_cb.button_pressed = true
				glow_cb.button_pressed = true
				ssao_cb.button_pressed = false
				props_cb.button_pressed = true
				if _sun != null:
					_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
					_sun.directional_shadow_max_distance = 260.0
			"ultra":
				fsr_cb.button_pressed = false
				scale_slider.value = 1.00
				view_dist_slider.value = 3800.0
				prop_slider.value = 1.5
				shadows_cb.button_pressed = true
				occ_cb.button_pressed = true
				glow_cb.button_pressed = true
				ssao_cb.button_pressed = true
				props_cb.button_pressed = true
				get_viewport().msaa_3d = Viewport.MSAA_2X
				if _sun != null:
					_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
					_sun.directional_shadow_max_distance = 450.0

	for p in [["100+ FPS", "ultrafps"], ["Оптим.", "optimal"], ["Высок.", "high"], ["Ультра", "ultra"]]:
		var b := Button.new()
		b.text = p[0]
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var lvl: String = p[1]
		b.pressed.connect(func(): apply_preset.call(lvl))
		gfx_grid.add_child(b)

	root_vb.add_child(view_dist_lbl)
	root_vb.add_child(view_dist_slider)
	root_vb.add_child(fsr_cb)
	root_vb.add_child(scale_lbl)
	root_vb.add_child(scale_slider)
	root_vb.add_child(prop_lbl)
	root_vb.add_child(prop_slider)
	root_vb.add_child(shadows_cb)
	root_vb.add_child(occ_cb)
	root_vb.add_child(glow_cb)
	root_vb.add_child(ssao_cb)
	root_vb.add_child(vsync_cb)
	root_vb.add_child(props_cb)

	# --- TELEPORTS & SCENE SWITCH ---
	_add_section_header(root_vb, "ТЕЛЕПОРТЫ И СЦЕНА")

	var scene_hbox := HBoxContainer.new()
	scene_hbox.add_theme_constant_override("separation", 4)
	root_vb.add_child(scene_hbox)

	var btn_full := Button.new()
	btn_full.text = "Всё Путилково"
	btn_full.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_full.pressed.connect(func():
		if _world_mgr != null:
			_world_mgr.load_scene_mode("full")
	)
	scene_hbox.add_child(btn_full)

	var btn_hero := Button.new()
	btn_hero.text = "Hero-сектор"
	btn_hero.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_hero.pressed.connect(func():
		if _world_mgr != null:
			_world_mgr.load_scene_mode("hero")
	)
	scene_hbox.add_child(btn_hero)

	var tp_grid := GridContainer.new()
	tp_grid.columns = 2
	tp_grid.add_theme_constant_override("h_separation", 4)
	tp_grid.add_theme_constant_override("v_separation", 4)
	root_vb.add_child(tp_grid)

	var tp_keys := [
		["Вольная ул., д. 7", "volnaya_7"],
		["Вкусно — и точка", "vkusno_i_tochka"],
		["ROSTIC'S (ТЦ)", "rostics_tc"],
		["ЖК Новое Тушино", "novoe_tushino"],
		["ЖК Путилково", "zhk_putilkovo"],
		["Школа / Детсад", "school_prostornaya"],
		["Лента (О'КЕЙ)", "lenta_okey"],
		["ТЦ / Бульвар", "tc_putilkovo"],
		["Вид сверху", "aerial_overview"],
	]
	for item in tp_keys:
		var b := Button.new()
		b.text = item[0]
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var key: String = item[1]
		b.pressed.connect(func(): _teleport_active(key))
		tp_grid.add_child(b)

	# 5. Bottom-left compact PC controls hint
	_hint_panel = PanelContainer.new()
	_hint_panel.add_theme_stylebox_override("panel", _make_panel_style(Color(0.05, 0.07, 0.10, 0.80)))
	_hint_panel.anchor_top = 1.0
	_hint_panel.anchor_bottom = 1.0
	_hint_panel.offset_left = 14
	_hint_panel.offset_top = -42
	_hint_panel.offset_right = 920
	_hint_panel.offset_bottom = -12
	add_child(_hint_panel)

	var hint_lbl := Label.new()
	hint_lbl.text = "WASD — ходьба/езда • Shift — бег/турбо • E — сесть/выйти из авто • Space — прыжок • F (2×Space) — ПОЛЁТ • ПКМ — обзор • V — дрон • H — меню"
	hint_lbl.add_theme_font_size_override("font_size", 12)
	hint_lbl.add_theme_color_override("font_color", Color(0.84, 0.90, 0.98))
	_hint_panel.add_child(hint_lbl)

func _teleport_active(key: String) -> void:
	if not CameraController.TELEPORTS_FULL.has(key):
		return
	var t: Dictionary = CameraController.TELEPORTS_FULL[key]
	if _player_mode and _player != null:
		_player.teleport_ground(t["player_pos"], t["look"], bool(t.get("fly", false)))
	elif _cam != null:
		_cam.teleport_to(t["pos"], t["look"])

func _add_section_header(parent: VBoxContainer, title: String) -> void:
	var sep := HSeparator.new()
	parent.add_child(sep)
	var lbl := Label.new()
	lbl.text = title
	lbl.add_theme_font_size_override("font_size", 13)
	lbl.add_theme_color_override("font_color", Color(0.45, 0.75, 1.0))
	parent.add_child(lbl)

func _toggle_menu() -> void:
	if _menu_panel == null:
		return
	_menu_panel.visible = not _menu_panel.visible
	_toggle_menu_btn.text = "Скрыть меню [H]" if _menu_panel.visible else "Меню [H]"

func _on_time_changed(hours: float) -> void:
	var h := int(floor(hours)) % 24
	var m := int(floor((hours - floor(hours)) * 60.0)) % 60
	if _time_value_label != null:
		_time_value_label.text = "%02d:%02d" % [h, m]
	if _time_slider != null:
		_updating_time_ui = true
		_time_slider.value = hours
		_updating_time_ui = false

func _on_scene_loaded(mode: String) -> void:
	if not _player_mode and _cam != null:
		if mode == "hero":
			_cam.teleport_to_hero_default()
		else:
			_cam.teleport_to_key("volnaya_7")
