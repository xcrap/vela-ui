#include "vela_ui.h"
#include <assert.h>
#include <math.h>
#include <string.h>
#include <stdio.h>
#define INPUT(s) ((const uint8_t *)(s)), (sizeof(s)-1)

int main(void) {
    assert(!blood_thread_enter());
    assert(bloodui_cabi_version()==2);
    uint64_t e=bloodui_cabi_engine_new();
    assert(e && !bloodui_cabi_window_new(e,-1,50,1,0,NULL,0));
    assert(!bloodui_cabi_window_new(e,20,20,NAN,0,NULL,0));
    assert(!bloodui_cabi_window_new(e,20,20,1,0,INPUT("a\0b")));
    uint64_t w=bloodui_cabi_window_new(e,200,100,2,0,INPUT("Açores"));
    assert(w && bloodui_cabi_window_set_title(e,w,INPUT("Title")));
    assert(bloodui_cabi_window_set_scale_factor(e,w,1));
    assert(bloodui_cabi_window_resize(e,w,300,150));
    VelaBounds b;
    assert(bloodui_cabi_window_viewport(e,w,&b) && b.width==300);
    VelaStyle root={.width_kind=2,.width=1,.height_kind=2,.height=1,
                    .flags=1|16|32,.padding_x=10,.padding_y=8,.background=0x203040ff};
    assert(!bloodui_cabi_node_push(e,w,0,&root,NULL,0,0));
    assert(bloodui_cabi_frame_begin(e,w));
    assert(!bloodui_cabi_node_push(e,w,1,&root,NULL,0,0));
    assert(bloodui_cabi_node_push(e,w,0,&root,NULL,0,5)==1);
    VelaStyle child={.width_kind=1,.width=96,.height_kind=1,.height=45,.flags=32,.background=0x00ff00ff};
    assert(bloodui_cabi_node_push(e,w,1,&child,INPUT("你好"),9)==2);
    assert(bloodui_cabi_frame_end(e,w) && bloodui_cabi_present(e,w));
    assert(!bloodui_cabi_frame_end(e,w));
    assert(bloodui_cabi_node_bounds(e,w,2,&b) && b.x==10 && b.y==8 && b.width==96);
    assert(bloodui_cabi_scene_batch_count(e,w)>0 && bloodui_cabi_scene_quad_count(e,w)==2);
    VelaQuad quad;
    assert(bloodui_cabi_scene_quad_at(e,w,1,&quad) && quad.g==1 && quad.a==1);
    assert(!bloodui_cabi_scene_quad_at(e,w,2,&quad));
    uint64_t hits[2]={0};
    assert(bloodui_cabi_hit_test_all(e,w,10,8,hits,1)==2 && hits[0]==9 && hits[1]==0);
    assert(bloodui_cabi_hit_test(e,w,106,8)==5);
    VelaEvent event={.kind=1,.detail=1,.x=20,.y=30};
    assert(bloodui_cabi_push_mouse_event(e,w,&event));
    assert(bloodui_cabi_push_key_event(e,w,4,0,0,INPUT("e"),INPUT("é")));
    assert(bloodui_cabi_poll_event(e,w,0,&event,NULL,0)==1 && event.kind==1);
    assert(bloodui_cabi_poll_event(e,w,0,&event,NULL,0)==2 && event.text_len==2);
    uint8_t buf[3];
    assert(bloodui_cabi_poll_event(e,w,0,&event,buf,3)==1 && !memcmp(buf,"eé",3));
    assert(!bloodui_cabi_poll_event(e,w,0,&event,NULL,0));
    VelaMetrics metrics;
    assert(bloodui_cabi_measure_text(e,w,INPUT("Vela UI"),18,20,&metrics) && metrics.lines>1);
    VelaGlyph glyphs[4];
    assert(bloodui_cabi_shape_text(e,w,INPUT("éa"),14,NULL,0)==2);
    assert(bloodui_cabi_shape_text(e,w,INPUT("éa"),14,glyphs,4)==2 && glyphs[1].byte_index==2);
    assert(bloodui_cabi_window_free(e,w) && !bloodui_cabi_window_free(e,w));
    assert(!bloodui_cabi_window_viewport(e,w,&b));
    assert(bloodui_cabi_engine_free(e) && !bloodui_cabi_engine_free(e));
    blood_thread_leave();
    puts("Vela UI ABI v2 passed");
}
