#import "LabelRuns.h"

enum { maxBytes=256, maxDigits=64, limit=64 };

@interface VUILabelTemplate : NSObject {
@public
    id original;
    CGGlyph base[maxBytes];
    uint16_t replace[maxDigits];
    unsigned count;
}
@end
@implementation VUILabelTemplate
@end

@implementation VUILabelRuns {
    CGGlyph ids[maxBytes];
}
- (instancetype)initWithTemplate:(VUILabelTemplate *)t suffix:(const char *)suffix
                          length:(NSUInteger)n map:(const VUIDecimalMap *)map {
    if ((self = [super init])) {
        _line = t->original;
        memcpy(ids,t->base,t->count*sizeof(CGGlyph));
        for (unsigned i=0; i<n; ++i) {
            CGGlyph g = map->id[suffix[i]-'0'];
            if (g) ids[t->replace[i]] = g;
        }
    }
    return self;
}
- (const CGGlyph *)glyphs { return ids; }
@end

@implementation VUILabelCache {
    NSFont *font;
    VUIDecimalMap map;
    BOOL checked;
    NSMutableDictionary<NSData *,VUILabelTemplate *> *patterns;
}
- (instancetype)initWithFont:(NSFont *)f {
    if ((self = [super init])) font = f;
    return self;
}

// Check what Core Text actually produced, including the mapping from
// logical UTF-16 indices to visual glyph slots. Never assume that the
// number is on the right, or use a substituted digit or fallback face.
- (VUILabelTemplate *)inspect:(id)object suffix:(const char *)suffix length:(NSUInteger)n {
    CTLineRef line = (__bridge CTLineRef)object;
    CFRange range = CTLineGetStringRange(line);
    if (range.location || range.length<(CFIndex)n) return nil;
    CFIndex beginning = range.length-n;
    VUILabelTemplate *t = [VUILabelTemplate new];
    t->original = object;
    memset(t->replace,0xff,sizeof(t->replace));
    unsigned seen = 0;
    for (id part in (__bridge NSArray *)CTLineGetGlyphRuns(line)) {
        CTRunRef run = (__bridge CTRunRef)part;
        CFIndex count = CTRunGetGlyphCount(run);
        if (count>maxBytes-t->count) return nil;
        if (![font isEqual:((__bridge NSDictionary *)CTRunGetAttributes(run))[NSFontAttributeName]]) return nil;
        CGGlyph *base = t->base+t->count;
        CTRunGetGlyphs(run,CFRangeMake(0,count),base);
        CFIndex indices[maxBytes];
        CGSize advances[maxBytes];
        CTRunGetStringIndices(run,CFRangeMake(0,count),indices);
        CTRunGetAdvances(run,CFRangeMake(0,count),advances);
        for (CFIndex j=0; j<count; ++j) {
            CFIndex pos = indices[j]-beginning;
            if (pos<0) continue;
            if (pos>=(CFIndex)n || t->replace[pos]!=UINT16_MAX || CTRunGetStatus(run)!=0) return nil;
            CGGlyph g = map.id[suffix[pos]-'0'];
            if (g && (base[j]!=g || advances[j].width!=map.advance || advances[j].height)) return nil;
            t->replace[pos] = t->count+j;
            ++seen;
        }
        t->count += count;
    }
    return seen==n ? t : nil;
}

- (id)shape:(const char *)bytes length:(NSUInteger)length fallback:(id (^)(void))shape {
    if (length>maxBytes) return shape();
    NSUInteger start = length;
    while (start && bytes[start-1]>='0' && bytes[start-1]<='9') --start;
    NSUInteger n = length-start;
    if (!n || n>maxDigits || (start && bytes[start-1]!=' ')) return shape();
    if (!checked) {
        map = VUIEquivalentDigits((__bridge CTFontRef)font);
        checked = YES;
        if (map.advance>0) patterns = [NSMutableDictionary new];
    }
    if (!patterns) return shape();
    // Only the interchangeable digits disappear from the cache key.
    // NUL cannot occur in a Vela string. All other UTF-8 bytes, including
    // kerning-sensitive digits, must match exactly.
    char key[maxBytes];
    memcpy(key,bytes,length);
    BOOL found = NO;
    for (NSUInteger i=start; i<length; ++i) {
        if (map.id[bytes[i]-'0']) { key[i] = 0; found = YES; }
    }
    if (!found) return shape();
    NSData *pattern = [NSData dataWithBytes:key length:length];
    VUILabelTemplate *t = patterns[pattern];
    if (t) return [[VUILabelRuns alloc] initWithTemplate:t suffix:bytes+start length:n map:&map];
    id original = shape();
    if (original) {
        t = [self inspect:original suffix:bytes+start length:n];
        if (t) {
            if (patterns.count>=limit) [patterns removeAllObjects];
            patterns[pattern] = t;
        }
    }
    return original;
}
@end
