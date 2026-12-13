extends CharacterBody3D

var speed
var bhopspeed = 0 
var bhoptiming = 0
@export var WALK_SPEED = 5.0
@export var SPRINT_SPEED = 8.0
@export var JUMP_VELOCITY = 4.5
@export var SENSITIVITY = 0.003

const BOB_FREQ = 2.5
const BOB_AMPLITUDE = 0.10
var t_bob = 0.0

var first_step = false

var taps = 0
var bangtimer = 0
var imout: bool

@export var BASE_FOV = 75.0
@export var FOV_CHANGE = 1.5

var gravity = 10.6

var moving:bool = false
var footstep_can_play = true
var footstep_landed

var steptimer = 0

@onready var head = $Head
@onready var camera = $Head/Camera3D
var remembered = 0
func _ready():
	add_to_group(&"touch_walk")
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
	remembered = DisplayServer.window_get_mode()
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	DeltaruneSave.set_flag("sisu", true)

func _unhandled_input(event):
	if event is InputEventMouseMotion:
		head.rotate_y(-event.relative.x * SENSITIVITY)
		camera.rotate_x(-event.relative.y * SENSITIVITY)
		camera.rotation.x = clamp(camera.rotation.x, deg_to_rad(-80), deg_to_rad(80))

func _physics_process(delta):
	# Add the gravity.
	if not is_on_floor():
		velocity.y -= gravity * delta

	# Handle jump.
	if Input.is_action_pressed("jumop") and is_on_floor():
		velocity.y = JUMP_VELOCITY
	
	#handle sprint.
	if Input.is_action_pressed("shift"):
		speed = SPRINT_SPEED + bhopspeed
		if Input.is_action_just_pressed("jumop"):
			bhopspeed += 1
			if bhopspeed >= 13:
				bhopspeed = 13
		elif is_on_floor():
			bhoptiming += delta
			if bhoptiming >= 0.25:
				bhopspeed = 0
				bhoptiming = 0
	else:
		speed = WALK_SPEED

	# Get the input direction and handle the movement/deceleration.
	# As good practice, you should replace UI actions with custom gameplay actions.
	var input_dir = Input.get_vector("menu_left", "menu_right", "menu_up", "menu_down")
	var direction = (head.transform.basis * Vector3(input_dir.x, 0, input_dir.y)).normalized()
	if is_on_floor():
		if direction:
			moving = true
			velocity.x = direction.x * speed
			velocity.z = direction.z * speed
		else:
			moving = false
			velocity.x = lerpf(velocity.x, direction.x * speed, delta * 25.0)
			velocity.z = lerpf(velocity.z, direction.z * speed, delta * 25.0)
	else:
		velocity.x = lerpf(velocity.x, direction.x * speed, delta * 4.0)
		velocity.z = lerpf(velocity.z, direction.z * speed, delta * 4.0)
		
	#headbob
	handle_headbob(delta)
	
	#FOV
	var velocity_clamped = clamp(velocity.length(), 0.5, SPRINT_SPEED * 2)
	var target_fov = BASE_FOV + FOV_CHANGE * velocity_clamped
	if Input.is_action_pressed("shift"):
		camera.fov = lerpf(camera.fov, target_fov, delta * 10.0)
	else:
		camera.fov = lerpf(camera.fov, BASE_FOV, delta * 10.0)
	move_and_slide()
	
	footstep_landed = is_on_floor()

func handle_headbob(delta: float):
	var input = Input.get_vector("menu_left", "menu_right", "menu_up", "menu_down")
	if (not is_zero_approx(input.x) or not is_zero_approx(input.y)) and is_on_floor():
		t_bob += delta * velocity.length() * float(is_on_floor())     
		camera.transform.origin = lerp(camera.transform.origin, _headbob(t_bob), 0.5)
	else:
		camera.transform.origin = lerp(camera.transform.origin, Vector3.ZERO, 0.2)
		t_bob = 0

func _headbob(time):
	var headbob_pos = Vector3.ZERO
	headbob_pos.y = sin(time * BOB_FREQ) * BOB_AMPLITUDE
	headbob_pos.x = cos(time * BOB_FREQ / 2) * BOB_AMPLITUDE
	return headbob_pos

func _process(delta):
	if Input.is_action_pressed("menu_up") or Input.is_action_pressed("menu_down") or Input.is_action_pressed("menu_left") or Input.is_action_pressed("menu_right"):
		steptimer += delta
		if first_step == false:
			first_step = true
	else:
		steptimer = 0
		first_step = false
	if steptimer > 0.5 and is_on_floor():
		steptimer = 0
	elif Input.is_action_pressed("shift"):
		if steptimer > 0.3 and is_on_floor():
			steptimer = 0
