#import "Host.h"

@implementation VCNode
@end

bool bloodui_cabi_frame_begin(uint64_t e,uint64_t w) {
    @autoreleasepool {
        VCFrame *f=VCFind(e,w);
        if (!f) return false;
        f->nodes=[NSMutableArray new];
        f->building=YES;
        return true;
    }
}

uint64_t bloodui_cabi_node_push(uint64_t e,uint64_t w,uint64_t parent,const VelaStyle *s,
                               const uint8_t *text,size_t len,uint64_t hit) {
    @autoreleasepool {
        VCFrame *f=VCFind(e,w);
        if (!f || !f->building || parent>f->nodes.count || (!parent && f->nodes.count) ||
            !s || s->width_kind>2 || s->height_kind>2 || !extent(s->width) || !extent(s->height) ||
            !extent(s->gap) || !extent(s->padding_x) || !extent(s->padding_y) || !isfinite(s->margin) ||
            !extent(s->border) || !extent(s->radius) || !extent(s->text_size) ||
            !extent(s->grow) || !extent(s->shrink)) return 0;
        VCNode *n=[VCNode new];
        n->label=VCString(text,len);
        if (!n->label) return 0;
        n->style=*s;
        n->hit=hit;
        n->children=[NSMutableArray new];
        VCNode *p=parent?f->nodes[parent-1]:nil;
        if (!n->style.text_size) n->style.text_size=p?p->style.text_size:16;
        if (!(s->flags&64)) n->style.text_color=p?p->style.text_color:0x000000ff;
        if (p) {
            n->depth=p->depth+1;
            if (n->depth>256) return 0;
            [p->children addObject:n];
        }
        [f->nodes addObject:n];
        return f->nodes.count;
    }
}

static CGFloat length(uint32_t unit,CGFloat value,CGFloat parent,CGFloat natural) {
    return unit==1 ? value : unit==2 ? value*parent : natural;
}
static NSSize preferred(VCNode *n,NSSize available,bool root) {
    VelaStyle s=n->style;
    NSSize natural=n->rect.size;
    return NSMakeSize(length(s.width_kind,s.width,available.width,root?available.width:natural.width),
                      length(s.height_kind,s.height,available.height,root?available.height:natural.height));
}

// Measure bottom-up once, then distribute available space top-down.
static void measure(VCNode *n) {
    VelaStyle s=n->style;
    BOOL col=s.flags&1;
    NSSize natural=NSZeroSize;
    if (n->label.length)
        natural=[n->label sizeWithAttributes:@{NSFontAttributeName:[NSFont systemFontOfSize:s.text_size]}];
    unsigned count=0;
    for (VCNode *c in n->children) {
        if (c->style.flags&256) continue;
        NSSize v=preferred(c,NSZeroSize,false);
        v.width+=2*c->style.margin;
        v.height+=2*c->style.margin;
        if (col) { natural.height+=v.height; natural.width=MAX(natural.width,v.width); }
        else { natural.width+=v.width; natural.height=MAX(natural.height,v.height); }
        ++count;
    }
    CGFloat gap=count>1?(count-1)*s.gap:0;
    natural.width+=2*(s.padding_x+s.border)+(col?0:gap);
    natural.height+=2*(s.padding_y+s.border)+(col?gap:0);
    n->rect.size=natural;
}
static BOOL layout(VCFrame *f,VCNode *n,NSRect rect,NSRect clip) {
    VelaStyle s=n->style;
    if (s.flags&256) return YES;
    if (!extent(rect.size.width) || !extent(rect.size.height) ||
        !isfinite((float)rect.origin.x) || !isfinite((float)rect.origin.y)) return NO;
    n->visible=YES;
    n->rect=rect;
    n->clip=clip;
    [f->paint addObject:n];
    if ((s.flags&32) || s.border) [f->quads addObject:n];
    if (s.flags&16) clip=NSIntersectionRect(clip,rect);
    BOOL col=s.flags&1;
    NSRect inner=NSInsetRect(rect,s.padding_x+s.border,s.padding_y+s.border);
    NSSize space=inner.size;
    space.width=MAX(0,space.width);
    space.height=MAX(0,space.height);
    CGFloat cross=col?space.width:space.height;
    CGFloat free=col?space.height:space.width;
    CGFloat grow=0,shrink=0,gap=s.gap;
    NSUInteger count=0;
    for (VCNode *c in n->children) {
        VelaStyle v=c->style;
        if (v.flags&256) continue;
        NSSize size=preferred(c,space,false);
        CGFloat basis=(v.flags&512)?0:col?size.height:size.width;
        free-=basis+2*v.margin;
        grow+=v.grow;
        shrink+=basis*v.shrink;
        ++count;
    }
    if (count>1) free-=(count-1)*gap;
    CGFloat offset=0;
    if (!grow && free>0) {
        if ((s.flags&8) && count>1) gap+=free/(count-1);
        else if (s.flags&4) offset=free/2;
    }
    for (VCNode *c in n->children) {
        VelaStyle v=c->style;
        if (v.flags&256) continue;
        NSSize size=preferred(c,space,false);
        CGFloat main=(v.flags&512)?0:col?size.height:size.width;
        if (free>0 && grow) main+=free*v.grow/grow;
        if (free<0 && shrink) main=MAX(0,main+free*main*v.shrink/shrink);
        CGFloat side=col?size.width:size.height;
        if (!(col?v.width_kind:v.height_kind) && !(s.flags&2)) side=MAX(0,cross-2*v.margin);
        CGFloat inset=s.flags&2?(cross-side)/2:v.margin;
        offset+=v.margin;
        NSRect child=col?NSMakeRect(inset,offset,side,main):NSMakeRect(offset,inset,main,side);
        if (!layout(f,c,NSOffsetRect(child,inner.origin.x,inner.origin.y),clip)) return NO;
        offset+=main+v.margin+gap;
    }
    return YES;
}

bool bloodui_cabi_frame_end(uint64_t e,uint64_t w) {
    @autoreleasepool {
        VCFrame *f=VCFind(e,w);
        if (!f || !f->building) return false;
        f->building=NO;
        f->paint=[NSMutableArray new];
        f->quads=[NSMutableArray new];
        for (VCNode *n in f->nodes.reverseObjectEnumerator) measure(n);
        VCNode *root=f->nodes.firstObject;
        if (!root) return true;
        NSRect rect={NSZeroPoint,preferred(root,f->size,true)};
        NSRect clip={NSZeroPoint,f->size};
        if (layout(f,root,rect,clip)) return true;
        f->paint=f->quads=f->nodes=nil;
        return false;
    }
}
bool bloodui_cabi_present(uint64_t e,uint64_t w) {
    @autoreleasepool {
        VCFrame *f=VCFind(e,w);
        if (!f || f->building || !f->paint) return false;
        [f->window.contentView display];
        return true;
    }
}
bool bloodui_cabi_node_bounds(uint64_t e,uint64_t w,uint64_t id_,VelaBounds *out) {
    @autoreleasepool {
        VCFrame *f=VCFind(e,w);
        if (!f || !out || !id_ || id_>f->nodes.count || !f->nodes[id_-1]->visible) return false;
        *out=bounds(f->nodes[id_-1]->rect);
        return true;
    }
}
uint64_t bloodui_cabi_scene_batch_count(uint64_t e,uint64_t w) {
    @autoreleasepool {
        VCFrame *f=VCFind(e,w);
        if (!f) return 0;
        uint64_t batches=0;
        BOOL inQuads=NO;
        for (VCNode *n in f->paint) {
            if ((n->style.flags&32) || n->style.border) {
                if (!inQuads) ++batches;
                inQuads=YES;
            }
            if (n->label.length) { ++batches; inQuads=NO; }
        }
        return batches;
    }
}
uint64_t bloodui_cabi_scene_quad_count(uint64_t e,uint64_t w) {
    @autoreleasepool {
        VCFrame *f=VCFind(e,w);
        return f ? f->quads.count : 0;
    }
}
bool bloodui_cabi_scene_quad_at(uint64_t e,uint64_t w,uint64_t i,VelaQuad *out) {
    @autoreleasepool {
        VCFrame *f=VCFind(e,w);
        if (!f || !out || i>=f->quads.count) return false;
        VCNode *n=f->quads[i];
        uint32_t c=n->style.flags&32?n->style.background:0;
        *out=(VelaQuad){bounds(n->rect),(c>>24)/255.f,((c>>16)&255)/255.f,((c>>8)&255)/255.f,(c&255)/255.f,i};
        return true;
    }
}
uint64_t bloodui_cabi_hit_test_all(uint64_t e,uint64_t w,float x,float y,uint64_t *out,size_t cap) {
    @autoreleasepool {
        VCFrame *f=VCFind(e,w);
        if (!f || !isfinite(x) || !isfinite(y) || (cap && !out)) return 0;
        NSUInteger count=0;
        NSPoint p=NSMakePoint(x,y);
        for (VCNode *n in f->paint.reverseObjectEnumerator) {
            if (!n->hit || !NSMouseInRect(p,n->rect,YES) || !NSMouseInRect(p,n->clip,YES)) continue;
            if (count<cap) out[count]=n->hit;
            ++count;
        }
        return count;
    }
}
uint64_t bloodui_cabi_hit_test(uint64_t e,uint64_t w,float x,float y) {
    uint64_t top=0;
    bloodui_cabi_hit_test_all(e,w,x,y,&top,1);
    return top;
}
