// Redraws whatever is already on screen, thrown a few pixels out of place.
//
// This is how the screen shakes in a room the camera cannot move in: see
// slide_picture() in 00_Globals/camera_effects.gd.
shader_type canvas_item;
render_mode unshaded;

uniform sampler2D screen : hint_screen_texture, repeat_disable, filter_nearest;

// How far the picture is thrown, in pixels. Positive is right and down, which is the
// way the camera would have moved, so the picture itself goes left and up.
uniform vec2 slide;

void fragment() {
	vec2 uv = SCREEN_UV + slide * SCREEN_PIXEL_SIZE;
	// There is no picture past the edge, so what is just inside it is folded back out.
	COLOR = textureLod(screen, 1.0 - abs(1.0 - abs(uv)), 0.0);
}
