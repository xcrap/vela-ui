#import "Host.h"

NSColor *VUIColor(NSString *value) {
    if ([value isEqual:@"accent"]) return NSColor.controlAccentColor;
    if ([value isEqual:@"secondary"]) return NSColor.secondaryLabelColor;
    if ([value isEqual:@"surface"]) return NSColor.controlBackgroundColor;
    if (value.length != 6) return nil;
    unsigned rgb = 0;
    NSScanner *scanner = [NSScanner scannerWithString:value];
    scanner.charactersToBeSkipped = nil;
    if (![scanner scanHexInt:&rgb] || !scanner.isAtEnd) return nil;
    return [NSColor colorWithSRGBRed:(rgb >> 16) / 255.0 green:((rgb >> 8) & 255) / 255.0
                              blue:(rgb & 255) / 255.0 alpha:1];
}

@implementation VUIGroup
- (void)drawRect:(NSRect)dirty {
    if (self == self.window.contentView) {
        [NSColor.windowBackgroundColor setFill];
        NSRectFill(dirty);
    }
}
- (BOOL)isFlipped { return YES; }
@end

@implementation VUICanvas
- (BOOL)isFlipped { return YES; }
- (void)drawRect:(NSRect)dirty {
    CGFloat sx = self.bounds.size.width / 1000, sy = self.bounds.size.height / 1000;
    for (NSString *line in [self.drawing componentsSeparatedByString:@"\n"]) {
        NSArray<NSString *> *a = [line componentsSeparatedByString:@" "];
        if (a.count < 6 || (a.count % 2)) continue;
        NSColor *color = VUIColor(a[1]);
        if (!color) continue;
        [color set];
        NSBezierPath *path = [NSBezierPath bezierPath];
        if ([a[0] isEqual:@"E"]) {
            [path appendBezierPathWithOvalInRect:NSMakeRect(a[2].integerValue * sx, a[3].integerValue * sy,
                                                            a[4].integerValue * sx, a[5].integerValue * sy)];
        } else {
            [path moveToPoint:NSMakePoint(a[2].integerValue * sx, a[3].integerValue * sy)];
            for (NSUInteger i = 4; i < a.count; i += 2)
                [path lineToPoint:NSMakePoint(a[i].integerValue * sx, a[i + 1].integerValue * sy)];
        }
        if ([a[0] isEqual:@"L"]) {
            path.lineWidth = 1.5;
            path.lineJoinStyle = NSLineJoinStyleRound;
            [path stroke];
        } else {
            [path closePath];
            [path fill];
        }
    }
}
@end
