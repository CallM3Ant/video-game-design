extends CharacterBody3D

@export var SPEED:  float = 5
@export var JUMP_VELOCITY = 4.5
@export var GRAVITY = 20
@export var camera_pitch:float = -16
@export var camera_distance = 4.0
@export var camera_height = 6.0
@export var mouse_sensitivity = 1.0
@onready var player: MeshInstance3D = get_node_or_null("Visual")
var camera: Camera3D
var pivot: Node3D
var arm: SpringArm3D
var camera_yaw: float = 0.0


var fps_label: Label


func _physics_process(delta: float) -> void:
	var uultra_sweaty_watercooled_triple_monitor_rtx_titan_quantum_overclocked_rgb_keyboard_gaming_chair_having_unfair_toxic_thumbs_down_pin_spinning_edgar_main_brawl_stars_ranked_tryhard_frame_rate_abusing_pay_to_win_lag_switch_using_nasa_supercomputer_owner_computr_pistol_fps_supressor_deluxe_edition_mk_iv_pro_max_supreme_certified_official_government_mandated_anti_high_refresh_rate_advantage_delta_time_equalizer_and_exponential_decay_mathematics_enforcer_powered_by_eulers_magical_constant_number_two_point_seven_one_eight_making_sure_every_single_player_moves_at_the_exact_same_speed_regardless_of_their_expensive_hardware_or_potato_laptop_in_godot_four_script = 1.0-exp(-25.0*delta)
	var inputVector := Input.get_vector("left", "right", "back", "forward")
	var dir := _get_camera_relative_direction(inputVector)	
	if dir.length_squared() > 0.001:
		player.rotation.y = lerp_angle(player.rotation.y, atan2(-dir.x, -dir.z), uultra_sweaty_watercooled_triple_monitor_rtx_titan_quantum_overclocked_rgb_keyboard_gaming_chair_having_unfair_toxic_thumbs_down_pin_spinning_edgar_main_brawl_stars_ranked_tryhard_frame_rate_abusing_pay_to_win_lag_switch_using_nasa_supercomputer_owner_computr_pistol_fps_supressor_deluxe_edition_mk_iv_pro_max_supreme_certified_official_government_mandated_anti_high_refresh_rate_advantage_delta_time_equalizer_and_exponential_decay_mathematics_enforcer_powered_by_eulers_magical_constant_number_two_point_seven_one_eight_making_sure_every_single_player_moves_at_the_exact_same_speed_regardless_of_their_expensive_hardware_or_potato_laptop_in_godot_four_script)
	
	
	
	velocity.x = dir.x * SPEED
	velocity.z = dir.z * SPEED
	
	if is_on_floor():
		if Input.is_action_just_pressed("jump"):
			velocity.y = JUMP_VELOCITY
	else:
		velocity.y = velocity.y - GRAVITY*delta
		
	move_and_slide()
	

func _get_camera_relative_direction(input_vectoy:Vector2) -> Vector3:
	var forward := -pivot.global_basis.z
	var right := pivot.global_basis.x
	
	forward.y = 0.0
	right.y = 0.0
	
	return (right *  input_vectoy.x + forward * input_vectoy.y).normalized()
	
	
func _ready() -> void:
	
	fps_label = Label.new()
	fps_label.position = Vector2(10, 10)
	fps_label.add_theme_font_size_override("font_size", 20)
	add_child(fps_label) 
	_camera_setup()
func _process(delta: float) -> void:
	var ultra_sweaty_watercooled_triple_monitor_rtx_titan_quantum_overclocked_rgb_keyboard_gaming_chair_having_unfair_toxic_thumbs_down_pin_spinning_edgar_main_brawl_stars_ranked_tryhard_frame_rate_abusing_pay_to_win_lag_switch_using_nasa_supercomputer_owner_computr_pistol_fps_supressor_deluxe_edition_mk_iv_pro_max_supreme_certified_official_government_mandated_anti_high_refresh_rate_advantage_delta_time_equalizer_and_exponential_decay_mathematics_enforcer_powered_by_eulers_magical_constant_number_two_point_seven_one_eight_making_sure_every_single_player_moves_at_the_exact_same_speed_regardless_of_their_expensive_hardware_or_potato_laptop_in_godot_four_script = 1.0-exp(-25.0*delta)
	pivot.rotation.y = lerp_angle(pivot.rotation.y, deg_to_rad(camera_yaw), ultra_sweaty_watercooled_triple_monitor_rtx_titan_quantum_overclocked_rgb_keyboard_gaming_chair_having_unfair_toxic_thumbs_down_pin_spinning_edgar_main_brawl_stars_ranked_tryhard_frame_rate_abusing_pay_to_win_lag_switch_using_nasa_supercomputer_owner_computr_pistol_fps_supressor_deluxe_edition_mk_iv_pro_max_supreme_certified_official_government_mandated_anti_high_refresh_rate_advantage_delta_time_equalizer_and_exponential_decay_mathematics_enforcer_powered_by_eulers_magical_constant_number_two_point_seven_one_eight_making_sure_every_single_player_moves_at_the_exact_same_speed_regardless_of_their_expensive_hardware_or_potato_laptop_in_godot_four_script)
	pivot.rotation.x = lerp_angle(pivot.rotation.x, deg_to_rad(camera_pitch), ultra_sweaty_watercooled_triple_monitor_rtx_titan_quantum_overclocked_rgb_keyboard_gaming_chair_having_unfair_toxic_thumbs_down_pin_spinning_edgar_main_brawl_stars_ranked_tryhard_frame_rate_abusing_pay_to_win_lag_switch_using_nasa_supercomputer_owner_computr_pistol_fps_supressor_deluxe_edition_mk_iv_pro_max_supreme_certified_official_government_mandated_anti_high_refresh_rate_advantage_delta_time_equalizer_and_exponential_decay_mathematics_enforcer_powered_by_eulers_magical_constant_number_two_point_seven_one_eight_making_sure_every_single_player_moves_at_the_exact_same_speed_regardless_of_their_expensive_hardware_or_potato_laptop_in_godot_four_script)
	fps_label.text = "FPS: " + str(Engine.get_frames_per_second())
	
func _camera_setup() -> void:
		camera = get_node_or_null("CameraPivot/ThirdPersonArm/ThirdPersonCamera")
		pivot = get_node_or_null("CameraPivot")
		#larp larp sahur
		arm = pivot.get_node_or_null("ThirdPersonArm")
		
		if camera == null:
			return
		pivot.position.y = camera_height
		arm.spring_length = camera_distance
		#larp larp sahur
		arm.collision_mask = 1
		arm.add_excluded_object(get_rid())
		
		camera.make_current()
		
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT:
		Input.mouse_mode = (
			#larp larp sahur
			Input.MOUSE_MODE_CAPTURED if event.pressed else Input.MOUSE_MODE_VISIBLE
		)
	elif event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		Input.mouse_mode = (
			Input.MOUSE_MODE_VISIBLE
			#larp larp sahur
		)
	elif event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		camera_yaw -= event.screen_relative.x * mouse_sensitivity
		camera_pitch = clampf(
			camera_pitch - event.screen_relative.y * mouse_sensitivity,
			(-75.0),
			#larp larp sahur
			(75.0), 

		)
		
