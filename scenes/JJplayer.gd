extends CharacterBody3D
class_name AdvancedPlayerController


@export_category("Node References")
@export var collision_shape_path: NodePath = ^"CollisionShape3D"
@export var visual_path: NodePath = ^"Visual"
@export var camera_pivot_path: NodePath = ^"CameraPivot"
@export var camera_arm_path: NodePath = ^"CameraPivot/ThirdPersonArm"
@export var camera_path: NodePath = ^"CameraPivot/ThirdPersonArm/ThirdPersonCamera"

@export_category("Ground Movement")
@export var walk_speed: float = 5.5
@export var run_speed: float = 7.5
@export var sprint_speed: float = 9.5
@export var ground_acceleration: float = 32.0
@export var ground_deceleration: float = 48.0
@export var ground_friction: float = 62.0
@export var air_acceleration: float = 8.0
@export var air_deceleration: float = 2.2
@export_range(0.0, 1.0, 0.05) var air_control: float = 0.78
@export var rotation_speed: float = 13.0
@export var ground_stick_speed: float = 1.5

@export_category("Jumping and Falling")
@export var jump_velocity: float = 6.8
@export var coyote_time: float = 0.14
@export var jump_buffer_time: float = 0.16
@export var gravity_scale: float = 1.15
@export var terminal_fall_speed: float = 42.0
@export var fall_gravity_multiplier: float = 1.0

@export_category("Grounding and Slopes")
@export_range(20.0, 80.0, 1.0) var maximum_walkable_slope_degrees: float = 47.0
@export_range(0.0, 2.0, 0.01) var floor_snap_distance: float = 0.42
@export_range(0.05, 2.0, 0.01) var steep_probe_start_height: float = 0.42
@export_range(0.1, 4.0, 0.01) var steep_probe_length: float = 1.15
@export_range(0.0, 1.5, 0.01) var steep_probe_max_above_feet: float = 0.42
@export_range(0.0, 1.5, 0.01) var steep_probe_max_below_feet: float = 0.28
@export_range(0.0, 1.0, 0.005) var steep_probe_min_up_dot: float = 0.055
@export var steep_slide_gravity_multiplier: float = 1.0
@export var steep_slide_control_acceleration: float = 7.0
@export var steep_slide_friction: float = 1.2

@export_category("Automatic Step Handling")
@export var automatic_step_height: float = 0.38
@export var step_down_check_extra: float = 0.10
@export var minimum_step_height: float = 0.035
@export_range(0.0, 0.8, 0.05) var step_wall_normal_up_limit: float = 0.28

@export_category("Camera Controls")
@export var start_in_first_person: bool = false
@export var mouse_sensitivity: float = 0.0022
@export var invert_mouse_y: bool = false
@export_range(-89.0, 0.0, 1.0) var minimum_pitch_degrees: float = -82.0
@export_range(0.0, 89.0, 1.0) var maximum_pitch_degrees: float = 82.0
@export var camera_height: float = 1.55
@export var third_person_distance: float = 3.7
@export var minimum_camera_distance: float = 1.4
@export var maximum_camera_distance: float = 6.5
@export var camera_zoom_step: float = 0.35
@export var camera_transition_speed: float = 9.0
@export var camera_rotation_smoothing: float = 24.0
@export var third_person_shoulder_offset: float = 0.42
@export var third_person_camera_height_offset: float = 0.16
@export var first_person_camera_y_offset: float = 0.08
@export var camera_collision_radius: float = 0.18
@export var base_camera_fov: float = 74.0
@export var sprint_fov_increase: float = 7.0
@export var fov_transition_speed: float = 7.5
@export var first_person_hide_visual_distance: float = 0.65

@export_category("Camera Feel")
@export var first_person_head_bob: float = 0.018
@export var third_person_camera_bob: float = 0.028
@export var sprint_bob_multiplier: float = 1.4
@export var camera_bob_frequency: float = 1.8
@export var camera_lateral_sway: float = 0.00045
@export var first_person_camera_roll: float = 0.00065
@export var third_person_camera_roll: float = 0.00018
@export var maximum_camera_roll_degrees: float = 2.5
@export var camera_landing_dip_strength: float = 0.009
@export var camera_landing_dip_limit: float = 0.18
@export var camera_landing_spring: float = 95.0
@export var camera_landing_damping: float = 18.0
@export var visual_body_lean_strength: float = 0.0009
@export var maximum_visual_lean_degrees: float = 6.0
@export var visual_sway_smoothing: float = 10.0

@export_category("Input")
@export var capture_mouse_on_right_click: bool = true
@export var release_mouse_on_right_click_release: bool = false
@export var add_default_input_bindings: bool = true

var _collision_shape: CollisionShape3D
var _visual: Node3D
var _camera_pivot: Node3D
var _camera_arm: SpringArm3D
var _camera: Camera3D
var _first_person_camera: Camera3D

var _is_sprinting: bool = false

var _camera_yaw: float = 0.0
var _camera_pitch: float = 0.0
var _camera_roll: float = 0.0
var _is_first_person: bool = false
var _shoulder_side: float = 1.0
var _camera_bob_timer: float = 0.0
var _landing_offset: float = 0.0
var _landing_offset_velocity: float = 0.0
var _previous_horizontal_velocity: Vector3 = Vector3.ZERO
var _camera_lateral_acceleration: float = 0.0
var _visual_lean: float = 0.0
var _spawn_transform: Transform3D
var _grounded_for_camera: bool = false
var _was_supported_last_frame: bool = false
var _jump_buffer: float = 0.0
var _coyote_timer: float = 0.0
var _jumps_used: int = 0
var _jumped_this_frame: bool = false
var _last_planar_speed: float = 0.0
var _current_move_direction: Vector3 = Vector3.ZERO


func _ready() -> void:
	_collision_shape = get_node_or_null(collision_shape_path) as CollisionShape3D
	if _collision_shape == null or _collision_shape.shape == null:
		push_error("AdvancedPlayerController: assign a CollisionShape3D with a shape through collision_shape_path.")
		set_physics_process(false)
		set_process(false)
		return

	_visual = get_node_or_null(visual_path) as Node3D
	_spawn_transform = global_transform

	_configure_body_physics()
	_setup_camera_rig()
	if add_default_input_bindings:
		_setup_default_input_map()

	_is_first_person = start_in_first_person
	_camera_yaw = _camera_pivot.rotation.y
	_camera_pitch = _camera_pivot.rotation.x
	_camera_arm.spring_length = 0.05 if _is_first_person else third_person_distance
	_camera_arm.position.x = 0.0 if _is_first_person else third_person_shoulder_offset * _shoulder_side
	_camera_arm.position.y = first_person_camera_y_offset if _is_first_person else third_person_camera_height_offset
	_camera.make_current()


func _configure_body_physics() -> void:
	up_direction = Vector3.UP
	motion_mode = CharacterBody3D.MOTION_MODE_GROUNDED
	floor_max_angle = deg_to_rad(maximum_walkable_slope_degrees)
	floor_snap_length = floor_snap_distance
	floor_constant_speed = true
	floor_stop_on_slope = true
	floor_block_on_wall = true
	wall_min_slide_angle = deg_to_rad(10.0)
	max_slides = 8
	safe_margin = 0.015
	platform_on_leave = CharacterBody3D.PLATFORM_ON_LEAVE_ADD_VELOCITY


func _setup_camera_rig() -> void:
	_camera_pivot = get_node_or_null(camera_pivot_path) as Node3D
	if _camera_pivot == null:
		_camera_pivot = Node3D.new()
		_camera_pivot.name = "CameraPivot"
		add_child(_camera_pivot)

	_camera_arm = get_node_or_null(camera_arm_path) as SpringArm3D
	if _camera_arm == null:
		_camera_arm = SpringArm3D.new()
		_camera_arm.name = "ThirdPersonArm"
		_camera_pivot.add_child(_camera_arm)

	_camera = get_node_or_null(camera_path) as Camera3D
	if _camera == null:
		_camera = Camera3D.new()
		_camera.name = "ThirdPersonCamera"
		_camera_arm.add_child(_camera)

	_first_person_camera = get_node_or_null(^"CameraPivot/FirstPersonCamera") as Camera3D
	if _first_person_camera != null:
		_first_person_camera.current = false

	_camera_pivot.position = Vector3(0.0, camera_height, 0.0)
	_camera_arm.position = Vector3(third_person_shoulder_offset, third_person_camera_height_offset, 0.0)
	_camera_arm.spring_length = third_person_distance
	_camera_arm.collision_mask = collision_mask
	_camera_arm.margin = 0.06
	if _camera_arm.shape == null:
		var camera_shape := SphereShape3D.new()
		camera_shape.radius = camera_collision_radius
		_camera_arm.shape = camera_shape
	_camera_arm.add_excluded_object(get_rid())

	_camera.position = Vector3.ZERO
	_camera.fov = base_camera_fov
	_camera.current = true


func _setup_default_input_map() -> void:
	_ensure_action(&"forward", [KEY_W, KEY_UP])
	_ensure_action(&"backward", [KEY_S, KEY_DOWN])
	_ensure_action(&"left", [KEY_A, KEY_LEFT])
	_ensure_action(&"right", [KEY_D, KEY_RIGHT])
	_ensure_action(&"jump", [KEY_SPACE])
	_ensure_action(&"sprint", [KEY_SHIFT])
	_ensure_action(&"walk", [KEY_ALT])
	_ensure_action(&"toggle_camera", [KEY_V])
	_ensure_action(&"shoulder_swap", [KEY_X])
	_ensure_action(&"reset_character", [KEY_R])


func _ensure_action(action_name: StringName, default_keys: Array[Key]) -> void:
	if not InputMap.has_action(action_name):
		InputMap.add_action(action_name)
	if not InputMap.action_get_events(action_name).is_empty():
		return
	for key_code: Key in default_keys:
		var key_event := InputEventKey.new()
		key_event.physical_keycode = key_code
		InputMap.action_add_event(action_name, key_event)


func _unhandled_input(event: InputEvent) -> void:
	if capture_mouse_on_right_click and event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT:
		if event.pressed:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		elif release_mouse_on_right_click_release:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var mouse_delta: Vector2 = event.screen_relative
		_camera_yaw -= mouse_delta.x * mouse_sensitivity
		var vertical_sign: float = 1.0 if invert_mouse_y else -1.0
		_camera_pitch += mouse_delta.y * mouse_sensitivity * vertical_sign
		_camera_pitch = clampf(_camera_pitch, deg_to_rad(minimum_pitch_degrees), deg_to_rad(maximum_pitch_degrees))

	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			third_person_distance = clampf(third_person_distance - camera_zoom_step, minimum_camera_distance, maximum_camera_distance)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			third_person_distance = clampf(third_person_distance + camera_zoom_step, minimum_camera_distance, maximum_camera_distance)

func _physics_process(delta: float) -> void:
	_jumped_this_frame = false
	var was_on_floor: bool = is_on_floor()
	var ground_info: Dictionary = _probe_ground()
	var steep_grounded: bool = false
	var steep_normal: Vector3 = Vector3.UP

	if not ground_info.is_empty():
		var probe_normal: Vector3 = ground_info["normal"]
		var probe_position: Vector3 = ground_info["position"]
		var height_from_feet: float = global_position.y - probe_position.y
		var slope_angle: float = rad_to_deg(probe_normal.angle_to(Vector3.UP))
		var probe_grounded: bool = height_from_feet >= -steep_probe_max_above_feet and height_from_feet <= steep_probe_max_below_feet
		if probe_grounded and velocity.y <= 0.1 and slope_angle > maximum_walkable_slope_degrees and probe_normal.dot(Vector3.UP) >= steep_probe_min_up_dot:
			steep_grounded = true
			steep_normal = probe_normal

	var grounded_for_movement: bool = was_on_floor or steep_grounded
	if grounded_for_movement:
		_coyote_timer = coyote_time
		_jumps_used = 0
	else:
		_coyote_timer = maxf(0.0, _coyote_timer - delta)

	if Input.is_action_just_pressed("jump"):
		_jump_buffer = jump_buffer_time
	else:
		_jump_buffer = maxf(0.0, _jump_buffer - delta)

	if Input.is_action_just_pressed("toggle_camera"):
		_is_first_person = not _is_first_person
	if Input.is_action_just_pressed("shoulder_swap"):
		_shoulder_side *= -1.0
	if Input.is_action_just_pressed("reset_character"):
		_reset_character()
		return

	var input_vector: Vector2 = Input.get_vector("left", "right", "forward", "backward")
	_current_move_direction = _get_camera_relative_direction(input_vector)

	_is_sprinting = Input.is_action_pressed("sprint") and not Input.is_action_pressed("walk") and input_vector.length_squared() > 0.01
	var speed_limit: float = _get_requested_speed(input_vector)
	_handle_jump(grounded_for_movement)

	if steep_grounded and not _jumped_this_frame:
		_update_steep_slope_velocity(_current_move_direction, speed_limit, steep_normal, delta)
	elif was_on_floor and not _jumped_this_frame:
		_update_ground_velocity(_current_move_direction, speed_limit, get_floor_normal(), delta)
	else:
		_update_air_velocity(_current_move_direction, speed_limit, delta)

	if grounded_for_movement and not _jumped_this_frame and not steep_grounded:
		if velocity.y < 0.0:
			velocity.y = -ground_stick_speed
	elif not steep_grounded and not was_on_floor:
		_apply_air_gravity(delta)

	if was_on_floor and not _jumped_this_frame:
		var horizontal_motion: Vector3 = Vector3(velocity.x, 0.0, velocity.z) * delta
		_try_step_up(horizontal_motion)

	var impact_velocity: float = velocity.y
	move_and_slide()
	var now_on_floor: bool = is_on_floor()
	var supported_now: bool = now_on_floor or (steep_grounded and velocity.y <= 0.1)

	if not _was_supported_last_frame and supported_now:
		var impact_speed: float = maxf(0.0, -impact_velocity)
		if impact_speed > 1.0:
			_landing_offset_velocity -= minf(impact_speed * camera_landing_dip_strength, camera_landing_dip_limit)

	if supported_now:
		_jumps_used = 0
		_coyote_timer = coyote_time
	_was_supported_last_frame = supported_now

	_update_visual_facing(delta)
	var planar_velocity: Vector3 = Vector3(velocity.x, 0.0, velocity.z)
	_last_planar_speed = planar_velocity.length()
	_grounded_for_camera = supported_now
	var horizontal_acceleration: Vector3 = (planar_velocity - _previous_horizontal_velocity) / maxf(delta, 0.0001)
	var camera_right: Vector3 = Vector3(cos(_camera_yaw), 0.0, sin(_camera_yaw))
	_camera_lateral_acceleration = horizontal_acceleration.dot(camera_right)
	_previous_horizontal_velocity = planar_velocity


func _process(delta: float) -> void:
	_update_camera_rig(delta)



func _get_camera_relative_direction(input_vector: Vector2) -> Vector3:
	if input_vector.length_squared() < 0.0001:
		return Vector3.ZERO

	var forward: Vector3 = Vector3(
		-sin(_camera_yaw),
		0.0,
		-cos(_camera_yaw)
	)

	var right: Vector3 = Vector3(
		cos(_camera_yaw),
		0.0,
		-sin(_camera_yaw)
	)

	return (right * input_vector.x + forward * -input_vector.y).normalized()


func _get_requested_speed(input_vector: Vector2) -> float:
	if Input.is_action_pressed("walk"):
		return walk_speed
	if _is_sprinting:
		return sprint_speed
	if input_vector.length_squared() > 0.01:
		return run_speed
	return walk_speed


func _update_ground_velocity(move_direction: Vector3, speed_limit: float, floor_normal: Vector3, delta: float) -> void:
	var horizontal: Vector3 = Vector3(velocity.x, 0.0, velocity.z)
	if move_direction.length_squared() > 0.001:
		var slope_angle: float = floor_normal.angle_to(Vector3.UP)
		var slope_ratio: float = clampf(slope_angle / maxf(floor_max_angle, 0.001), 0.0, 1.0)
		var slope_speed_factor: float = 1.0 - slope_ratio
		var target_speed: float = speed_limit * slope_speed_factor
		var target_direction: Vector3 = move_direction.slide(floor_normal)
		var target: Vector3 = Vector3.ZERO
		if target_direction.length_squared() > 0.001:
			target = target_direction.normalized() * target_speed

		var acceleration: float = ground_acceleration
		if horizontal.length_squared() > 0.04 and horizontal.normalized().dot(move_direction) < -0.15:
			acceleration = ground_deceleration
		horizontal = horizontal.move_toward(target, acceleration * delta)
	else:
		horizontal = horizontal.move_toward(Vector3.ZERO, ground_friction * delta)
	velocity.x = horizontal.x
	velocity.z = horizontal.z

func _update_air_velocity(move_direction: Vector3, speed_limit: float, delta: float) -> void:
	var horizontal: Vector3 = Vector3(velocity.x, 0.0, velocity.z)
	if move_direction.length_squared() > 0.001:
		var target: Vector3 = move_direction * speed_limit
		horizontal = horizontal.move_toward(target, air_acceleration * air_control * delta)
	else:
		horizontal = horizontal.move_toward(Vector3.ZERO, air_deceleration * delta)
	velocity.x = horizontal.x
	velocity.z = horizontal.z


func _update_steep_slope_velocity(move_direction: Vector3, _speed_limit: float, surface_normal: Vector3, delta: float) -> void:
	var tangent_velocity: Vector3 = velocity.slide(surface_normal)
	var projected_input: Vector3 = move_direction.slide(surface_normal)
	if projected_input.length_squared() > 0.001:
		tangent_velocity += projected_input.normalized() * steep_slide_control_acceleration * delta
	else:
		tangent_velocity = tangent_velocity.move_toward(Vector3.ZERO, steep_slide_friction * delta)

	var gravity_vector: Vector3 = get_gravity() * gravity_scale
	var tangent_gravity: Vector3 = gravity_vector.slide(surface_normal)
	tangent_velocity += tangent_gravity * steep_slide_gravity_multiplier * delta
	velocity = tangent_velocity


func _apply_air_gravity(delta: float) -> void:
	var gravity_vector: Vector3 = get_gravity() * gravity_scale * fall_gravity_multiplier
	velocity += gravity_vector * delta
	velocity.y = maxf(velocity.y, -terminal_fall_speed)


func _handle_jump(grounded: bool) -> void:
	if _jump_buffer <= 0.0:
		return

	var can_jump: bool = _jumps_used == 0 and (grounded or _coyote_timer > 0.0)
	if not can_jump:
		return

	velocity.y = jump_velocity
	_jumps_used = 1
	_jump_buffer = 0.0
	_jumped_this_frame = true
	_coyote_timer = 0.0

func _probe_ground() -> Dictionary:
	var space_state: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var offsets: Array[Vector3] = [
		Vector3.ZERO,
		Vector3(0.24, 0.0, 0.0),
		Vector3(-0.24, 0.0, 0.0),
		Vector3(0.0, 0.0, 0.24),
		Vector3(0.0, 0.0, -0.24)
	]
	var best_hit: Dictionary = {}
	var best_height: float = -INF
	for offset: Vector3 in offsets:
		var from_position: Vector3 = global_position + Vector3.UP * steep_probe_start_height + offset
		var to_position: Vector3 = from_position + Vector3.DOWN * steep_probe_length
		var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(from_position, to_position, collision_mask, [get_rid()])
		query.collide_with_areas = false
		var hit: Dictionary = space_state.intersect_ray(query)
		if hit.is_empty():
			continue
		var hit_position: Vector3 = hit["position"]
		var hit_normal: Vector3 = hit["normal"]
		var height_from_feet: float = global_position.y - hit_position.y
		if height_from_feet < -steep_probe_max_above_feet or height_from_feet > steep_probe_max_below_feet:
			continue
		if hit_normal.dot(Vector3.UP) < steep_probe_min_up_dot:
			continue
		if hit_position.y > best_height:
			best_height = hit_position.y
			best_hit = hit
	return best_hit


func _try_step_up(horizontal_motion: Vector3) -> bool:
	if automatic_step_height <= 0.0 or horizontal_motion.length_squared() < 0.000001:
		return false

	var obstacle_collision := KinematicCollision3D.new()
	if not test_move(global_transform, horizontal_motion, obstacle_collision, safe_margin):
		return false
	if obstacle_collision.get_normal().dot(Vector3.UP) > step_wall_normal_up_limit:
		return false

	var upward_motion: Vector3 = Vector3.UP * automatic_step_height
	if test_move(global_transform, upward_motion, null, safe_margin):
		return false

	var raised_transform: Transform3D = global_transform.translated(upward_motion)
	if test_move(raised_transform, horizontal_motion, null, safe_margin):
		return false

	var forward_transform: Transform3D = raised_transform.translated(horizontal_motion)
	var down_collision := KinematicCollision3D.new()
	var down_motion: Vector3 = Vector3.DOWN * (automatic_step_height + step_down_check_extra)
	if not test_move(forward_transform, down_motion, down_collision, safe_margin):
		return false

	var landing_normal: Vector3 = down_collision.get_normal()
	if landing_normal.angle_to(Vector3.UP) > floor_max_angle:
		return false
	var landing_transform: Transform3D = forward_transform.translated(down_collision.get_travel())
	var step_rise: float = landing_transform.origin.y - global_position.y
	if step_rise < minimum_step_height or step_rise > automatic_step_height + 0.015:
		return false

	global_position.y += step_rise
	return true


func _update_visual_facing(delta: float) -> void:
	if _visual == null or _current_move_direction.length_squared() < 0.002:
		return
	var target_yaw: float = atan2(-_current_move_direction.x, -_current_move_direction.z)
	_visual.rotation.y = lerp_angle(_visual.rotation.y, target_yaw, _exp_smoothing(rotation_speed, delta))


func _update_camera_rig(delta: float) -> void:
	if _camera_pivot == null or _camera_arm == null or _camera == null:
		return
	var transition_weight: float = _exp_smoothing(camera_transition_speed, delta)
	var target_distance: float = 0.05 if _is_first_person else clampf(third_person_distance, minimum_camera_distance, maximum_camera_distance)
	_camera_arm.spring_length = lerpf(_camera_arm.spring_length, target_distance, transition_weight)
	var target_shoulder_x: float = 0.0 if _is_first_person else third_person_shoulder_offset * _shoulder_side
	var target_shoulder_y: float = first_person_camera_y_offset if _is_first_person else third_person_camera_height_offset
	_camera_arm.position.x = lerpf(_camera_arm.position.x, target_shoulder_x, transition_weight)
	_camera_arm.position.y = lerpf(_camera_arm.position.y, target_shoulder_y, transition_weight)

	var planar_velocity: Vector3 = Vector3(velocity.x, 0.0, velocity.z)
	var moving_on_ground: bool = _grounded_for_camera and planar_velocity.length() > 0.15
	if moving_on_ground:
		_camera_bob_timer += delta * maxf(2.0, planar_velocity.length() * camera_bob_frequency)
	else:
		_camera_bob_timer = lerpf(_camera_bob_timer, 0.0, transition_weight * 0.2)
	var bob_amount: float = first_person_head_bob if _is_first_person else third_person_camera_bob
	if _is_sprinting:
		bob_amount *= sprint_bob_multiplier
	var bob_y: float = sin(_camera_bob_timer) * bob_amount if moving_on_ground else 0.0
	var landing_acceleration: float = (-_landing_offset * camera_landing_spring) - (_landing_offset_velocity * camera_landing_damping)
	_landing_offset_velocity += landing_acceleration * delta
	_landing_offset += _landing_offset_velocity * delta
	_landing_offset = clampf(_landing_offset, -camera_landing_dip_limit, camera_landing_dip_limit)

	var camera_roll_strength: float = first_person_camera_roll if _is_first_person else third_person_camera_roll
	var target_roll: float = clampf(-_camera_lateral_acceleration * camera_roll_strength, -deg_to_rad(maximum_camera_roll_degrees), deg_to_rad(maximum_camera_roll_degrees))
	_camera_roll = lerpf(_camera_roll, target_roll, _exp_smoothing(visual_sway_smoothing, delta))

	var target_camera_y: float = camera_height + bob_y + _landing_offset
	var target_camera_x: float = clampf(-_camera_lateral_acceleration * camera_lateral_sway, -0.08, 0.08)
	_camera_pivot.position.x = lerpf(_camera_pivot.position.x, target_camera_x, _exp_smoothing(camera_transition_speed, delta))
	_camera_pivot.position.y = lerpf(_camera_pivot.position.y, target_camera_y, _exp_smoothing(camera_transition_speed * 1.4, delta))
	_camera_pivot.rotation.x = lerp_angle(_camera_pivot.rotation.x, _camera_pitch, _exp_smoothing(camera_rotation_smoothing, delta))
	_camera_pivot.rotation.y = lerp_angle(_camera_pivot.rotation.y, _camera_yaw, _exp_smoothing(camera_rotation_smoothing, delta))
	_camera_pivot.rotation.z = lerp_angle(_camera_pivot.rotation.z, _camera_roll, _exp_smoothing(camera_rotation_smoothing, delta))

	var target_fov: float = base_camera_fov
	if _is_sprinting:
		target_fov += sprint_fov_increase
	_camera.fov = lerpf(_camera.fov, target_fov, _exp_smoothing(fov_transition_speed, delta))
	if _visual != null:
		_visual.visible = not (_is_first_person and _camera_arm.spring_length < first_person_hide_visual_distance)
		var target_lean: float = clampf(-_camera_lateral_acceleration * visual_body_lean_strength, -deg_to_rad(maximum_visual_lean_degrees), deg_to_rad(maximum_visual_lean_degrees))
		_visual_lean = lerpf(_visual_lean, target_lean, _exp_smoothing(visual_sway_smoothing, delta))
		_visual.rotation.z = _visual_lean


func _reset_character() -> void:
	global_transform = _spawn_transform
	velocity = Vector3.ZERO
	_jumps_used = 0
	_jump_buffer = 0.0
	_coyote_timer = 0.0
	_was_supported_last_frame = false
	_is_sprinting = false


func _exp_smoothing(speed: float, delta: float) -> float:
	return 1.0 - exp(-maxf(0.0, speed) * delta)


func is_sprinting() -> bool:
	return _is_sprinting


func get_planar_speed() -> float:
	return _last_planar_speed
