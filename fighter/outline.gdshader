// Inverted-hull outline for characters and their props (docs/STYLE.md:
// near-black outlines, constant width on screen). Used as a next_pass on
// the model's toon materials by FighterVisual. Visual only.
shader_type spatial;
render_mode unshaded, cull_front, depth_draw_opaque, shadows_disabled;

uniform vec4 outline_color : source_color = vec4(0.04, 0.04, 0.06, 1.0);
// Outline width in normalized screen units (2.0 = full screen height).
uniform float width = 0.005;

void vertex() {
	vec4 clip = PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	vec3 n = (MODELVIEW_MATRIX * vec4(NORMAL, 0.0)).xyz;
	vec2 dir = (PROJECTION_MATRIX * vec4(n, 0.0)).xy;
	float len = length(dir);
	if (len > 0.0001) {
		// Multiply by w so the push is the same size on screen at any distance.
		clip.xy += dir / len * width * clip.w;
	}
	POSITION = clip;
}

void fragment() {
	ALBEDO = outline_color.rgb;
}
