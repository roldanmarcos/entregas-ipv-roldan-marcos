extends PlayerState

@export var jumps_limit: int = 1
@export var double_jump_speed_factor: float = 1.0

var jumps: int = 0


func enter() -> void:
	character.consume_coyote_time()
	character.consume_jump_buffer()
	if character.request_air_jump:
		character.request_air_jump = false
		jumps = 1
		_execute_air_jump()
	else:
		jumps = 0
		_execute_ground_jump()


func exit() -> void:
	jumps = 0


func _execute_ground_jump() -> void:
	character.velocity.y = -character.jump_speed
	character._play_animation(&"jump")
	character.emit_ground_jump_fx()


func _execute_air_jump() -> void:
	character.velocity.y = -character.jump_speed * double_jump_speed_factor
	character._play_animation(&"jump")
	character.emit_double_jump_fx()


func handle_input(event: InputEvent) -> void:
	if (
		event.is_action_pressed(&"dash") &&
		character.h_movement_direction != 0
	):
		finished.emit(&"dash")
	elif event.is_action_released(&"jump"):
		# Envolvente ADSR (Release): soltar el botón temprano recorta la altura del salto
		character.cut_jump_velocity()
	elif event.is_action_pressed(&"jump"):
		if jumps < jumps_limit:
			jumps += 1
			_execute_air_jump()
		else:
			# Jump Buffering: memoriza la intención de saltar justo antes de aterrizar
			character.buffer_jump()


func update(delta: float) -> void:
	character._handle_weapon_actions(delta)
	character._handle_move_input(delta)
	if character.h_movement_direction == 0:
		character._handle_deacceleration(delta)
	character._apply_movement(delta)

	if character.is_on_floor_raycasted() and character.velocity.y >= 0.0:
		# Si el jugador presionó salto justo antes de tocar el piso, salta en el acto
		if character.consume_jump_buffer():
			jumps = 0
			_execute_ground_jump()
			return
		if character.h_movement_direction == 0:
			finished.emit(&"idle")
		else:
			finished.emit(&"walk")
	else:
		if character.velocity.y > 0.0:
			character._play_animation(&"fall")
		else:
			character._play_animation(&"jump")


func handle_event(event: StringName, ...values: Array) -> void:
	match event:
		&"hit", &"healed":
			character.sum_hp(values.front())
		&"hp_changed":
			if values.front() == 0:
				finished.emit(&"dead")


func _on_animation_finished(_anim_name: StringName) -> void:
	return
