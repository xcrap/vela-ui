#pragma once
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
// The v2 interchange layout. Handles are thread-affine. Text arguments are
// borrowed UTF-8 bytes. The engine copies data retained beyond each call.
typedef struct {
    float width, height;
    uint32_t width_kind, height_kind, flags, background, text_color, border_color;
    float gap, padding_x, padding_y, margin, border, radius, text_size, grow, shrink;
} VelaStyle;
typedef struct { float x,y,width,height; } VelaBounds;
typedef struct { VelaBounds bounds; float r,g,b,a; uint64_t order; } VelaQuad;
typedef struct { uint32_t kind,detail,modifiers; float x,y; uint64_t key_len,text_len; } VelaEvent;
typedef struct { float width,ascent,descent; uint64_t lines; } VelaMetrics;
typedef struct { uint64_t byte_index; uint32_t id; float x,y,advance; } VelaGlyph;
int32_t blood_thread_enter(void);
void blood_thread_leave(void);
uint32_t bloodui_cabi_version(void);
uint64_t bloodui_cabi_engine_new(void);
bool bloodui_cabi_engine_free(uint64_t);
uint64_t bloodui_cabi_window_new(uint64_t,float,float,float,uint32_t,const uint8_t*,size_t);
bool bloodui_cabi_window_free(uint64_t,uint64_t);
bool bloodui_cabi_window_resize(uint64_t,uint64_t,float,float);
bool bloodui_cabi_window_set_title(uint64_t,uint64_t,const uint8_t*,size_t);
bool bloodui_cabi_window_set_scale_factor(uint64_t,uint64_t,float);
bool bloodui_cabi_window_viewport(uint64_t,uint64_t,VelaBounds*);
bool bloodui_cabi_frame_begin(uint64_t,uint64_t);
uint64_t bloodui_cabi_node_push(uint64_t,uint64_t,uint64_t,const VelaStyle*,const uint8_t*,size_t,uint64_t);
bool bloodui_cabi_frame_end(uint64_t,uint64_t);
bool bloodui_cabi_present(uint64_t,uint64_t);
bool bloodui_cabi_node_bounds(uint64_t,uint64_t,uint64_t,VelaBounds*);
uint64_t bloodui_cabi_scene_batch_count(uint64_t,uint64_t);
uint64_t bloodui_cabi_scene_quad_count(uint64_t,uint64_t);
bool bloodui_cabi_scene_quad_at(uint64_t,uint64_t,uint64_t,VelaQuad*);
uint64_t bloodui_cabi_hit_test(uint64_t,uint64_t,float,float);
uint64_t bloodui_cabi_hit_test_all(uint64_t,uint64_t,float,float,uint64_t*,size_t);
bool bloodui_cabi_push_mouse_event(uint64_t,uint64_t,const VelaEvent*);
bool bloodui_cabi_push_key_event(uint64_t,uint64_t,uint32_t,uint32_t,uint32_t,const uint8_t*,size_t,const uint8_t*,size_t);
uint32_t bloodui_cabi_poll_event(uint64_t,uint64_t,uint64_t,VelaEvent*,uint8_t*,size_t);
bool bloodui_cabi_measure_text(uint64_t,uint64_t,const uint8_t*,size_t,float,float,VelaMetrics*);
uint64_t bloodui_cabi_shape_text(uint64_t,uint64_t,const uint8_t*,size_t,float,VelaGlyph*,size_t);
#ifdef __cplusplus
}
#endif
