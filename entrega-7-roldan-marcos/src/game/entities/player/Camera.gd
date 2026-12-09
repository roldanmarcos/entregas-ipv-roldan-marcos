extends Camera2D

@onready var player: Player = get_parent()

@export var max_offset_h: float
@export var max_offset_y: float
@export var base_offset: Vector2
@export var offset_speed: float
@export var min_zoom: Vector2
@export var max_zoom: Vector2
@export var zoom_speed: float

@export_group("Game Feel - Salto y Caída")
## Lookahead vertical sutil al caer rápido para anticipar plataformas
@export var fall_lookahead_y: float = 20.0
@export var shake_decay: float = 4.5
@export var max_shake_offset: Vector2 = Vector2(5.5, 4.5)
@export var kick_recovery_speed: float = 14.0

var target_offset: Vector2
var smooth_offset: Vector2
var trauma: float = 0.0
var kick_offset: Vector2 = Vector2.ZERO


## Agrega micro screen-shake e impulso direccional (usado en aterrizajes fuertes)
func add_trauma(amount: float, impulse_dir: Vector2 = Vector2.ZERO, kick_strength: float = 3.5) -> void:
	trauma = clamp(trauma + amount, 0.0, 1.0)
	if impulse_dir != Vector2.ZERO:
		kick_offset += impulse_dir.normalized() * kick_strength


## Cámara reactiva con lookahead horizontal/vertical, zoom dinámico y micro-shake
func _physics_process(delta: float) -> void:
	var velocity_factor: float = clamp(player.velocity.x / max(player.h_speed_limit, 1.0), -1.0, 1.0)
	var fall_factor: float = clamp((player.velocity.y - 120.0) / 340.0, 0.0, 1.0)

	target_offset = target_offset.lerp(
		base_offset + Vector2(
			velocity_factor * max_offset_h,
			abs(velocity_factor) * max_offset_y + fall_factor * fall_lookahead_y
		),
		offset_speed * delta
	)
	smooth_offset = smooth_offset.lerp(target_offset, offset_speed * delta)

	var shake_offset: Vector2 = Vector2.ZERO
	if trauma > 0.0:
		var shake_power: float = trauma * trauma
		shake_offset = Vector2(
			randf_range(-1.0, 1.0) * max_shake_offset.x * shake_power,
			randf_range(-1.0, 1.0) * max_shake_offset.y * shake_power
		)
		trauma = max(0.0, trauma - shake_decay * delta)

	kick_offset = kick_offset.lerp(Vector2.ZERO, min(1.0, kick_recovery_speed * delta))
	offset = smooth_offset + shake_offset + kick_offset

	var max_zoom_target: Vector2 = abs(velocity_factor) * max_zoom
	var target_zoom: Vector2 = Vector2.ONE / Vector2(
		max(min_zoom.x, max_zoom_target.x),
		max(min_zoom.y, max_zoom_target.y)
	)

	zoom = lerp(zoom, target_zoom, zoom_speed * delta)
