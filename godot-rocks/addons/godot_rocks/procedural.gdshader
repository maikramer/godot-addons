shader_type spatial;

uniform vec2 snow_line = vec2(-1.0, 0.0);
uniform vec3 quarry_climate = vec3(0.0, 0.36, 0.0);

#define PROCEDURAL_STONE
#include "res://addons/godot_rocks/stone.gdshaderinc"
