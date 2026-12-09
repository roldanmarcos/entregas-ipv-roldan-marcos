extends CharacterBody2D
class_name Player

# Señales que sirven para comunicar el estado del Player
# a los elementos conectados.

## Señal que indica que el personaje fue golpeado
signal hit(amount: int)
## Señal que indica que el personaje fue curado
@warning_ignore("unused_signal")
signal healed(amount: int)
## Señal que indica cambio de estado en la salud del personaje
signal hp_changed(current_hp: int, max_hp: int)
signal mana_changed(current_mana, max_mana)
signal stamina_changed(current_stamina, max_stamina)
## Señal emitida al morir
@warning_ignore("unused_signal")
signal died()

const JUMP_FX_SHADER: Shader = preload("res://src/resources/shaders/JumpFX.gdshader")
const JUMP_SFX_STREAMS: Array[AudioStream] = [
	preload("res://assets/sound/sfx/jump/12_human_jump_1.wav"),
	preload("res://assets/sound/sfx/jump/12_human_jump_2.wav"),
	preload("res://assets/sound/sfx/jump/12_human_jump_3.wav"),
]
const LAND_SFX_STREAMS: Array[AudioStream] = [
	preload("res://assets/sound/sfx/jump/13_human_jump_land_1.wav"),
	preload("res://assets/sound/sfx/jump/13_human_jump_land_2.wav"),
]

@onready var player_sfx: AudioStreamPlayer2D = $PlayerSfx
@onready var weapon_manager: Node = $WeaponManager
@onready var body_animations: AnimationPlayer = $BodyAnimations
@onready var body_pivot: Node2D = $BodyPivot
@onready var body: Sprite2D = %Body
@onready var floor_raycasts: Array = $FloorRaycasts.get_children()
@onready var jump_sfx_player: AudioStreamPlayer = get_node_or_null("JumpSfx")
@onready var jump_particles: GPUParticles2D = get_node_or_null("BodyPivot/JumpParticles")
@onready var double_jump_particles: GPUParticles2D = get_node_or_null("BodyPivot/DoubleJumpParticles")
@onready var land_particles: GPUParticles2D = get_node_or_null("BodyPivot/LandParticles")

@export var acceleration: float = 3750.0 # Lo multiplicamos por delta, asi que es 60.0 / (1.0 / 60.0)
@export var h_speed_limit: float = 300.0
@export var jump_speed: int = 500
@export var friction_weight: float = 6.25 # Lo multiplicamos por delta, asi que es 0.1 / (1.0 / 60.0)
@export var gravity: float = 600.0 # Equivalente a 10.0 por frame a 60fps (como en la demo Clase 9)
@export var push_force: float = 80.0
@export var fire_sfx: AudioStream

@export_group("Game Feel - Salto")
## Ventana de gracia (segundos) para saltar tras abandonar un borde (Coyote Time)
@export var coyote_time: float = 0.10
## Ventana de anticipación (segundos) para memorizar el salto antes de aterrizar (Jump Buffer)
@export var jump_buffer_time: float = 0.12
## Recorte suave de velocidad ascendente al soltar el botón de salto (Envolvente ADSR - Release)
@export_range(0.1, 1.0, 0.05) var jump_cut_multiplier: float = 0.65
## Umbral de |velocity.y| considerado ápice del salto (Apex Hang Time)
@export var apex_velocity_threshold: float = 40.0
## Multiplicador de gravedad en el ápice para sensación ágil y controlable
@export_range(0.2, 1.0, 0.05) var apex_gravity_multiplier: float = 0.72
## Boost de aceleración horizontal en el ápice para micro-ajustes en el aire
@export var apex_accel_boost: float = 1.15
## Multiplicador de gravedad en caída (firme pero fiel al arco liviano de la demo)
@export var fall_gravity_multiplier: float = 1.15
## Velocidad terminal de caída
@export var max_fall_speed: float = 420.0

@export_group("Juiciness - Salto")
## Velocidad con la que el personaje recupera su proporción tras Squash & Stretch
@export var squash_recovery_speed: float = 16.0
## Velocidad de caída mínima para activar micro screen-shake y destello de impacto
@export var heavy_land_speed_threshold: float = 260.0

@export var max_hp: int = 10
var hp: int = max_hp

@export var max_mana: float = 5.0
var mana: float = max_mana

@export var mana_recovery_time: float = 5.0
@export var mana_recovery_delay: float = 1.0

@export var max_stamina: float = 10.0
var stamina: float = max_stamina

@export var stamina_recovery_time: float = 5.0
@export var stamina_recovery_delay: float = 0.5

var projectile_container: Node
var h_movement_direction: int = 0
var facing: float = 1.0

## Estado interno de Game Feel y Juiciness del salto
var coyote_timer: float = 0.0
var jump_buffer_timer: float = 0.0
var request_air_jump: bool = false
var was_grounded: bool = true
var peak_fall_speed: float = 0.0
var squash_scale: Vector2 = Vector2.ONE
var jump_fx_material: ShaderMaterial
var jump_fx_tween: Tween
var camera_ref: Camera2D

## Flag de ayuda para saber identificar el estado de actividad
var dead: bool = false


func _ready() -> void:
	_setup_jump_shader()
	_find_camera()
	initialize()


func _setup_jump_shader() -> void:
	if body.material is ShaderMaterial and (body.material as ShaderMaterial).shader == JUMP_FX_SHADER:
		jump_fx_material = body.material as ShaderMaterial
	else:
		jump_fx_material = ShaderMaterial.new()
		jump_fx_material.shader = JUMP_FX_SHADER
		body.material = jump_fx_material


func _find_camera() -> void:
	for child in get_children():
		if child is Camera2D:
			camera_ref = child
			break


func initialize(_projectile_container: Node = get_parent()) -> void:
	self.projectile_container = _projectile_container
	weapon_manager.projectile_container = projectile_container
	for weapon_scene in GameState.weapons_stash:
		add_weapon(weapon_scene)
	GameState.set_current_player(self)


func _physics_process(delta: float) -> void:
	if coyote_timer > 0.0:
		coyote_timer = max(0.0, coyote_timer - delta)
	if jump_buffer_timer > 0.0:
		jump_buffer_timer = max(0.0, jump_buffer_timer - delta)

	# Recuperación elástica de Squash & Stretch anclada en los pies (BodyPivot)
	squash_scale = squash_scale.lerp(Vector2.ONE, min(1.0, squash_recovery_speed * delta))
	body_pivot.scale = Vector2(facing * squash_scale.x, squash_scale.y)


# Interfaz para agregar un arma nueva, delega al WeaponManager.
func add_weapon(weapon_scene: PackedScene) -> void:
	weapon_manager.add_weapon(weapon_scene)


func _handle_weapon_actions(delta: float, can_attack: bool = true) -> void:
	weapon_manager.update_weapon(delta, self, can_attack)
	if can_attack and Input.is_action_just_pressed(&"attack_weapon1"):
		_fire_audio()


func _handle_move_input(delta: float) -> void:
	h_movement_direction = int(
		Input.is_action_pressed(&"move_right")) - int(Input.is_action_pressed(&"move_left")
	)
	if h_movement_direction != 0:
		var accel: float = acceleration
		# En el ápice del salto damos un pequeño boost de control aéreo
		if !is_on_floor_raycasted() and abs(velocity.y) < apex_velocity_threshold:
			accel *= apex_accel_boost

		velocity.x = clamp(
			velocity.x + (h_movement_direction * accel * delta),
			-h_speed_limit,
			h_speed_limit
		)
		# Giramos el sprite preservando el Squash & Stretch actual
		facing = 1.0 - 2.0 * float(h_movement_direction < 0)
		body_pivot.scale.x = facing * squash_scale.x


func _handle_deacceleration(delta: float) -> void:
	velocity.x = lerp(velocity.x, 0.0, friction_weight * delta) if abs(velocity.x) > 1 else 0


func _apply_movement(delta: float) -> void:
	# Gravedad asimétrica: más ligera en el ápice (Apex Hang Time), más pesada al caer
	var grav_mult: float = 1.0
	if !is_on_floor_raycasted():
		if abs(velocity.y) < apex_velocity_threshold:
			grav_mult = apex_gravity_multiplier
		elif velocity.y > 0.0:
			grav_mult = fall_gravity_multiplier
	velocity.y = min(velocity.y + gravity * grav_mult * delta, max_fall_speed)

	# Basado en https://youtu.be/SJuScDavstM
	for i in get_slide_collision_count():
		var collision: KinematicCollision2D = get_slide_collision(i)
		if collision.get_collider() is RigidBody2D:
			var collision_normal: Vector2 = collision.get_normal()
			var velocity_alignment: float = float(
				collision_normal.dot(-velocity.normalized()) > 0.0
			)
			collision.get_collider().apply_central_impulse(
				-collision_normal.slerp(-velocity.normalized(), 0.5) * push_force * velocity_alignment
			)

	move_and_slide()

	# Actualización de Coyote Time y detección exacta de aterrizaje
	var now_grounded: bool = is_on_floor_raycasted()
	if now_grounded:
		coyote_timer = coyote_time
		if !was_grounded and peak_fall_speed > 55.0:
			_on_landed(peak_fall_speed)
		peak_fall_speed = 0.0
	else:
		peak_fall_speed = max(peak_fall_speed, velocity.y)
	was_grounded = now_grounded


## Feedback integral de aterrizaje proporcional a la velocidad de impacto
func _on_landed(impact_speed: float) -> void:
	var impact: float = clamp((impact_speed - 55.0) / max(max_fall_speed - 55.0, 1.0), 0.15, 1.0)

	# Squash sutil y proporcional al impacto (fiel a la estética pixel art de la demo)
	apply_squash(Vector2(
		lerp(1.12, 1.26, impact),
		lerp(0.88, 0.76, impact)
	))

	# Ráfaga lateral de polvo en los pies
	if land_particles != null:
		land_particles.restart()
		land_particles.emitting = true

	# Audio de aterrizaje dinámico (fiel al tono agudo y sutil de la demo)
	play_land_sfx(impact)

	# Micro screen-shake y destello sutil en aterrizajes pesados
	if impact_speed >= heavy_land_speed_threshold:
		add_camera_trauma(lerp(0.14, 0.30, impact), Vector2.DOWN, lerp(1.2, 3.0, impact))
		trigger_jump_shader_fx(Color(0.92, 0.88, 0.82, 1.0), 0.10, 0.25, 0.0)


## Helpers de Game Feel del salto (Coyote Time, Jump Buffer, ADSR Release)
func can_coyote_jump() -> bool:
	return is_on_floor_raycasted() or coyote_timer > 0.0


func consume_coyote_time() -> void:
	coyote_timer = 0.0


func buffer_jump() -> void:
	jump_buffer_timer = jump_buffer_time


func has_buffered_jump() -> bool:
	return jump_buffer_timer > 0.0


func consume_jump_buffer() -> bool:
	if jump_buffer_timer > 0.0:
		jump_buffer_timer = 0.0
		return true
	return false


func cut_jump_velocity() -> void:
	if velocity.y < 0.0:
		velocity.y *= jump_cut_multiplier


## Helpers de Juiciness visual, partículas, audio y shader del salto
func apply_squash(target_scale: Vector2) -> void:
	squash_scale = target_scale
	body_pivot.scale = Vector2(facing * squash_scale.x, squash_scale.y)


func emit_ground_jump_fx() -> void:
	apply_squash(Vector2(0.84, 1.20))
	if jump_particles != null:
		jump_particles.restart()
		jump_particles.emitting = true
	play_jump_sfx(false)


func emit_double_jump_fx() -> void:
	apply_squash(Vector2(0.80, 1.24))
	if jump_particles != null:
		jump_particles.restart()
		jump_particles.emitting = true
	if double_jump_particles != null:
		double_jump_particles.restart()
		double_jump_particles.emitting = true
	trigger_jump_shader_fx(Color(0.78, 0.84, 0.96, 1.0), 0.18, 0.45, 0.75)
	play_jump_sfx(true)


func trigger_jump_shader_fx(
	color: Color,
	duration: float = 0.20,
	flash_peak: float = 0.65,
	rim_peak: float = 0.90
) -> void:
	if jump_fx_material == null:
		return
	if jump_fx_tween != null:
		jump_fx_tween.kill()
	jump_fx_material.set_shader_parameter("flash_color", color)
	jump_fx_material.set_shader_parameter("rim_color", color)
	jump_fx_material.set_shader_parameter("flash_amount", flash_peak)
	jump_fx_material.set_shader_parameter("rim_amount", rim_peak)
	jump_fx_tween = create_tween()
	jump_fx_tween.tween_method(
		func(t: float) -> void:
			jump_fx_material.set_shader_parameter("flash_amount", flash_peak * t)
			jump_fx_material.set_shader_parameter("rim_amount", rim_peak * t),
		1.0,
		0.0,
		duration
	).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func play_jump_sfx(is_double_jump: bool) -> void:
	if jump_sfx_player == null or JUMP_SFX_STREAMS.is_empty():
		return
	jump_sfx_player.stream = JUMP_SFX_STREAMS[randi() % JUMP_SFX_STREAMS.size()]
	if is_double_jump:
		jump_sfx_player.volume_db = -5.0
		jump_sfx_player.pitch_scale = randf_range(1.62, 1.76)
	else:
		jump_sfx_player.volume_db = -5.0
		jump_sfx_player.pitch_scale = randf_range(1.42, 1.58)
	jump_sfx_player.play()


func play_land_sfx(impact: float) -> void:
	if jump_sfx_player == null or LAND_SFX_STREAMS.is_empty():
		return
	jump_sfx_player.stream = LAND_SFX_STREAMS[randi() % LAND_SFX_STREAMS.size()]
	jump_sfx_player.volume_db = lerp(-16.0, -10.0, impact)
	jump_sfx_player.pitch_scale = lerp(2.1, 1.8, impact) * randf_range(0.96, 1.04)
	jump_sfx_player.play()


func add_camera_trauma(amount: float, impulse_dir: Vector2 = Vector2.ZERO, kick_strength: float = 3.5) -> void:
	if camera_ref != null and camera_ref.has_method("add_trauma"):
		camera_ref.add_trauma(amount, impulse_dir, kick_strength)


## Función is_on_floor() custom que agrega chequeo de raycasts
## para expandir la ventana de chequeo de piso
func is_on_floor_raycasted() -> bool:
	var is_colliding: bool = is_on_floor()
	for raycast in floor_raycasts:
		raycast.force_raycast_update()
		is_colliding = is_colliding || raycast.is_colliding()
	return is_colliding


func notify_hit(amount: int = 1) -> void:
	hit.emit(amount)


func sum_hp(amount: int) -> void:
	hp = clamp(hp + amount, 0, max_hp)
	hp_changed.emit(hp, max_hp)
	print("hp_changed %s %s" % [hp, max_hp])


var mana_regen_tween: Tween

func sum_mana(amount: float) -> void:
	_update_passive_prop(
		clamp(mana + amount, 0.0, max_mana),
		max_mana,
		&"mana",
		mana_changed
	)
	if mana < max_mana:
		if mana_regen_tween:
			mana_regen_tween.kill()
		mana_regen_tween = create_tween()
		var duration: float = (max_mana - mana) * mana_recovery_time / max_mana
		mana_regen_tween.tween_method(
			_update_passive_prop.bind(max_mana, &"mana", mana_changed),
			mana, max_mana, duration,
		).set_delay(mana_recovery_delay)


var stamina_regen_tween: Tween

func sum_stamina(amount: float) -> void:
	_update_passive_prop(
		clamp(stamina + amount, 0.0, max_stamina),
		max_stamina,
		&"stamina",
		stamina_changed
	)
	if stamina < max_stamina:
		if stamina_regen_tween:
			stamina_regen_tween.kill()
		stamina_regen_tween = create_tween()
		var duration: float = (max_stamina - stamina) * stamina_recovery_time / max_stamina
		stamina_regen_tween.tween_method(
			_update_passive_prop.bind(max_stamina, &"stamina", stamina_changed),
			stamina,
			max_stamina,
			duration
		).set_delay(stamina_recovery_delay)


func _update_passive_prop(
	amount: float,
	max_amount: float,
	property: StringName,
	updated_signal: Signal
) -> void:
	set(property, amount)
	updated_signal.emit(amount, max_amount)


func _remove() -> void:
	set_physics_process(false)
	collision_layer = 0


func _play_animation(animation: StringName) -> void:
	if body_animations.has_animation(animation):
		body_animations.play(animation)


func _fire_audio():
	player_sfx.stream = fire_sfx
	player_sfx.play()
