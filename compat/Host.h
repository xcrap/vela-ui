#import <AppKit/AppKit.h>
#import "vela_ui.h"

@interface VCNode : NSObject {
@public
    VelaStyle style;
    NSRect rect, clip;
    NSMutableArray<VCNode *> *children;
    NSString *label;
    uint64_t hit;
    NSUInteger depth;
    BOOL visible;
}
@end

@interface VCFrame : NSObject <NSWindowDelegate> {
@public
    NSWindow *window;
    NSSize size;
    CGFloat scale;
    NSMutableArray<VCNode *> *nodes, *paint, *quads;
    NSMutableArray<NSData *> *events;
    BOOL building;
}
- (void)enqueue:(VelaEvent)event key:(NSString *)key text:(NSString *)text;
@end

VCFrame *VCFind(uint64_t engine,uint64_t window);
NSString *VCString(const uint8_t *input,size_t length);
static inline bool extent(float x) { return isfinite(x) && x>=0 && x<2147483648.f; }
static inline VelaBounds bounds(NSRect r) {
    return (VelaBounds){r.origin.x,r.origin.y,r.size.width,r.size.height};
}
