shader_type canvas_item;

// Shader 2D (canvas_item) de feedback visual para el salto del personaje.
// - flash_amount + flash_color: destello breve en el doble salto o aterrizaje fuerte.
// - rim_amount + rim_color: contorno energético sutil durante el impulso del doble salto.
// Respeta el modulate / self_modulate original del nodo mediante v_modulate.

uniform float flash_amount : hint_range(0.0, 1.0) = 0.0;
uniform vec4 flash_color : source_color = vec4(0.65, 0.95, 1.0, 1.0);

uniform float rim_amount : hint_range(0.0, 1.0) = 0.0;
uniform vec4 rim_color : source_color = vec4(0.35, 0.88, 1.0, 1.0);

varying vec4 v_modulate;

void vertex() {
	v_modulate = COLOR;
}

void fragment() {
	vec2 px = TEXTURE_PIXEL_SIZE;
	vec4 tex = texture(TEXTURE, UV);

	// Contorno energético de 1px alrededor de la silueta durante el doble salto
	float outline = 0.0;
	if (rim_amount > 0.01 && tex.a < 0.1) {
		float a_r = texture(TEXTURE, UV + vec2(px.x, 0.0)).a;
		float a_l = texture(TEXTURE, UV - vec2(px.x, 0.0)).a;
		float a_u = texture(TEXTURE, UV + vec2(0.0, px.y)).a;
		float a_d = texture(TEXTURE, UV - vec2(0.0, px.y)).a;
		outline = clamp(a_r + a_l + a_u + a_d, 0.0, 1.0) * rim_amount;
	}

	vec3 rgb = tex.rgb;
	if (flash_amount > 0.01) {
		float pulse = 0.9 + 0.1 * sin(TIME * 30.0);
		rgb = mix(rgb, flash_color.rgb * 1.2 * pulse, flash_amount);
	}

	vec4 body_col = vec4(rgb, tex.a) * v_modulate;
	vec4 rim_col = vec4(rim_color.rgb, outline * rim_color.a);

	COLOR = tex.a > 0.1 ? body_col : rim_col;
}
