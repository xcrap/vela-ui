#import "Host.h"

NSColor *VUIColor(NSString *value) {
    if ([value isEqual:@"accent"]) return NSColor.controlAccentColor;
    if ([value isEqual:@"secondary"]) return NSColor.secondaryLabelColor;
    if ([value isEqual:@"surface"]) return NSColor.controlBackgroundColor;
    if (value.length == 8) {
        NSColor *color = VUIColor([value substringToIndex:6]);
        unsigned alpha;
        NSScanner *a = [NSScanner scannerWithString:[value substringFromIndex:6]];
        if (![a scanHexInt:&alpha] || !a.isAtEnd) return nil;
        return [color colorWithAlphaComponent:alpha / 255.0];
    }
    if (value.length != 6) return nil;
    unsigned rgb = 0;
    NSScanner *scanner = [NSScanner scannerWithString:value];
    scanner.charactersToBeSkipped = nil;
    if (![scanner scanHexInt:&rgb] || !scanner.isAtEnd) return nil;
    return [NSColor colorWithSRGBRed:(rgb >> 16) / 255.0 green:((rgb >> 8) & 255) / 255.0
                              blue:(rgb & 255) / 255.0 alpha:1];
}

@implementation VUIGroup
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (self.tracking) { [self removeTrackingArea:self.tracking]; self.tracking = nil; }
    if (!self.highlight) return;
    self.tracking = [[NSTrackingArea alloc] initWithRect:NSZeroRect
        options:NSTrackingInVisibleRect|NSTrackingMouseEnteredAndExited|NSTrackingActiveInKeyWindow
        owner:self userInfo:nil];
    [self addTrackingArea:self.tracking];
}
- (void)mouseEntered:(NSEvent *)event {
    if (self.highlight) { self.inside = YES; self.layer.backgroundColor = self.highlight.CGColor; }
}
- (void)mouseExited:(NSEvent *)event {
    self.inside = NO;
    self.layer.backgroundColor = self.normal.CGColor;
}
- (BOOL)acceptsFirstResponder {
    return self.identifier && [((VUIHost *)self.window.delegate).styles[self.identifier][@"click"] boolValue];
}
- (BOOL)accessibilityPerformPress {
    VUIHost *owner = (VUIHost *)self.window.delegate;
    if (self.identifier && owner.styles[self.identifier][@"click"] && [owner allowed:self]) {
        [owner send:VUIClick key:self.identifier value:@""];
        return YES;
    }
    return NO;
}
- (void)drawRect:(NSRect)dirty {
    if (self.gradient) [self.gradient drawInRect:self.bounds angle:90];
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
    CGContextRef ctx = NSGraphicsContext.currentContext.CGContext;
    CGContextSaveGState(ctx);
    CGContextSetLineJoin(ctx,kCGLineJoinRound);
    CGContextSetLineCap(ctx,kCGLineCapRound);
    CGFloat pen = 1.5;
    NSMutableArray *pens = [NSMutableArray new];
    self.dropped = 0;
    for (NSString *line in [self.drawing componentsSeparatedByString:@"\n"]) {
        if (!line.length) continue;
        NSArray<NSString *> *a = [line componentsSeparatedByString:@" "];
        NSString *op = a[0];
        if ([op isEqual:@"save"] && pens.count < 64) {
            [pens addObject:@(pen)];
            CGContextSaveGState(ctx);
            continue;
        }
        if ([op isEqual:@"restore"] && pens.count) {
            pen = [pens.lastObject doubleValue];
            [pens removeLastObject];
            CGContextRestoreGState(ctx);
            continue;
        }
        if ([op isEqual:@"stroke"] && a.count == 3 && a[1].integerValue >= 0 && a[1].integerValue <= 2 &&
            a[2].integerValue >= 0 && a[2].integerValue <= 2) {
            CGContextSetLineCap(ctx,(CGLineCap)a[1].integerValue);
            CGContextSetLineJoin(ctx,(CGLineJoin)a[2].integerValue);
            continue;
        }
        if ([op isEqual:@"alpha"] && a.count == 2) {
            CGContextSetAlpha(ctx,MAX(0,MIN(1,a[1].doubleValue)));
            continue;
        }
        if ([op isEqual:@"width"] && a.count == 2) { pen = MAX(.1,MIN(256,a[1].doubleValue)); continue; }
        if ([op isEqual:@"clip"] && a.count == 5) {
            CGContextClipToRect(ctx,CGRectMake(a[1].doubleValue*sx,a[2].doubleValue*sy,a[3].doubleValue*sx,a[4].doubleValue*sy));
            continue;
        }
        NSColor *color = a.count >= 6 ? VUIColor(a[1]) : nil;
        if (!color) { self.dropped++; continue; }
        [color set];
        CGFloat x = a[2].doubleValue*sx, y = a[3].doubleValue*sy;
        CGFloat w = a[4].doubleValue*sx, h = a[5].doubleValue*sy;
        BOOL fill = NO;
        CGContextBeginPath(ctx);
        CGContextSetLineWidth(ctx,pen);
        if ([op isEqual:@"ring"] && a.count == 6) {
            CGFloat outer = a[4].doubleValue*MIN(sx,sy), inner = a[5].doubleValue*MIN(sx,sy);
            CGContextAddEllipseInRect(ctx,CGRectMake(x-outer,y-outer,2*outer,2*outer));
            CGContextAddEllipseInRect(ctx,CGRectMake(x-inner,y-inner,2*inner,2*inner));
            CGContextEOFillPath(ctx);
            continue;
        }
        CGContextMoveToPoint(ctx,x,y);
        if ([op isEqual:@"E"] && a.count == 6) { CGContextFillEllipseInRect(ctx,CGRectMake(x,y,w,h)); continue; }
        if ([op isEqual:@"R"] && a.count == 6) { CGContextFillRect(ctx,CGRectMake(x,y,w,h)); continue; }
        if ([op isEqual:@"C"] && a.count == 10)
            CGContextAddCurveToPoint(ctx,w,h,a[6].doubleValue*sx,a[7].doubleValue*sy,a[8].doubleValue*sx,a[9].doubleValue*sy);
        else if ([op isEqual:@"Q"] && a.count == 8)
            CGContextAddQuadCurveToPoint(ctx,w,h,a[6].doubleValue*sx,a[7].doubleValue*sy);
        else if ([op isEqual:@"A"] && a.count == 7) {
            CGContextBeginPath(ctx);
            CGContextAddArc(ctx,x,y,a[4].doubleValue*MIN(sx,sy),a[5].doubleValue*M_PI/180,a[6].doubleValue*M_PI/180,0);
        } else if (([op isEqual:@"L"] || [op isEqual:@"P"]) && !(a.count % 2)) {
            for (NSUInteger i=4; i<a.count; i+=2) CGContextAddLineToPoint(ctx,a[i].doubleValue*sx,a[i+1].doubleValue*sy);
            fill = [op isEqual:@"P"];
        } else { self.dropped++; continue; }
        if (fill) CGContextFillPath(ctx);
        else CGContextStrokePath(ctx);
    }
    for (NSUInteger i=0; i<=pens.count; i++) CGContextRestoreGState(ctx);
}
@end
