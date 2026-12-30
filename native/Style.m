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
    if (self.rich) {
        CGFloat dy = MAX(0,floor((NSHeight(self.bounds)-self.rich.size.height)/2));
        [self.rich drawWithRect:NSInsetRect(self.bounds,0,dy) options:NSStringDrawingUsesLineFragmentOrigin|NSStringDrawingTruncatesLastVisibleLine];
        return;
    }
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
    NSDictionary *s = ((VUIHost *)self.window.delegate).styles[self.identifier];
    NSString *state = !self.enabled ? @"paint2" : self.highlighted ? @"paint1" : self.inside ? @"paint0" : @"paint3";
    NSArray *paint = (!self.enabled || self.highlighted || self.inside || [s[@"selected"] boolValue])
                       ? [s[state] componentsSeparatedByString:@" "] : nil;
    NSColor *color = self.enabled ? self.ink : [self.ink colorWithAlphaComponent:.45];
    NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:b xRadius:self.layer.cornerRadius yRadius:self.layer.cornerRadius];
    if (paint.count == 4) {
        color = VUIColor(paint[0]) ?: color;
        CGContextSetAlpha(NSGraphicsContext.currentContext.CGContext,[paint[3] doubleValue]);
        [VUIColor(paint[1]) setFill];
        [path fill];
        [VUIColor(paint[2]) setStroke];
        [path stroke];
    } else if (self.enabled && (self.inside || self.highlighted)) {
        [(self.highlighted ? [self.ink colorWithAlphaComponent:.15] : self.hover) setFill];
        [path fill];
    }
    BOOL iconOnly = [self.placement isEqual:@"hidden"], left = [self.placement isEqual:@"left"];
    NSImage *symbol = self.symbol.length ? [NSImage imageWithSystemSymbolName:self.symbol accessibilityDescription:nil] : nil;
    NSMutableParagraphStyle *para = [NSMutableParagraphStyle new];
    para.lineBreakMode = NSLineBreakByTruncatingTail;
    NSDictionary *attrs = @{NSFontAttributeName:self.font,NSForegroundColorAttributeName:color,
                            NSParagraphStyleAttributeName:para};
    NSSize size = [self.title sizeWithAttributes:attrs];
    NSString *role = ((VUIHost *)self.window.delegate).kinds[self.identifier];
    BOOL trailing = [role isEqual:@"menu"] || [role isEqual:@"choice"] || [s[@"trailing"] boolValue];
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
        if ([parts[1] hasPrefix:@"icon/"]) {
            NSString *symbol = [parts[1] substringFromIndex:5];
            NSImage *image = [NSImage imageWithSystemSymbolName:symbol accessibilityDescription:text];
            if (!image) return @"unknown inline symbol";
            NSTextAttachment *atom = [NSTextAttachment new];
            atom.image = [image imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPaletteColors:@[color]]];
            atom.bounds = NSMakeRect(0,font.descender,font.pointSize,font.pointSize);
            [out appendAttributedString:[NSAttributedString attributedStringWithAttachment:atom]];
            offset += length;
            continue;
        }
        [out appendAttributedString:[[NSAttributedString alloc] initWithString:text
               attributes:@{NSFontAttributeName:font, NSForegroundColorAttributeName:color}]];
        offset += length;
    }
    if (offset != utf8.length) return @"incomplete rich text";
    field.attributedStringValue = out;
    if ([field isKindOfClass:VUIText.class]) ((VUIText *)field).rich = out;
    return nil;
}

NSString *VUIStyle(NSView *view, NSDictionary *s, BOOL animate) {
    NSColor *edge = VUIColor(s[@"border"]);
    if (s[@"border"] && !edge) return @"invalid border";
    view.wantsLayer = YES;
    view.layer.borderWidth = edge ? 1 : 0;
    view.layer.borderColor = edge.CGColor;
    if (s[@"radius"]) view.layer.cornerRadius = [s[@"radius"] doubleValue];
    view.layer.cornerCurve = [s[@"curve"] isEqual:@"continuous"] ? kCACornerCurveContinuous : kCACornerCurveCircular;
    if ([s[@"curve"] isEqual:@"capsule"]) view.layer.cornerRadius = MIN(NSWidth(view.bounds),NSHeight(view.bounds))/2;
    if ([view isKindOfClass:VUIGroup.class] || [view isKindOfClass:NSImageView.class])
        view.layer.masksToBounds = [s[@"clip"] boolValue];
    if ([view isKindOfClass:NSScrollView.class] && s[@"bounce"]) {
        NSScrollView *scroll = (NSScrollView *)view;
        scroll.verticalScrollElasticity = [s[@"bounce"] boolValue] ? NSScrollElasticityAllowed : NSScrollElasticityNone;
        if ([s[@"fade"] doubleValue] > 0) {
            CAGradientLayer *mask = [CAGradientLayer layer];
            mask.frame = view.bounds;
            mask.colors = @[(id)NSColor.blackColor.CGColor,(id)NSColor.clearColor.CGColor];
            mask.locations = @[@(MAX(0,1-[s[@"fade"] doubleValue]/MAX(1,NSHeight(view.bounds)))), @1];
            view.layer.mask = mask;
        } else view.layer.mask = nil;
    }
    if ([view isKindOfClass:VUIGroup.class]) {
        VUIGroup *group = (VUIGroup *)view;
        if (group.highlight || s[@"within"]) {
            group.normal = view.layer.backgroundColor ? [NSColor colorWithCGColor:view.layer.backgroundColor] : nil;
            group.highlight = VUIColor(s[@"within"]);
            if (!group.highlight) group.inside = NO;
            if (group.inside) group.layer.backgroundColor = group.highlight.CGColor;
            [group updateTrackingAreas];
        }
        if (s[@"counter"]) [group setAccessibilityElement:YES];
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
    if (s[@"shadow"] || s[@"glow"]) {
        NSShadow *shadow = [NSShadow new];
        shadow.shadowBlurRadius = 24;
        shadow.shadowOffset = NSMakeSize(0,-5);
        shadow.shadowColor = [NSColor colorWithWhite:0 alpha:.22];
        if (s[@"glow"]) {
            shadow.shadowOffset = NSZeroSize;
            shadow.shadowBlurRadius = MIN(256,[s[@"blur"] doubleValue]);
            shadow.shadowColor = VUIColor(s[@"glow"]);
        }
        view.shadow = shadow;
    } else if (view.shadow) view.shadow = nil;
    if (s[@"role"]) [view setAccessibilityRole:s[@"role"]];
    if (s[@"level"]) [view setAccessibilityValue:@([s[@"level"] integerValue])];
    if (s[@"decorative"]) [view setAccessibilityElement:NO];
    if (s[@"selected"]) [view setAccessibilitySelected:[s[@"selected"] boolValue]];
    if (s[@"expanded"]) [view setAccessibilityExpanded:[s[@"expanded"] boolValue]];
    if (s[@"label"]) [view setAccessibilityLabel:s[@"label"]];
    if (s[@"click"]) {
        [view setAccessibilityRole:NSAccessibilityButtonRole];
        [view setAccessibilityElement:YES];
    }
    if (s[@"points"] && [view isKindOfClass:NSControl.class]) {
        CGFloat size = MAX(1, MIN(256,[s[@"points"] doubleValue]));
        NSString *face = s[@"face"];
        [(NSControl *)view setFont:VUIFont(size,face)];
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
        if ([f isKindOfClass:VUIText.class]) ((VUIText *)f).rich = nil;
        if (s[@"rich"]) {
            NSString *error = richText(f,((VUIHost *)view.window.delegate).patches[view.identifier][2]);
            if (error) return error;
        }
        if (s[@"pitch"] && !f.editable) {
            VUIText *label = [f isKindOfClass:VUIText.class] ? (VUIText *)f : nil;
            NSMutableAttributedString *value = (label.rich ?: f.attributedStringValue).mutableCopy;
            NSMutableParagraphStyle *para = [NSMutableParagraphStyle new];
            para.minimumLineHeight = para.maximumLineHeight = [s[@"pitch"] doubleValue];
            para.alignment = f.alignment;
            para.baseWritingDirection = [s[@"bidi"] integerValue] - 1;
            [value addAttributes:@{NSParagraphStyleAttributeName:para, NSKernAttributeName:@([s[@"tracking"] doubleValue]),
                                  NSLigatureAttributeName:@([s[@"ligatures"] integerValue])} range:NSMakeRange(0,value.length)];
            f.attributedStringValue = value;
            if (label.rich) label.rich = value;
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
        if ([slider isKindOfClass:VUISlider.class]) {
            VUISlider *part = (VUISlider *)slider;
            part.thumb = s[@"thumb"];
            part.mate = [(s[@"floor"] ?: s[@"ceiling"]) doubleValue];
            part.needsDisplay = YES;
        }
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
    if (s[@"corners"]) {
        NSArray *r = [s[@"corners"] componentsSeparatedByString:@" "];
        if (r.count != 4) return @"expected four corner radii";
        CGFloat w = NSWidth(view.bounds), h = NSHeight(view.bounds), limit = MIN(w,h)*.5;
        CGFloat a = MIN(limit,[r[0] doubleValue]), b = MIN(limit,[r[1] doubleValue]);
        CGFloat c = MIN(limit,[r[2] doubleValue]), d = MIN(limit,[r[3] doubleValue]);
        CGMutablePathRef path = CGPathCreateMutable();
        CGPathMoveToPoint(path,NULL,a,0);
        CGPathAddArcToPoint(path,NULL,w,0,w,h,b);
        CGPathAddArcToPoint(path,NULL,w,h,0,h,c);
        CGPathAddArcToPoint(path,NULL,0,h,0,0,d);
        CGPathAddArcToPoint(path,NULL,0,0,w,0,a);
        CGPathCloseSubpath(path);
        CAShapeLayer *mask = [CAShapeLayer layer];
        mask.frame = view.bounds;
        mask.name = @"corners";
        mask.path = path;
        CGPathRelease(path);
        view.layer.mask = mask;
        view.layer.cornerRadius = 0;
    } else if ([view.layer.mask.name isEqual:@"corners"]) view.layer.mask = nil;
    CGFloat scale = s[@"scale"] ? [s[@"scale"] doubleValue] : 1;
    view.layer.transform = CATransform3DRotate(CATransform3DMakeScale(scale,scale,1),[s[@"angle"] doubleValue],0,0,1);
    if (s[@"matrix"]) {
        NSArray *m = [s[@"matrix"] componentsSeparatedByString:@","];
        if (m.count != 6) return @"expected affine matrix";
        CGAffineTransform t = CGAffineTransformMake([m[0] doubleValue],[m[1] doubleValue],[m[2] doubleValue],
                                                    [m[3] doubleValue],[m[4] doubleValue],[m[5] doubleValue]);
        view.layer.transform = CATransform3DMakeAffineTransform(t);
    }
    if (s[@"pivotX"]) {
        CGFloat x = ([s[@"pivotX"] doubleValue]-.5)*NSWidth(view.bounds);
        CGFloat y = ([s[@"pivotY"] doubleValue]-.5)*NSHeight(view.bounds);
        CATransform3D t = CATransform3DTranslate(view.layer.transform,-x,-y,0);
        view.layer.transform = CATransform3DConcat(t,CATransform3DMakeTranslation(x,y,0));
    }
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
