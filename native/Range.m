#import "Host.h"

// Two native sliders keep independent keyboard and accessibility focus.
// A common rail routes clicks to the nearest thumb even at a shared value.
@implementation VUISlider
- (CGFloat)position:(CGFloat)value {
    return 9 + MAX(0, NSWidth(self.bounds)-18) * (value-self.minValue) / MAX(1e-12,self.maxValue-self.minValue);
}
- (NSView *)hitTest:(NSPoint)point {
    NSView *hit = [super hitTest:point];
    if (!hit || ![self.thumb isEqual:@"high"]) return hit;
    CGFloat x = [self convertPoint:point fromView:self.superview].x;
    return x >= ([self position:self.doubleValue]+[self position:self.mate])*.5 ? self : nil;
}
- (void)drawRect:(NSRect)dirty {
    if (!self.thumb) { [super drawRect:dirty]; return; }
    CGFloat x = [self position:self.doubleValue], y = NSMidY(self.bounds);
    if ([self.thumb isEqual:@"low"]) {
        [NSColor.separatorColor setFill];
        [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(9,y-2,MAX(0,NSWidth(self.bounds)-18),4) xRadius:2 yRadius:2] fill];
        [NSColor.controlAccentColor setFill];
        NSRectFill(NSMakeRect(x,y-2,MAX(0,[self position:self.mate]-x),4));
    }
    NSBezierPath *path = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(x-7,y-7,14,14)];
    [NSColor.controlBackgroundColor setFill]; [path fill];
    path.lineWidth = self.window.firstResponder == self ? 3 : 2;
    [(self.enabled ? NSColor.controlAccentColor : NSColor.disabledControlTextColor) setStroke];
    [path stroke];
}
@end
