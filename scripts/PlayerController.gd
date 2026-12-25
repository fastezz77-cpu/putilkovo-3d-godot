extends CharacterBody3D
class_name PlayerController

const CHARACTER_SCENE_PATH := "res://assets/future_character.glb"

@export var world_manager_path: NodePath
@export var car_manager_path: NodePath
@export var mobile_controls_path: NodePath

const WALK_SPEED := 4.8
const RUN_SPEED := 9.5
const SPRINT_SPEED := 15.5
const JUMP_VELOCITY := 7.4
const GRAVITY := 20.0

const FLY_SPEED := 18.0
const FLY_BOOST_SPEED := 48.0
const FLY_VERT_SPEED := 14.0

const LOOPING_ANIMS := [
	"Idle", "Idle_Combat", "Walk", "Run", "Sprint",
	"Walk_Backward", "Strafe_Left", "Strafe_Right",
	"Jump_Air", "Fly_Hover", "Fly_Forward", "Fly_Boost", "Fly_Descend"
]

var is_active: bool = true
var is_in_vehicle: bool = false
var is_flying: bool = false
var combat_stance: bool = false
var nearby_car: VehicleController = null

var _world_mgr: WorldManager
var _car_mgr: CarManager
var _mobile: MobileControls

var _col_shape: CollisionShape3D
var _model_pivot: Node3D
var _cam_pivot: Node3D
var _spring_arm: SpringArm3D
var _player_cam: Camera3D
var _anim_player: AnimationPlayer

var _cam_yaw: float = 0.0
var _cam_pitch: float = -0.22
var _cam_dist: float = 4.8
var _mouse_sens: float = 0.0028
var _rmb_looking: bool = false
var _mouse_toggled: bool = false

var _current_anim: String = ""
var _last_space_time: float = -10.0
var _land_timer: float = 0.0
var _jump_start_timer: float = 0.0
var _was_on_floor: bool = true
var _hover_time: float = 0.0
var _model_yaw: float = 0.0
var _model_bank: float = 0.0
var _pending_spawn: bool = true

func _ready() -> void:
	_world_mgr = get_node_or_null(world_manager_path) as WorldManager
	_car_mgr = get_node_or_null(car_manager_path) as CarManager
	_mobile = get_node_or_null(mobile_controls_path) as MobileControls

	_col_shape = CollisionShape3D.new()
	_col_shape.name = "CapsuleCol"
	var cap := CapsuleShape3D.new()
	cap.radius = 0.35
	cap.height = 1.82
	_col_shape.shape = cap
	_col_shape.position = Vector3(0.0, 0.91, 0.0)
	add_child(_col_shape)

	_model_pivot = Node3D.new()
	_model_pivot.name = "ModelPivot"
	add_child(_model_pivot)
	_load_character_model()

	_cam_pivot = Node3D.new()
	_cam_pivot.name = "CameraPivot"
	_cam_pivot.position = Vector3(0.0, 1.55, 0.0)
	add_child(_cam_pivot)

	_spring_arm = SpringArm3D.new()
	_spring_arm.name = "SpringArm3D"
	_spring_arm.spring_length = _cam_dist
	_spring_arm.margin = 0.25
	_spring_arm.collision_mask = 1
	_spring_arm.add_excluded_object(get_rid())
	_cam_pivot.add_child(_spring_arm)

	_player_cam = Camera3D.new()
	_player_cam.name = "PlayerCamera"
	_player_cam.fov = 72.0
	_player_cam.near = 0.2
	_player_cam.far = 1800.0
	_player_cam.current = is_active
	_spring_arm.add_child(_player_cam)

	if _world_mgr != null:
		_world_mgr.scene_loaded.connect(_on_world_loaded)

	call_deferred("_deferred_initial_spawn")

func _deferred_initial_spawn() -> void:
	if _pending_spawn:
		_pending_spawn = false
		teleport_ground(Vector3(340.0, 52.0, -395.0), Vector3(250.0, 58.0, -445.0), false)

func _on_world_loaded(mode: String) -> void:
	_pending_spawn = false
	if mode == "hero":
		call_deferred("teleport_ground", Vector3(464.0, 52.0, -804.0), Vector3(489.0, 57.0, -834.0), false)
	else:
		call_deferred("teleport_ground", Vector3(340.0, 52.0, -395.0), Vector3(250.0, 58.0, -445.0), false)

func _load_character_model() -> void:
	if not ResourceLoader.exists(CHARACTER_SCENE_PATH):
		push_error("Character GLB not found: " + CHARACTER_SCENE_PATH)
		return
	var packed := ResourceLoader.load(CHARACTER_SCENE_PATH) as PackedScene
	if packed == null:
		return
	var inst := packed.instantiate() as Node3D
	inst.name = "FutureOperative"
	_model_pivot.add_child(inst)

	_anim_player = _find_anim_player(inst)
	if _anim_player != null:
		_configure_animation_loops(_anim_player)
		_play_anim("Idle", 0.0)

func _find_anim_player(node: Node) -> AnimationPlayer:
	if node is AnimationPlayer:
		return node as AnimationPlayer
	for c in node.get_children():
		var found := _find_anim_player(c)
		if found != null:
			return found
	return null

func _configure_animation_loops(ap: AnimationPlayer) -> void:
	for anim_name in ap.get_animation_list():
		var anim := ap.get_animation(anim_name)
		if anim == null:
			continue
		if anim_name in LOOPING_ANIMS:
			anim.loop_mode = Animation.LOOP_LINEAR
		else:
			anim.loop_mode = Animation.LOOP_NONE

func set_active(active: bool) -> void:
	is_active = active
	if _player_cam != null and not is_in_vehicle:
		_player_cam.current = active
	if not active:
		_rmb_looking = false
		_mouse_toggled = false

func set_in_vehicle(in_car: bool) -> void:
	is_in_vehicle = in_car
	visible = not in_car
	if _col_shape != null:
		_col_shape.disabled = in_car
	if _player_cam != null:
		_player_cam.current = (not in_car) and is_active
	if in_car:
		is_flying = false
		velocity = Vector3.ZERO
		_rmb_looking = false
		_mouse_toggled = false

func set_camera_far(far_dist: float) -> void:
	if _player_cam != null:
		_player_cam.far = far_dist

func teleport_ground(pos: Vector3, look_target: Vector3, start_flying: bool = false) -> void:
	if is_in_vehicle and _car_mgr != null:
		_car_mgr.exit_current_car()
	velocity = Vector3.ZERO
	if start_flying:
		is_flying = true
		global_position = pos
	else:
		is_flying = false
		var gy := pos.y
		if _world_mgr != null:
			gy = _world_mgr.find_ground_y(pos.x, pos.z, pos.y)
		global_position = Vector3(pos.x, gy + 0.15, pos.z)

	var to_tgt := look_target - global_position
	if Vector2(to_tgt.x, to_tgt.z).length() > 0.1:
		_cam_yaw = atan2(-to_tgt.x, -to_tgt.z)
		_model_yaw = atan2(to_tgt.x, to_tgt.z)
	_cam_pitch = -0.18 if not start_flying else -0.45
	if _cam_pivot != null:
		_cam_pivot.rotation = Vector3(_cam_pitch, _cam_yaw, 0.0)
	if _model_pivot != null:
		_model_pivot.rotation = Vector3(0.0, _model_yaw, 0.0)

func _unhandled_input(event: InputEvent) -> void:
	if not is_active or is_in_vehicle:
		return

	if event.is_action_pressed("toggle_mouse"):
		_mouse_toggled = not _mouse_toggled
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if _mouse_toggled else Input.MOUSE_MODE_VISIBLE
		return

	if event is InputEventKey and event.pressed and event.physical_keycode == KEY_ESCAPE:
		if _mouse_toggled or _rmb_looking:
			_mouse_toggled = false
			_rmb_looking = false
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			return

	# Enter nearby driveable car on E (when not flying)
	if event.is_action_pressed("interact") and not is_flying and nearby_car != null and _car_mgr != null:
		_car_mgr.enter_car(nearby_car)
		return

	if event.is_action_pressed("toggle_flight"):
		is_flying = not is_flying
		if is_flying and is_on_floor():
			velocity.y = 6.0
		return

	if event.is_action_pressed("toggle_combat"):
		combat_stance = not combat_stance
		return

	if event.is_action_pressed("jump"):
		var now := Time.get_ticks_msec() * 0.001
		if now - _last_space_time <= 0.32:
			is_flying = not is_flying
			if is_flying:
				velocity.y = maxf(velocity.y, 4.0)
			_last_space_time = -10.0
			return
		_last_space_time = now

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			_rmb_looking = mb.pressed
			if not _mouse_toggled:
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if _rmb_looking else Input.MOUSE_MODE_VISIBLE
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_cam_dist = clampf(_cam_dist - 0.55, 2.5, 12.0)
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_cam_dist = clampf(_cam_dist + 0.55, 2.5, 12.0)

	elif event is InputEventMouseMotion and (_rmb_looking or _mouse_toggled):
		var mm := event as InputEventMouseMotion
		_cam_yaw -= mm.relative.x * _mouse_sens
		_cam_pitch = clampf(_cam_pitch - mm.relative.y * _mouse_sens, -1.25, 0.85)

func _physics_process(delta: float) -> void:
	if _cam_pivot != null:
		_cam_pivot.rotation = Vector3(_cam_pitch, _cam_yaw, 0.0)
	if _spring_arm != null:
		_spring_arm.spring_length = lerpf(_spring_arm.spring_length, _cam_dist, minf(delta * 10.0, 1.0))

	if not is_active or is_in_vehicle:
		nearby_car = null
		return

	# Check nearby driveable car for [E] prompt & mobile button
	if _car_mgr != null and not is_flying:
		nearby_car = _car_mgr.find_nearest_driveable_car(global_position, 4.8)
	else:
		nearby_car = null

	# Poll mobile touch inputs
	var mob_jump := false
	if _mobile != null and _mobile.enabled:
		var ld := _mobile.consume_look_delta()
		if ld.length_squared() > 0.01:
			_cam_yaw -= ld.x * 0.0042
			_cam_pitch = clampf(_cam_pitch - ld.y * 0.0035, -1.25, 0.85)
		if _mobile.consume_flight():
			is_flying = not is_flying
			if is_flying and is_on_floor():
				velocity.y = 6.0
		if _mobile.consume_interact() and not is_flying and nearby_car != null and _car_mgr != null:
			_car_mgr.enter_car(nearby_car)
			return
		mob_jump = _mobile.consume_jump()
		_mobile.set_context("flight" if is_flying else "foot", nearby_car != null)

	if global_position.y < -30.0:
		global_position.y = 75.0
		velocity = Vector3.ZERO
		is_flying = true

	var inp_x := 0.0
	var inp_z := 0.0
	if Input.is_action_pressed("move_right"):
		inp_x += 1.0
	if Input.is_action_pressed("move_left"):
		inp_x -= 1.0
	if Input.is_action_pressed("move_forward"):
		inp_z -= 1.0
	if Input.is_action_pressed("move_back"):
		inp_z += 1.0
	if _mobile != null and _mobile.enabled and _mobile.move_vec.length() > 0.08:
		inp_x = _mobile.move_vec.x
		inp_z = _mobile.move_vec.y

	var has_move := (Vector2(inp_x, inp_z).length() > 0.08)
	var cam_basis := Basis(Vector3.UP, _cam_yaw)
	var move_dir := (cam_basis * Vector3(inp_x, 0.0, inp_z)).normalized() if has_move else Vector3.ZERO

	var is_shift := Input.is_action_pressed("sprint") or (_mobile != null and _mobile.enabled and (_mobile.btn_sprint_toggle or _mobile.btn_boost_held))
	var is_alt := Input.is_key_pressed(KEY_ALT)
	var is_ctrl := Input.is_key_pressed(KEY_CTRL)

	if is_flying:
		_process_flight(delta, move_dir, has_move, is_shift, inp_x, inp_z)
	else:
		_process_ground(delta, move_dir, has_move, is_shift, is_alt, is_ctrl, mob_jump)

	move_and_slide()

	if is_flying and is_on_floor() and (Input.is_action_pressed("move_down") or (_mobile != null and _mobile.btn_down_held)):
		is_flying = false
		_land_timer = 0.28
		_play_anim("Land", 0.1)

	if _model_pivot != null:
		if is_flying and not has_move:
			_hover_time += delta * 2.4
			_model_pivot.position.y = sin(_hover_time) * 0.08
		else:
			_model_pivot.position.y = lerpf(_model_pivot.position.y, 0.0, minf(delta * 8.0, 1.0))
		_model_pivot.rotation.y = _model_yaw
		_model_pivot.rotation.z = lerpf(_model_pivot.rotation.z, _model_bank, minf(delta * 8.0, 1.0))

	if _player_cam != null:
		var target_fov := 84.0 if (is_flying and has_move and is_shift) else (76.0 if (is_flying and has_move) else 72.0)
		_player_cam.fov = lerpf(_player_cam.fov, target_fov, minf(delta * 6.0, 1.0))

func _process_flight(delta: float, move_dir: Vector3, has_move: bool, is_shift: bool, inp_x: float, inp_z: float) -> void:
	var spd := FLY_BOOST_SPEED if is_shift else FLY_SPEED
	var fly_dir := Vector3.ZERO
	if has_move:
		var full_basis := _cam_pivot.global_transform.basis
		fly_dir = (full_basis * Vector3(inp_x, 0.0, inp_z)).normalized()

	var vert := 0.0
	if Input.is_action_pressed("move_up") or (_mobile != null and _mobile.btn_up_held):
		vert += 1.0
	if Input.is_action_pressed("move_down") or (_mobile != null and _mobile.btn_down_held):
		vert -= 1.0

	var target_vel := fly_dir * spd + Vector3(0.0, vert * FLY_VERT_SPEED, 0.0)
	velocity = velocity.lerp(target_vel, minf(delta * 7.0, 1.0))

	if has_move:
		var target_yaw := atan2(move_dir.x, move_dir.z)
		var yaw_diff := angle_difference(_model_yaw, target_yaw)
		_model_yaw = lerp_angle(_model_yaw, target_yaw, minf(delta * 9.0, 1.0))
		_model_bank = clampf(-yaw_diff * 0.45, -0.35, 0.35)
		_play_anim("Fly_Boost" if is_shift else "Fly_Forward", 0.16)
	else:
		_model_bank = 0.0
		if vert < -0.1:
			_play_anim("Fly_Descend", 0.18)
		else:
			_play_anim("Fly_Hover", 0.2)

func _process_ground(delta: float, move_dir: Vector3, has_move: bool, is_shift: bool, is_alt: bool, is_ctrl: bool, mob_jump: bool) -> void:
	_model_bank = 0.0
	var on_floor := is_on_floor()

	if on_floor and not _was_on_floor:
		_land_timer = 0.26
		_play_anim("Land", 0.08)
	_was_on_floor = on_floor

	if not on_floor:
		velocity.y -= GRAVITY * delta
	elif Input.is_action_just_pressed("jump") or mob_jump:
		velocity.y = JUMP_VELOCITY
		_jump_start_timer = 0.22
		_play_anim("Jump_Start", 0.06)

	var spd := WALK_SPEED
	if (is_shift and is_ctrl) or is_alt:
		spd = SPRINT_SPEED
	elif is_shift:
		spd = RUN_SPEED

	if has_move:
		var accel := 12.0 if on_floor else 4.5
		velocity.x = lerpf(velocity.x, move_dir.x * spd, minf(delta * accel, 1.0))
		velocity.z = lerpf(velocity.z, move_dir.z * spd, minf(delta * accel, 1.0))
		var target_yaw := atan2(move_dir.x, move_dir.z)
		_model_yaw = lerp_angle(_model_yaw, target_yaw, minf(delta * 12.0, 1.0))
	else:
		var decel := 14.0 if on_floor else 2.0
		velocity.x = lerpf(velocity.x, 0.0, minf(delta * decel, 1.0))
		velocity.z = lerpf(velocity.z, 0.0, minf(delta * decel, 1.0))

	if _jump_start_timer > 0.0:
		_jump_start_timer -= delta
		return
	if _land_timer > 0.0:
		_land_timer -= delta
		if not has_move:
			return

	if not on_floor:
		_play_anim("Jump_Air", 0.14)
	elif has_move:
		if spd >= SPRINT_SPEED - 0.5:
			_play_anim("Sprint", 0.14)
		elif spd >= RUN_SPEED - 0.5:
			_play_anim("Run", 0.14)
		else:
			_play_anim("Walk", 0.16)
	else:
		_play_anim("Idle_Combat" if combat_stance else "Idle", 0.2)

func _play_anim(anim_name: String, blend: float = 0.16) -> void:
	if _anim_player == null or _current_anim == anim_name:
		return
	if not _anim_player.has_animation(anim_name):
		return
	_current_anim = anim_name
	_anim_player.play(anim_name, blend)
