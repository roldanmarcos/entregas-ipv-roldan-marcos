extends PlayerState


# Al entrar se activa primero la animación "idle"
func enter() -> void:
	character._play_animation(&"idle")


func exit() -> void:
	return


func handle_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"jump"):
		if character.can_coyote_jump():
			character.request_air_jump = false
			finished.emit(&"jump")
		else:
			# Si salió de un borde y venció el Coyote Time, aún puede usar su salto aéreo
			character.request_air_jump = true
			finished.emit(&"jump")


# En esta función vamos a manejar las acciones apropiadas para este estado
func update(delta: float) -> void:
	# Vamos a querer que se pueda disparar
	character._handle_weapon_actions(delta)

	# Si había un salto en buffer y ya está en el piso, saltamos inmediatamente
	if character.is_on_floor_raycasted() and character.consume_jump_buffer():
		character.request_air_jump = false
		finished.emit(&"jump")
		return

	# Vamos a permitir detectar inputs de movimiento
	character._handle_move_input(delta)
	# Para chequear si se realiza un movimiento
	if character.h_movement_direction != 0:
		# Y cambiamos el estado a walk
		finished.emit(&"walk")
	else:
		# Si no se realiza movimiento, desaceleramos y manejamos movimiento
		character._handle_deacceleration(delta)
		character._apply_movement(delta)

		# Y aplicamos la animación apropiada, ya sea idle o saltar/caer
		if character.is_on_floor_raycasted():
			character._play_animation(&"idle")
		else:
			if character.velocity.y > 0:
				character._play_animation(&"fall")
			else:
				character._play_animation(&"jump")


func _on_animation_finished(_anim_name: StringName) -> void:
	return


# En este callback manejamos, por el momento, solo los impactos
func handle_event(event: StringName, ...values: Array) -> void:
	match event:
		&"hit", &"healed":
			character.sum_hp(values.front())
		&"hp_changed":
			if values.front() == 0:
				finished.emit(&"dead")
