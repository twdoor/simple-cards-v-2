shader_type spatial;
render_mode cull_back, depth_draw_opaque;

uniform sampler2D front_atlas_texture : source_color, filter_nearest_mipmap, repeat_disable;
uniform sampler2D back_atlas_texture : source_color, filter_nearest_mipmap, repeat_disable;

#include "res://addons/simple_cards/card_3d/shaders/card_face_3d.gdshaderinc"
