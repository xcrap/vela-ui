#import "Host.h"
#import <stdatomic.h>

static _Atomic uint64_t serial;
static NSMutableDictionary *engines(void) {
    NSMutableDictionary *thread = NSThread.currentThread.threadDictionary;
    if (!thread[@"vela.abi.engines"]) thread[@"vela.abi.engines"] = [NSMutableDictionary new];
    return thread[@"vela.abi.engines"];
}
VCFrame *VCFind(uint64_t engine,uint64_t id_) { return engines()[@(engine)][@(id_)]; }
NSString *VCString(const uint8_t *input,size_t length) {
    if (!length) return @"";
    if (!input || length>INT_MAX) return nil;
    return [[NSString alloc] initWithBytes:input length:length encoding:NSUTF8StringEncoding];
}

static NSColor *color(uint32_t rgba) {
    return [NSColor colorWithSRGBRed:(rgba>>24)/255. green:((rgba>>16)&255)/255.
                              blue:((rgba>>8)&255)/255. alpha:(rgba&255)/255.];
}

@interface VCView : NSView
@property(nonatomic,weak) VCFrame *frameState;
@end
@implementation VCView
- (BOOL)isFlipped { return YES; }
- (BOOL)acceptsFirstResponder { return YES; }
- (void)drawRect:(NSRect)dirty {
    VCFrame *f = self.frameState;
    if (!f) return;
    for (VCNode *n in f->paint) {
        if (!NSIntersectsRect(n->rect,dirty)) continue;
        [NSGraphicsContext saveGraphicsState];
        NSRectClip(n->clip);
        VelaStyle s = n->style;
        NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:n->rect xRadius:s.radius yRadius:s.radius];
        if (s.flags&32) { [color(s.background) setFill]; [path fill]; }
        if (s.border>0) {
            [(s.flags&128 ? color(s.border_color) : NSColor.labelColor) setStroke];
            path.lineWidth = s.border;
            [path stroke];
        }
        if (n->label.length) {
            [n->label drawInRect:NSInsetRect(n->rect,s.padding_x,s.padding_y)
                  withAttributes:@{NSFontAttributeName:[NSFont systemFontOfSize:s.text_size],
                                   NSForegroundColorAttributeName:color(s.text_color)}];
        }
        [NSGraphicsContext restoreGraphicsState];
    }
}
- (void)record:(NSEvent *)e kind:(uint32_t)kind {
    NSPoint pos = [self convertPoint:e.locationInWindow fromView:nil];
    NSUInteger flags = e.modifierFlags;
    uint32_t mods = !!(flags&NSEventModifierFlagControl) | (!!(flags&NSEventModifierFlagOption)<<1)
        | (!!(flags&NSEventModifierFlagShift)<<2) | (!!(flags&NSEventModifierFlagCommand)<<3)
        | (!!(flags&NSEventModifierFlagFunction)<<4);
    NSString *key = nil, *text = nil;
    uint32_t detail = 0;
    if (kind>=4) {
        key = e.charactersIgnoringModifiers.lowercaseString;
        if (kind==4) { text=e.characters; detail=e.isARepeat; }
        NSDictionary *names = @{@36:@"enter",@48:@"tab",@51:@"backspace",@53:@"escape",
                                @123:@"left",@124:@"right",@125:@"down",@126:@"up"};
        key = names[@(e.keyCode)] ?: key;
    } else if (e.type!=NSEventTypeMouseMoved) detail = (uint32_t)MIN(3,e.buttonNumber+1);
    [self.frameState enqueue:(VelaEvent){kind,detail,mods,pos.x,pos.y,0,0} key:key text:text];
}
- (void)mouseDown:(NSEvent *)e { [self record:e kind:1]; }
- (void)mouseUp:(NSEvent *)e { [self record:e kind:2]; }
- (void)rightMouseDown:(NSEvent *)e { [self record:e kind:1]; }
- (void)rightMouseUp:(NSEvent *)e { [self record:e kind:2]; }
- (void)otherMouseDown:(NSEvent *)e { [self record:e kind:1]; }
- (void)otherMouseUp:(NSEvent *)e { [self record:e kind:2]; }
- (void)mouseMoved:(NSEvent *)e { [self record:e kind:3]; }
- (void)mouseDragged:(NSEvent *)e { [self record:e kind:3]; }
- (void)keyDown:(NSEvent *)e { [self record:e kind:4]; }
- (void)keyUp:(NSEvent *)e { [self record:e kind:5]; }
@end

@implementation VCFrame
- (void)enqueue:(VelaEvent)e key:(NSString *)key text:(NSString *)text {
    NSData *k = [key dataUsingEncoding:NSUTF8StringEncoding];
    NSData *v = [text dataUsingEncoding:NSUTF8StringEncoding];
    e.key_len=k.length;
    e.text_len=v.length;
    NSMutableData *packet = [NSMutableData dataWithBytes:&e length:sizeof e];
    if (k) [packet appendData:k];
    if (v) [packet appendData:v];
    [events addObject:packet];
}
- (void)windowDidResize:(NSNotification *)note {
    size=window.contentView.bounds.size;
    [self enqueue:(VelaEvent){.kind=6,.x=size.width,.y=size.height} key:nil text:nil];
}
- (void)windowWillClose:(NSNotification *)note {
    [self enqueue:(VelaEvent){.kind=7} key:nil text:nil];
}
@end

int32_t blood_thread_enter(void) { @autoreleasepool { (void)engines(); } return 0; }
void blood_thread_leave(void) {
    @autoreleasepool {
        if (!engines().count) [NSThread.currentThread.threadDictionary removeObjectForKey:@"vela.abi.engines"];
    }
}
uint32_t bloodui_cabi_version(void) { return 2; }
uint64_t bloodui_cabi_engine_new(void) {
    @autoreleasepool {
        uint64_t e = ++serial;
        engines()[@(e)] = [NSMutableDictionary new];
        return e;
    }
}
bool bloodui_cabi_engine_free(uint64_t e) {
    @autoreleasepool {
        NSMutableDictionary *windows = engines()[@(e)];
        if (!windows) return false;
        for (NSNumber *n in windows.allKeys) bloodui_cabi_window_free(e,n.unsignedLongLongValue);
        [engines() removeObjectForKey:@(e)];
        return true;
    }
}
uint64_t bloodui_cabi_window_new(uint64_t e,float w,float h,float factor,uint32_t kind,const uint8_t *title,size_t len) {
    @autoreleasepool {
        NSString *name = VCString(title,len);
        if (!engines()[@(e)] || !extent(w) || !extent(h) || !isfinite(factor) || factor<=0 ||
            kind>2 || !name || (len && memchr(title,0,len))) return 0;
        VCFrame *f = [VCFrame new];
        f->size = NSMakeSize(w,h);
        f->scale = factor;
        f->events = [NSMutableArray new];
        if (kind) {
            if (!NSThread.isMainThread || !w || !h) return 0;
            [NSApplication sharedApplication];
            [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
            [NSApp finishLaunching];
            NSWindow *win = [[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,w,h)
                styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskResizable|NSWindowStyleMaskClosable|NSWindowStyleMaskMiniaturizable
                backing:NSBackingStoreBuffered defer:NO];
            if (!win) return 0;
            win.releasedWhenClosed = NO;
            f->window = win;
            VCView *view = [VCView new];
            view.frameState = f;
            win.contentView = view;
            win.delegate = f;
            win.title = name;
            win.acceptsMouseMovedEvents = YES;
            [win center];
            [win makeFirstResponder:view];
            [win makeKeyAndOrderFront:nil];
            if (kind==2) [win toggleFullScreen:nil];
        }
        uint64_t wid = ++serial;
        engines()[@(e)][@(wid)] = f;
        return wid;
    }
}
bool bloodui_cabi_window_free(uint64_t e,uint64_t w) {
    @autoreleasepool {
        VCFrame *f=VCFind(e,w);
        if (!f) return false;
        f->window.delegate=nil;
        [f->window close];
        [engines()[@(e)] removeObjectForKey:@(w)];
        return true;
    }
}
bool bloodui_cabi_window_resize(uint64_t e,uint64_t w,float x,float y) {
    @autoreleasepool {
        VCFrame *f=VCFind(e,w);
        if (!f || !extent(x) || !extent(y)) return false;
        f->size=NSMakeSize(x,y);
        [f->window setContentSize:f->size];
        return true;
    }
}
bool bloodui_cabi_window_set_title(uint64_t e,uint64_t w,const uint8_t *title,size_t n) {
    @autoreleasepool {
        VCFrame *f=VCFind(e,w);
        NSString *name=VCString(title,n);
        if (!f || !name || (n && memchr(title,0,n))) return false;
        f->window.title=name;
        return true;
    }
}
bool bloodui_cabi_window_set_scale_factor(uint64_t e,uint64_t w,float v) {
    @autoreleasepool {
        VCFrame *f=VCFind(e,w);
        if (!f || !isfinite(v) || v<=0) return false;
        f->scale=v;
        return true;
    }
}
bool bloodui_cabi_window_viewport(uint64_t e,uint64_t w,VelaBounds *out) {
    @autoreleasepool {
        VCFrame *f=VCFind(e,w);
        if (!f || !out) return false;
        *out=(VelaBounds){0,0,f->size.width,f->size.height};
        return true;
    }
}
bool bloodui_cabi_push_mouse_event(uint64_t e,uint64_t w,const VelaEvent *event) {
    @autoreleasepool {
        VCFrame *f=VCFind(e,w);
        if (!f || !event || event->kind<1 || event->kind>3 || event->detail>3 ||
            !isfinite(event->x) || !isfinite(event->y) || event->key_len || event->text_len) return false;
        [f enqueue:*event key:nil text:nil];
        return true;
    }
}
bool bloodui_cabi_push_key_event(uint64_t e,uint64_t w,uint32_t kind,uint32_t mods,uint32_t detail,
                                 const uint8_t *key,size_t n,const uint8_t *value,size_t length) {
    @autoreleasepool {
        VCFrame *f=VCFind(e,w);
        NSString *k=VCString(key,n), *v=VCString(value,length);
        if (!f || !k.length || !v || kind<4 || kind>5) return false;
        [f enqueue:(VelaEvent){.kind=kind,.modifiers=mods,.detail=detail} key:k text:kind==4?v:nil];
        return true;
    }
}
uint32_t bloodui_cabi_poll_event(uint64_t e,uint64_t w,uint64_t wait,VelaEvent *out,uint8_t *buf,size_t cap) {
    @autoreleasepool {
        VCFrame *f=VCFind(e,w);
        if (!f || !out) return 0;
        if (!f->events.count && f->window) {
            NSDate *end=[NSDate dateWithTimeIntervalSinceNow:wait/1000.];
            NSEvent *event=[NSApp nextEventMatchingMask:NSEventMaskAny untilDate:end inMode:NSDefaultRunLoopMode dequeue:YES];
            if (event) [NSApp sendEvent:event];
        }
        NSData *p=f->events.firstObject;
        if (!p) return 0;
        memcpy(out,p.bytes,sizeof *out);
        size_t n=p.length-sizeof *out;
        if (cap<n || (n && !buf)) return 2;
        if (n) memcpy(buf,(const uint8_t *)p.bytes+sizeof *out,n);
        [f->events removeObjectAtIndex:0];
        return 1;
    }
}
