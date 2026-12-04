extends CharacterBody3D


const SPEED = 5.0
const JUMP_VELOCITY = 4.5


func _physics_process(delta: float) -> void:

	var inputVector := Input.get_vector("left", "right", "back", "forward")
	
	
	#The is_action_just_pressed and the "ui_cancel",  
	#checks if the esc key was pressed.
	if Input.is_action_just_pressed("ui_cancel"):
		#If the esc key is pressed, make our mouse able to leave the game window
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
		#If the left click button is pressed, we go back into the game
	elif Input.is_action_just_pressed("left_click"):
		Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)

	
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
	
