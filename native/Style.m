#import "Host.h"
#import <QuartzCore/QuartzCore.h>

NSDictionary *VUIOptions(NSString *options) {
    NSMutableDictionary *values = [NSMutableDictionary new];
    for (NSString *entry in [options componentsSeparatedByString:@"\n"]) {
        NSRange eq = [entry rangeOfString:@"="];
        if (eq.location != NSNotFound)
            values[[entry substringToIndex:eq.location]] = [entry substringFromIndex:NSMaxRange(eq)];
    }
    return values;
}

@implementation VUIText
- (void)drawRect:(NSRect)dirty {
    NSSize size = [self.cell cellSizeForBounds:self.bounds];
    CGFloat dy = MAX(0, floor((self.bounds.size.height - size.height) / 2));
    [self.cell drawWithFrame:NSInsetRect(self.bounds, 0, dy) inView:self];
}
@end

// An NSButton keeps native keyboard activation, accessibility and tracking.
@implementation VUIButton
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (self.tracking) [self removeTrackingArea:self.tracking];
    self.tracking = [[NSTrackingArea alloc] initWithRect:NSZeroRect
        options:NSTrackingInVisibleRect|NSTrackingMouseEnteredAndExited|NSTrackingActiveInKeyWindow
        owner:self userInfo:nil];
    [self addTrackingArea:self.tracking];
}
- (void)resetCursorRects {
    if (self.enabled) [self addCursorRect:self.bounds cursor:NSCursor.pointingHandCursor];
}
- (void)mouseEntered:(NSEvent *)event { self.inside = YES; self.needsDisplay = YES; }
- (void)mouseExited:(NSEvent *)event { self.inside = NO; self.needsDisplay = YES; }
- (void)drawRect:(NSRect)dirty {
    NSRect b = self.bounds;
    if (self.enabled && (self.inside || self.highlighted)) {
        [(self.highlighted ? [self.ink colorWithAlphaComponent:.15] : self.hover) setFill];
        [[NSBezierPath bezierPathWithRoundedRect:b xRadius:self.layer.cornerRadius yRadius:self.layer.cornerRadius] fill];
    }
    NSColor *color = self.enabled ? self.ink : [self.ink colorWithAlphaComponent:.45];
    BOOL iconOnly = [self.placement isEqual:@"hidden"], left = [self.placement isEqual:@"left"];
    NSImage *symbol = self.symbol.length ? [NSImage imageWithSystemSymbolName:self.symbol accessibilityDescription:nil] : nil;
    NSMutableParagraphStyle *para = [NSMutableParagraphStyle new];
    para.lineBreakMode = NSLineBreakByTruncatingTail;
    NSDictionary *attrs = @{NSFontAttributeName:self.font,NSForegroundColorAttributeName:color,
                            NSParagraphStyleAttributeName:para};
    NSSize size = [self.title sizeWithAttributes:attrs];
    NSString *role = ((VUIHost *)self.window.delegate).kinds[self.identifier];
    BOOL trailing = [role isEqual:@"menu"] || [role isEqual:@"choice"];
    CGFloat step = symbol && !iconOnly && !trailing ? 24 : 0;
    CGFloat x = left ? ([((VUIHost *)self.window.delegate).styles[self.identifier][@"flush"] boolValue] ? 1 : 11) : MAX(3, floor((b.size.width - size.width - step) / 2));
    if (symbol) {
        CGFloat dim = MIN(trailing ? 12 : 17, MIN(b.size.width, b.size.height));
        NSSize original = symbol.size;
        CGFloat scale = dim / MAX(1, MAX(original.width,original.height));
        NSSize fit = NSMakeSize(original.width * scale, original.height * scale);
        NSImage *icon = [NSImage imageWithSize:fit flipped:NO drawingHandler:^BOOL(NSRect rect) {
            [symbol drawInRect:rect];
            [color setFill];
            NSRectFillUsingOperation(rect, NSCompositingOperationSourceIn);
            return YES;
        }];
        CGFloat cx = iconOnly ? NSMidX(b) : trailing ? b.size.width - 18 : x + 8.5;
        [icon drawInRect:NSMakeRect(round(cx-fit.width/2),round(NSMidY(b)-fit.height/2),fit.width,fit.height)
               fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:nil];
    }
    if (!iconOnly) {
        x += step;
        [self.title drawInRect:NSMakeRect(x,floor((b.size.height-size.height)/2),
                         MAX(0,b.size.width - x - (trailing ? 34 : 3)),ceil(size.height)) withAttributes:attrs];
    }
}
@end

static NSString *richText(NSTextField *field, NSString *runs) {
    NSData *utf8 = [field.stringValue dataUsingEncoding:NSUTF8StringEncoding];
    NSMutableAttributedString *out = [NSMutableAttributedString new];
    NSUInteger offset = 0;
    for (NSString *run in [runs componentsSeparatedByString:@","]) {
        if (!run.length) continue;
        NSArray *parts = [run componentsSeparatedByString:@":"];
        if (parts.count != 3) return @"expected rich text span";
        NSUInteger length = [parts[0] integerValue];
        if (length > utf8.length-offset) return @"invalid span length";
        NSData *bytes = [utf8 subdataWithRange:NSMakeRange(offset,length)];
        NSString *text = [[NSString alloc] initWithData:bytes encoding:NSUTF8StringEncoding];
        NSColor *color = VUIColor(parts[2]);
        if (!text || !color) return @"invalid rich text or color";
        NSFont *font = field.font;
        if ([parts[1] isEqual:@"bold"]) font = [NSFont boldSystemFontOfSize:font.pointSize];
        if ([parts[1] isEqual:@"mono"]) font = [NSFont monospacedSystemFontOfSize:font.pointSize weight:NSFontWeightRegular];
        [out appendAttributedString:[[NSAttributedString alloc] initWithString:text
               attributes:@{NSFontAttributeName:font, NSForegroundColorAttributeName:color}]];
        offset += length;
    }
    if (offset != utf8.length) return @"incomplete rich text";
    field.attributedStringValue = out;
    return nil;
}

NSString *VUIStyle(NSView *view, NSDictionary *s, BOOL animate) {
    NSColor *edge = VUIColor(s[@"border"]);
    if (s[@"border"] && !edge) return @"invalid border";
    view.wantsLayer = YES;
    view.layer.borderWidth = edge ? 1 : 0;
    view.layer.borderColor = edge.CGColor;
    if (s[@"radius"]) view.layer.cornerRadius = [s[@"radius"] doubleValue];
    if ([view isKindOfClass:VUIGroup.class]) view.layer.masksToBounds = [s[@"clip"] boolValue];
    if ([view isKindOfClass:VUIGroup.class]) {
        VUIGroup *group = (VUIGroup *)view;
        if (s[@"from"]) {
            NSColor *a = VUIColor(s[@"from"]), *b = VUIColor(s[@"to"]);
            if (!a || !b) return @"invalid gradient";
            group.gradient = [[NSGradient alloc] initWithStartingColor:a endingColor:b];
            group.needsDisplay = YES;
        } else if (group.gradient) {
            group.gradient = nil;
            group.needsDisplay = YES;
        }
    }
    if (s[@"shadow"]) {
        NSShadow *shadow = [NSShadow new];
        shadow.shadowBlurRadius = 24;
        shadow.shadowOffset = NSMakeSize(0,-5);
        shadow.shadowColor = [NSColor colorWithWhite:0 alpha:.22];
        view.shadow = shadow;
    } else if (view.shadow) view.shadow = nil;
    if (s[@"role"]) [view setAccessibilityRole:s[@"role"]];
    if (s[@"label"]) [view setAccessibilityLabel:s[@"label"]];
    if (s[@"click"]) {
        [view setAccessibilityRole:NSAccessibilityButtonRole];
        [view setAccessibilityElement:YES];
    }
    if (s[@"points"] && [view isKindOfClass:NSControl.class]) {
        CGFloat size = MAX(1, MIN(256,[s[@"points"] doubleValue]));
        NSString *face = s[@"face"];
        CGFloat weight = [face isEqual:@"bold"] ? NSFontWeightBold :
                         [face isEqual:@"medium"] ? NSFontWeightMedium : NSFontWeightRegular;
        NSFont *font = [NSFont systemFontOfSize:size weight:weight];
        if ([face isEqual:@"mono"]) font = [NSFont monospacedSystemFontOfSize:size weight:weight];
        if ([face isEqual:@"digits"]) font = [NSFont monospacedDigitSystemFontOfSize:size weight:NSFontWeightSemibold];
        if ([face hasPrefix:@"family:"]) font = [NSFont fontWithName:[face substringFromIndex:7] size:size] ?: font;
        [(NSControl *)view setFont:font];
    }
    if ([view isKindOfClass:NSTextField.class]) {
        NSTextField *f = (NSTextField *)view;
        f.alignment = [s[@"text"] isEqual:@"center"] ? NSTextAlignmentCenter :
                      [s[@"text"] isEqual:@"right"] ? NSTextAlignmentRight : NSTextAlignmentNatural;
        if (!f.editable && s[@"lines"]) {
            f.maximumNumberOfLines = [s[@"lines"] integerValue];
            f.lineBreakMode = NSLineBreakByWordWrapping;
            f.cell.wraps = YES;
        }
        if (s[@"rich"]) {
            NSString *error = richText(f,((VUIHost *)view.window.delegate).patches[view.identifier][2]);
            if (error) return error;
        }
    }
    if ([view isKindOfClass:VUIButton.class]) {
        VUIButton *button = (VUIButton *)view;
        button.hover = VUIColor(s[@"hover"]) ?: NSColor.controlColor;
        button.placement = s[@"text"];
        button.needsDisplay = YES;
    }
    if ([view isKindOfClass:NSLevelIndicator.class]) {
        NSLevelIndicator *meter = (NSLevelIndicator *)view;
        meter.warningValue = [s[@"warning"] doubleValue];
        meter.criticalValue = [s[@"critical"] doubleValue];
    }
    if ([view isKindOfClass:NSSlider.class]) {
        NSSlider *slider = (NSSlider *)view;
        slider.minValue = [s[@"min"] doubleValue];
        slider.maxValue = s[@"max"] ? [s[@"max"] doubleValue] : 100;
        slider.altIncrementValue = [s[@"step"] doubleValue];
    }
    if (s[@"pulse"] && animate) {
        CABasicAnimation *pulse = [CABasicAnimation animationWithKeyPath:@"opacity"];
        pulse.fromValue = @1;
        pulse.toValue = @.4;
        pulse.duration = .75;
        pulse.repeatCount = HUGE_VALF;
        pulse.autoreverses = YES;
        [view.layer addAnimation:pulse forKey:@"pulse"];
    } else [view.layer removeAnimationForKey:@"pulse"];
    CGFloat scale = s[@"scale"] ? [s[@"scale"] doubleValue] : 1;
    view.layer.transform = CATransform3DRotate(CATransform3DMakeScale(scale,scale,1),[s[@"angle"] doubleValue],0,0,1);
    view.alphaValue = s[@"opacity"] ? [s[@"opacity"] doubleValue] : 1;
    return nil;
}

void VUIAnimate(NSView *view, NSRect prior, BOOL created, NSDictionary *style) {
    double duration = MIN(5,[style[@"animate"] doubleValue]/1000);
    if (created && duration > 0) {
        CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"opacity"];
        fade.fromValue = @0;
        fade.duration = duration;
        [view.layer addAnimation:fade forKey:@"enter"];
    } else if (duration > 0 && !NSEqualRects(prior,view.frame)) {
        NSRect target = view.frame;
        CALayer *visible = view.layer.presentationLayer;
        view.frame = visible ? visible.frame : prior;
        [NSAnimationContext runAnimationGroup:^(NSAnimationContext *ctx) {
            ctx.duration = duration;
            ctx.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
            view.animator.frame = target;
        } completionHandler:nil];
    }
}
void VUIRemove(NSView *view, NSDictionary *style) {
    double duration = MIN(5,[style[@"animate"] doubleValue]/1000);
    if (duration > 0 && view.window && !NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) {
        // Fade an inert copy so disappearing controls cannot receive new input.
        NSView *root = view.window.contentView;
        NSBitmapImageRep *rep = [view bitmapImageRepForCachingDisplayInRect:view.bounds];
        if (rep) {
            [view cacheDisplayInRect:view.bounds toBitmapImageRep:rep];
            CALayer *ghost = [CALayer layer];
            ghost.frame = [view convertRect:view.bounds toView:root];
            ghost.contents = (__bridge id)rep.CGImage;
            [root.layer addSublayer:ghost];
            [CATransaction begin];
            [CATransaction setAnimationDuration:duration];
            [CATransaction setCompletionBlock:^{ [ghost removeFromSuperlayer]; }];
            ghost.opacity = 0;
            [CATransaction commit];
        }
    }
    [view removeFromSuperview];
}
