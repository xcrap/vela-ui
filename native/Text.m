#import "Host.h"

NSFont *VUIFont(CGFloat size, NSString *face) {
    size = MIN(256,MAX(1,size));
    NSFontWeight weight = [face isEqual:@"bold"] ? NSFontWeightBold :
                         [face isEqual:@"medium"] ? NSFontWeightMedium : NSFontWeightRegular;
    if ([face isEqual:@"mono"]) return [NSFont monospacedSystemFontOfSize:size weight:weight];
    if ([face isEqual:@"digits"]) return [NSFont monospacedDigitSystemFontOfSize:size weight:NSFontWeightSemibold];
    if ([face hasPrefix:@"family:"]) {
        NSFont *custom = [NSFont fontWithName:[face substringFromIndex:7] size:size];
        if (custom) return custom;
    }
    return [NSFont systemFontOfSize:size weight:weight];
}
static NSNumber *cachedWidth(NSString *value, NSFont *font) {
    NSArray *key = @[font.fontName,@(font.pointSize),value];
    NSNumber *width = host.metrics[key];
    if (!width) {
        width = @(ceil([value sizeWithAttributes:@{NSFontAttributeName:font}].width));
        if (host.metrics.count >= 512) [host.metrics removeAllObjects];
        if (value.length < 4096) host.metrics[key] = width;
    }
    return width;
}
uint64_t vx_ext_uiLabelWidth(const char *role, const char *value, const char *options, uint64_t size) {
    @autoreleasepool {
        NSString *kind = @(role);
        BOOL button = [@[@"action",@"button",@"primary",@"checkbox",@"radio"] containsObject:kind];
        if (!button && ![@[@"label",@"title",@"caption",@"type"] containsObject:kind]) return 0;
        NSString *face = VUIOptions(@(options))[@"face"] ?: ([kind isEqual:@"title"] ? @"bold" : @"normal");
        return cachedWidth(@(value),VUIFont(size,face)).unsignedIntegerValue + (button ? 24 : 2);
    }
}
static NSArray *rect(NSRect r) {
    return @[@(r.origin.x),@(r.origin.y),@(r.size.width),@(r.size.height)];
}
static vx_result encode(id object) {
    NSData *data = [NSJSONSerialization dataWithJSONObject:object options:NSJSONWritingSortedKeys error:nil];
    return data ? vx_ok(data.bytes,data.length) : vx_error("cannot encode text");
}

static vx_result shape(NSAttributedString *value, CGFloat width, BOOL wrap) {
    NSTextStorage *storage = [[NSTextStorage alloc] initWithAttributedString:value];
    NSLayoutManager *layout = [NSLayoutManager new];
    NSTextContainer *box = [[NSTextContainer alloc] initWithSize:NSMakeSize(MAX(width,1),CGFLOAT_MAX)];
    box.lineFragmentPadding = 0;
    [storage addLayoutManager:layout];
    [layout addTextContainer:box];
    [layout ensureLayoutForTextContainer:box];
    NSMutableArray *out = [NSMutableArray new];
    NSUInteger at = 0;
    while (at < layout.numberOfGlyphs) {
        NSRange line;
        [layout lineFragmentUsedRectForGlyphAtIndex:at effectiveRange:&line];
        if (!line.length || NSMaxRange(line) <= at) break;
        NSRange chars = [layout characterRangeForGlyphRange:line actualGlyphRange:NULL];
        if (wrap) {
            NSString *s = [value.string substringWithRange:chars];
            [out addObject:[s stringByTrimmingCharactersInSet:NSCharacterSet.newlineCharacterSet]];
        } else {
            [value enumerateAttributesInRange:chars options:0 usingBlock:^(NSDictionary *attrs, NSRange range, BOOL *stop) {
                NSRange glyphs = [layout glyphRangeForCharacterRange:range actualCharacterRange:NULL];
                NSRect bounds = [layout boundingRectForGlyphRange:glyphs inTextContainer:box];
                [out addObject:@{@"start":@(range.location),@"length":@(range.length),@"frame":rect(bounds),
                                 @"atom":attrs[NSAttachmentAttributeName] ? @YES : @NO}];
            }];
        }
        at = NSMaxRange(line);
    }
    if (!wrap) return encode(out);
    if ([value.string hasSuffix:@"\n"]) [out addObject:@""];
    return VUIString([out componentsJoinedByString:@"\n"]);
}

vx_result VUITextOperation(NSString *op, NSString *key, NSString *value) {
    if ([op isEqual:@"text.editor"] || [op isEqual:@"text.runs"]) {
        NSView *view = host.views[key];
        if (!view || ![host allowed:view] || [view isKindOfClass:NSSecureTextField.class])
            return vx_error("text unavailable");
        if ([op isEqual:@"text.runs"]) {
            if (![view isKindOfClass:NSTextField.class]) return vx_error("expected text label");
            NSAttributedString *rich = [view isKindOfClass:VUIText.class] ? ((VUIText *)view).rich : nil;
            return shape(rich ?: [(NSTextField *)view attributedStringValue],NSWidth(view.bounds),NO);
        }
        NSTextView *text = nil;
        if ([host.kinds[key] isEqual:@"editor"]) text = [(NSScrollView *)view documentView];
        else if ([view isKindOfClass:NSTextField.class]) text = (NSTextView *)[(NSTextField *)view currentEditor];
        if (!text) return vx_error("editor unavailable");
        NSRange selection = text.selectedRange, marked = text.markedRange;
        NSRect caret = [text firstRectForCharacterRange:NSMakeRange(NSMaxRange(selection),0) actualRange:NULL];
        return encode(@{@"selection":@[@(selection.location),@(selection.length)],@"caret":rect(caret),
                        @"marked":text.hasMarkedText ? @[@(marked.location),@(marked.length)] : @[],
                        @"preedit":host.composition[key] ?: (text.hasMarkedText ? [text.string substringWithRange:marked] : @""),
                        @"canUndo":@(text.undoManager.canUndo), @"canRedo":@(text.undoManager.canRedo)});
    }
    if ([op isEqual:@"text.prefix"]) {
        NSUInteger end = 0;
        for (NSInteger i=0; i<key.integerValue && end<value.length; i++)
            end = NSMaxRange([value rangeOfComposedCharacterSequenceAtIndex:end]);
        return VUIString([value substringToIndex:end]);
    }
    NSRange space = [key rangeOfString:@" "];
    NSString *face = space.length ? [key substringFromIndex:NSMaxRange(space)] : @"";
    NSFont *font = VUIFont(key.integerValue,face);
    NSDictionary *attrs = @{NSFontAttributeName:font};
    if ([op isEqual:@"text.wrap"]) {
        NSAttributedString *source = [[NSAttributedString alloc] initWithString:value attributes:attrs];
        return shape(source,face.doubleValue,YES);
    }
    if ([op isEqual:@"text.trim"]) {
        CGFloat width = face.doubleValue;
        if ([value sizeWithAttributes:attrs].width <= width) return VUIString(value);
        if ([@"…" sizeWithAttributes:attrs].width > width) return VUIString(@"");
        NSUInteger lo = 0, hi = value.length;
        while (lo < hi) {
            NSRange r = [value rangeOfComposedCharacterSequenceAtIndex:(lo+hi)/2];
            NSString *candidate = [[value substringToIndex:NSMaxRange(r)] stringByAppendingString:@"…"];
            if ([candidate sizeWithAttributes:attrs].width <= width) lo = NSMaxRange(r);
            else hi = r.location;
        }
        return VUIString([[value substringToIndex:lo] stringByAppendingString:@"…"]);
    }
    if ([op isEqual:@"text.ascent"]) return VUIString(@(ceil(font.ascender)).stringValue);
    if (![@[@"text.width",@"measure",@"text.metrics"] containsObject:op]) return vx_error("unknown text operation");
    NSNumber *width = cachedWidth(value,font);
    if (![op isEqual:@"text.metrics"]) return VUIString(width.stringValue);
    return encode(@{@"width":width,@"ascent":@(font.ascender),@"descent":@(-font.descender),
                    @"leading":@(font.leading),@"capHeight":@(font.capHeight),@"xHeight":@(font.xHeight)});
}
