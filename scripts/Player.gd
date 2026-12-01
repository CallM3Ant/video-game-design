extends CharacterBody3D


const SPEED = 5.0
const JUMP_VELOCITY = 4.5


func _physics_process(delta: float) -> void:

	var inputVector := Input.get_vector("left", "right", "back", "forward")
	
	else:
		inputx = false
	if input.z != 0:
		inputz = true
	else:
		inputz = false
	if inputx and inputz:
		apply_central_force((twist_pivot.basis * input * 1200.0 * delta) * (1/sqrt(2)))
	else:
		apply_central_force(twist_pivot.basis * input * 1200.0 * delta )
	
	#The is_action_just_pressed and the "ui_cancel",  
	#checks if the esc key was pressed.
	if Input.is_action_just_pressed("ui_cancel"):
		#If the esc key is pressed, make our mouse able to leave the game window
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
		#If the left click button is pressed, we go back into the game
	elif Input.is_action_just_pressed("left_click"):
		Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
	#Lets us access twistpivot's properties and functions(already premade with godot)
	twist_pivot.rotate_y(twist_input)
	
	
	
	mesh.global_position = global_position
	mesh.global_rotation = Vector3(0, twist_pivot.global_rotation.y + PI, 0)
	
	
	#Gets the pitchpivot properties and got the rotation function for x
	#Then we pass in the information holding the mouse's vertical motion
	pitch_pivot.rotate_x(pitch_input)
	
	#Gets access to the information of rotation in the pitchpivot
	#Which holds the rotations(in radians) for the x, y, and z axis
	#Clamp is a function that requires 3 paramters, the input you want to modify
	#The Minimum value, and the Maximum value
	#If the input given reachs anything lower than the minimum value,
	#it will just return the minimum value, not the lower than minimum value
	#If the input given reachs anything higher than the maximum value, 
	#it will just return the maximum value, not the higher than maximum value.
	#In our case, the minimum value is -0.5 radians and 
	#the maximum value is 0.5 radians.
	
	pitch_pivot.rotation.x = clamp(pitch_pivot.rotation.x, 
	#converts degrees into radians, the unit used for rotations
	deg_to_rad(-45),
	deg_to_rad(50)
	 )
	#This makes it so that once you reach the maximum or minimum value, 
	#the camera does not continue moving in the last direction your mouse was moving in
	twist_input = 0.0
	pitch_input = 0.0
