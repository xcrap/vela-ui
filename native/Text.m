#import "Line.h"
#import "Host.h"
#import "LabelRuns.h"
#import <CoreText/CoreText.h>
#import <xlocale.h>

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

// Retain at most one short, immutable paragraph per calling thread. Width
// belongs to the line breaker, not the paragraph. Font changes invalidate it.
static CTTypesetterRef paragraph(NSAttributedString *value) {
    NSMutableDictionary *thread = NSThread.currentThread.threadDictionary;
    NSArray *previous = thread[@"vela.text.paragraph"];
    if (previous && [previous[0] isEqualToAttributedString:value])
        return (CTTypesetterRef)CFRetain((__bridge CFTypeRef)previous[1]);
    CTTypesetterRef next = CTTypesetterCreateWithAttributedString((__bridge CFAttributedStringRef)value);
    if (next && value.length <= 16384)
        thread[@"vela.text.paragraph"] = @[value, (__bridge id)next];
    return next;
}

static char *digits(char *at, uint64_t n) {
    char tmp[20], *p = tmp + sizeof(tmp);
    do { *--p = '0' + n % 10; n /= 10; } while (n);
    size_t count = tmp + sizeof(tmp) - p;
    memcpy(at, p, count);
    return at + count;
}

// Most font positions are binary fractions. Preserve every bit and use
// the C locale for other coordinates, retaining round-trip precision.
static char *coordinate(char *at, double x) {
    double scaled = fabs(x) * 65536;
    if (scaled < 0x1p53 && scaled == trunc(scaled)) {
        if (x < 0) *at++ = '-';
        uint64_t fixed = (uint64_t)scaled;
        at = digits(at, fixed >> 16);
        unsigned fraction = fixed & 65535;
        if (fraction) *at++ = '.';
        while (fraction) {
            fraction *= 10;
            *at++ = '0' + (fraction >> 16);
            fraction &= 65535;
        }
        return at;
    }
    if (!isfinite(x)) return NULL;
    int count = snprintf_l(at, 33, NULL, "%.17g", x);
    return count > 0 && count <= 32 ? at+count : NULL;
}

static BOOL encodeRun(NSMutableData *out, CTRunRef run, NSFont *font, const CGGlyph *ids,
                      const CGPoint *points, CFIndex n, CFIndex start, CFIndex length, CGFloat baseline) {
    NSString *name = font.familyName ?: @"";
    NSMutableDictionary *thread = NSThread.currentThread.threadDictionary;
    NSArray *known = thread[@"vela.text.family"];
    NSData *family = nil;
    if (known && [known[0] isEqual:name]) family = known[1];
    else {
        family = [NSJSONSerialization dataWithJSONObject:name options:NSJSONWritingFragmentsAllowed error:NULL];
        if (!family) return NO;
        thread[@"vela.text.family"] = @[name, family];
    }
    if (out.length > 1) [out appendBytes:"," length:1];
    [out appendBytes:"{\"family\":" length:10];
    [out appendData:family];
    NSUInteger offset = out.length;
    if (offset > NSUIntegerMax-160 || (NSUInteger)n > (NSUIntegerMax-offset-160)/80) return NO;
    // At most 5 digits per glyph, 32 per coordinate and 5 separators.
    [out increaseLengthBy:160 + (NSUInteger)n*80];
    char *bytes = out.mutableBytes, *p = bytes+offset;
#define WRITE(literal) do { memcpy(p, literal, sizeof(literal)-1); p += sizeof(literal)-1; } while (0)
    WRITE(",\"glyphs\":[");
    CGGlyph idBuffer[128];
    CGPoint pointBuffer[128];
    for (CFIndex i=0; i<n; i++) {
        if (i) *p++ = ',';
        if (!ids && i%128==0) CTRunGetGlyphs(run, CFRangeMake(i, MIN(128,n-i)), idBuffer);
        p = digits(p, ids ? ids[i] : idBuffer[i%128]);
    }
    WRITE("],\"lineLength\":");
    p = digits(p, length);
    WRITE(",\"lineStart\":");
    p = digits(p, start);
    WRITE(",\"positions\":[");
    for (CFIndex i=0; i<n; i++) {
        if (i) *p++ = ',';
        if (!points && i%128==0) CTRunGetPositions(run, CFRangeMake(i, MIN(128,n-i)), pointBuffer);
        CGPoint pos = points ? points[i] : pointBuffer[i%128];
        *p++ = '[';
        if (!(p = coordinate(p, pos.x))) return NO;
        *p++ = ',';
        if (!(p = coordinate(p, baseline-pos.y))) return NO;
        *p++ = ']';
    }
    WRITE("],\"rtl\":");
    *p++ = (run && (CTRunGetStatus(run) & kCTRunStatusRightToLeft)) ? '1' : '0';
    *p++ = '}';
#undef WRITE
    out.length = p-bytes;
    return YES;
}

static BOOL appendRun(NSMutableData *out, CTRunRef run, CFIndex start, CFIndex length, CGFloat baseline) {
    NSFont *font = ((__bridge NSDictionary *)CTRunGetAttributes(run))[NSFontAttributeName];
    return encodeRun(out, run, font, CTRunGetGlyphsPtr(run), CTRunGetPositionsPtr(run),
                     CTRunGetGlyphCount(run), start, length, baseline);
}

// The Vela application thread owns a single explicit batch. A line stays
// alive through validation or paint without transferring a glyph array.
// Advancing the generation prevents a closed batch from aliasing a new one.
static uint64_t generation;
static NSDictionary *lineAttributes;
static NSMutableArray *lineStorage;
static char *lastInput;
static uint64_t lastIndex;
static VUIGlyphMap lineMap;
static NSFont *mapFont;
static bool prepared;
static VUILabelCache *patterns;

static NSData *independentLine(const unsigned char *input, size_t count) {
    // Limit accumulation error and storage to short, single-script runs.
    if (!count || count > 256) return nil;
    if (!prepared) {
        NSFont *font = lineAttributes[NSFontAttributeName];
        if (![mapFont isEqual:font]) {
            lineMap = VUIIndependentGlyphs(lineAttributes);
            mapFont = font;
        }
        prepared = true;
    }
    for (size_t i=0; i<count; ++i)
        if (input[i] >= 128 || !lineMap.id[input[i]]) return nil;
    NSMutableData *data = [[NSMutableData alloc] initWithLength:
        sizeof(VUIFlatLine)+count*(sizeof(CGPoint)+sizeof(CGGlyph))];
    if (!data) return nil;
    VUIFlatLine *flat = data.mutableBytes;
    flat->count = count;
    flat->ascent = lineMap.ascent;
    CGGlyph *ids = (CGGlyph *)(flat->positions+count);
    double x = 0;
    for (size_t i=0; i<count; ++i) {
        ids[i] = lineMap.id[input[i]];
        flat->positions[i] = CGPointMake(x,0);
        x += lineMap.advance[input[i]];
    }
    return data;
}

uint64_t vx_ext_uiLineAdd(uint64_t batch, const char *input) {
    if (!lineStorage || batch != generation) return 0;
    if (lastInput && strcmp(lastInput,input)==0) return lastIndex;
    // Reject the Unicode newline set, including NEL and paragraph separators.
    // Avoid allocating a character set and an autorelease pool for each label.
    const unsigned char *p = (const unsigned char *)input;
    for (; *p; ++p) {
        if ((*p>=10 && *p<=13) || (*p==0xc2 && p[1]==0x85) ||
            (*p==0xe2 && p[1]==0x80 && (p[2]==0xa8 || p[2]==0xa9))) return 0;
    }
    size_t length = p-(const unsigned char *)input;
    id line = independentLine((const unsigned char *)input,length);
    if (!line) line = [patterns shape:input length:length fallback:^id{
        return CFBridgingRelease(VUICreateLine(input,length,lineAttributes));
    }];
    if (!line) return 0;
    [lineStorage addObject:line];
    free(lastInput);
    lastInput = strdup(input);
    lastIndex = lineStorage.count;
    return lastIndex;
}

static vx_result linesOperation(NSString *op, NSString *key, NSString *value) {
    if ([op isEqual:@"text.lines.begin"]) {
        if (lineStorage || generation == INT64_MAX) return vx_error("line batch unavailable");
        lineAttributes = @{NSFontAttributeName:VUIFont(key.integerValue,value)};
        lineStorage = [NSMutableArray new];
        prepared = false;
        patterns = [[VUILabelCache alloc] initWithFont:lineAttributes[NSFontAttributeName]];
        return VUIString(@(++generation).stringValue);
    }
    if (!lineStorage || key.longLongValue != generation) return vx_error("closed line batch");
    if ([op isEqual:@"text.lines.end"]) {
        free(lastInput);
        lastInput = NULL;
        lineStorage = nil;
        patterns = nil;
        lineAttributes = nil;
        return vx_ok("",0);
    }
    NSUInteger index = value.integerValue;
    if (![op isEqual:@"text.lines.runs"] || !index || index > lineStorage.count)
        return vx_error("unknown line");
    id object = lineStorage[index-1];
    NSMutableData *out = [NSMutableData dataWithBytes:"[" length:1];
    if ([object isKindOfClass:NSData.class]) {
        const VUIFlatLine *flat = [object bytes];
        const CGGlyph *ids = (const CGGlyph *)(flat->positions+flat->count);
        if (!encodeRun(out,NULL,lineAttributes[NSFontAttributeName],ids,flat->positions,
                       flat->count,0,flat->count,flat->ascent))
            return vx_error("cannot encode line");
    } else {
        VUILabelRuns *variant = [object isKindOfClass:VUILabelRuns.class] ? object : nil;
        CTLineRef line = (__bridge CTLineRef)(variant ? variant.line : object);
        const CGGlyph *ids = variant.glyphs;
        CGFloat ascent = 0;
        CTLineGetTypographicBounds(line, &ascent, NULL, NULL);
        CFRange range = CTLineGetStringRange(line);
        for (id part in (__bridge NSArray *)CTLineGetGlyphRuns(line)) {
            CTRunRef run = (__bridge CTRunRef)part;
            NSFont *font = ((__bridge NSDictionary *)CTRunGetAttributes(run))[NSFontAttributeName];
            CFIndex count = CTRunGetGlyphCount(run);
            if (!encodeRun(out,run,font,ids ?: CTRunGetGlyphsPtr(run),CTRunGetPositionsPtr(run),
                           count,range.location,range.length,ascent)) return vx_error("cannot encode line");
            if (ids) ids += count;
        }
    }
    [out appendBytes:"]" length:1];
    return vx_ok(out.bytes, out.length);
}

// Produce visual runs, preserving the logical line range in UTF-16 units.
// The typesetter resolves fallback fonts and script direction per run.
static vx_result glyphRuns(NSAttributedString *value, CGFloat width, BOOL caretMap) {
    NSMutableString *stops = caretMap ? [NSMutableString string] : nil;
    CTTypesetterRef typesetter = paragraph(value);
    if (!typesetter) return vx_error("text layout failed");
    NSMutableData *out = caretMap ? nil : [NSMutableData dataWithBytes:"[" length:1];
    CGFloat y = 0;
    for (CFIndex start = 0; start < (CFIndex)value.length;) {
        CFIndex length = CTTypesetterSuggestLineBreak(typesetter, start, MAX(1, width));
        if (length < 1) length = [value.string rangeOfComposedCharacterSequenceAtIndex:start].length;
        CTLineRef line = CTTypesetterCreateLine(typesetter, CFRangeMake(start, length));
        if (!line) { CFRelease(typesetter); return vx_error("line layout failed"); }
        CGFloat ascent, descent, leading;
        CTLineGetTypographicBounds(line, &ascent, &descent, &leading);
        if (caretMap) {
            // Keep logical order even if visual offsets decrease in an RTL run.
            NSUInteger end = start + length;
            for (NSUInteger i = start; i < end;) {
                CGFloat x = CTLineGetOffsetForStringIndex(line, i, NULL);
                [stops appendFormat:@"%lu %lld ", (unsigned long)i, llround(fmax(x, 0) * 64)];
                i = NSMaxRange([value.string rangeOfComposedCharacterSequenceAtIndex:i]);
            }
            CGFloat x = CTLineGetOffsetForStringIndex(line, end, NULL);
            [stops appendFormat:@"%lu %lld\n", (unsigned long)end, llround(fmax(x, 0) * 64)];
        } else for (id object in (__bridge NSArray *)CTLineGetGlyphRuns(line)) {
            CTRunRef run = (__bridge CTRunRef)object;
            if (!appendRun(out, run, start, length, y+ascent)) {
                CFRelease(line);
                CFRelease(typesetter);
                return vx_error("cannot encode text");
            }
        }
        y += ascent + descent + leading;
        start += length;
        CFRelease(line);
    }
    CFRelease(typesetter);
    if (caretMap) {
        if (!value.length || [value.string hasSuffix:@"\n"])
            [stops appendFormat:@"%lu 0\n", (unsigned long)value.length];
        return VUIString(stops);
    }
    [out appendBytes:"]" length:1];
    return vx_ok(out.bytes, out.length);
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
    if ([op hasPrefix:@"text.lines."]) return linesOperation(op,key,value);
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
    if ([op isEqual:@"text.register"]) {
        NSURL *url = [NSURL fileURLWithPath:value];
        CFErrorRef error = NULL;
        BOOL ok = CTFontManagerRegisterFontsForURL((__bridge CFURLRef)url, kCTFontManagerScopeProcess, &error);
        if (!ok && error && CFErrorGetCode(error) == kCTFontManagerErrorAlreadyRegistered) ok = YES;
        if (error) CFRelease(error);
        if (ok) {
            mapFont = nil;
            [host.metrics removeAllObjects];
            NSMutableDictionary *thread = NSThread.currentThread.threadDictionary;
            [thread removeObjectForKey:@"vela.text.paragraph"];
            [thread removeObjectForKey:@"vela.text.style"];
        }
        return ok ? vx_ok("",0) : vx_error("cannot register font");
    }
    NSRange space = [key rangeOfString:@" "];
    NSString *face = space.length ? [key substringFromIndex:NSMaxRange(space)] : @"";
    if ([op isEqual:@"text.shape"] || [op isEqual:@"text.carets"]) {
        NSMutableDictionary *thread = NSThread.currentThread.threadDictionary;
        NSArray *last = thread[@"vela.text.style"];
        if (!last || ![last[0] isEqual:key]) {
            NSRange sep = [face rangeOfString:@" "];
            NSString *style = sep.length ? [face substringFromIndex:NSMaxRange(sep)] : @"";
            last = @[key, @{NSFontAttributeName:VUIFont(key.integerValue,style)}, @(face.doubleValue)];
            thread[@"vela.text.style"] = last;
        }
        NSAttributedString *source = [[NSAttributedString alloc] initWithString:value attributes:last[1]];
        return glyphRuns(source,[last[2] doubleValue],[op isEqual:@"text.carets"]);
    }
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
