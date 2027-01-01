#import <Foundation/Foundation.h>
#import "IndependentGlyphs.h"

// Check only whether a lookup *can* apply. Never interpret a substitution
// as active based on its feature tag. Consider every script and language.
// The low 62 bits track which source characters can reach each glyph.
static const char alphabet[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789";
typedef struct {
    uint64_t origin[65536];
    uint64_t excluded;
    size_t budget;
} Candidates;

typedef struct {
    const uint8_t *bytes;
    size_t length;
    Candidates *set;
    bool valid;
} Reader;

// Every offset is a byte offset within one table. Bound work even for
// repeated references to the same subtable or overlapping coverage ranges.
static unsigned word(Reader *r, size_t at) {
    if (!r->valid || !r->set->budget || at + 2 > r->length) {
        r->valid = false;
        return 0;
    }
    --r->set->budget;
    return (r->bytes[at] << 8) | r->bytes[at+1];
}
static size_t relative(Reader *r, size_t base, size_t field) {
    unsigned delta = word(r, field);
    if (!delta) r->valid = false;
    return base + delta;
}

// Single and alternate substitutions can change the input to later
// lookups. Propagate every possible output, including optional variants.
static void propagate(Reader *r, size_t table, unsigned type, unsigned glyph, unsigned index) {
    uint64_t from = r->set->origin[glyph];
    unsigned format = word(r, table);
    if (type == 1 && format == 1) {
        uint16_t replacement = glyph + word(r, table+4);
        r->set->origin[replacement] |= from;
    } else if (index >= word(r, table+4)) {
        r->valid = false;
    } else if (type == 1 && format == 2) {
        r->set->origin[word(r, table+6+2*index)] |= from;
    } else if (type == 3 && format == 1) {
        size_t alternates = relative(r, table, table+6+2*index);
        unsigned length = word(r, alternates);
        for (unsigned j=0; j<length && r->valid; ++j)
            r->set->origin[word(r, alternates+2+2*j)] |= from;
    } else r->valid = false;
}

static uint64_t coverage(Reader *r, size_t at, size_t sub, unsigned type) {
    unsigned format = word(r, at), count = word(r, at+2);
    if (format != 1 && format != 2) r->valid = false;
    uint64_t hit = 0;
    unsigned index = 0, previous = 0;
    at += 4;
    for (unsigned i=0; i<count && r->valid; i++, at+=format==1 ? 2 : 6) {
        unsigned start = word(r, at);
        unsigned end = format == 1 ? start : word(r, at+2);
        if (start > end || (i && start <= previous) ||
            (format == 2 && word(r, at+4) != index) || end-start+1 > r->set->budget) {
            r->valid = false;
            break;
        }
        r->set->budget -= end-start+1;
        for (unsigned g=start; g<=end && r->valid; g++,index++) {
            if (!r->set->origin[g]) continue;
            hit |= r->set->origin[g];
            if (type) propagate(r, sub, type, g, index);
        }
        previous = end;
    }
    return hit;
}

static bool inspect(Candidates *set, NSData *data, bool substitutions) {
    Reader reader = {data.bytes, data.length, set, true}, *r = &reader;
    if (word(r,0) != 1 || word(r,2) != 0) return false;
    size_t list = relative(r, 0, 8);
    unsigned count = word(r, list);
    for (unsigned i=0; i<count && r->valid; i++) {
        size_t lookup = relative(r, list, list+2+2*i);
        unsigned type = word(r,lookup), entries = word(r,lookup+4);
        for (unsigned j=0; j<entries && r->valid; j++) {
            size_t sub = relative(r, lookup, lookup+6+2*j);
            if (substitutions && type == 6 && word(r,sub) == 3) {
                // A chained substitution requires every context position.
                // Decline the entire font if a chain might match.
                size_t at = sub+2;
                bool possible = true;
                for (int group=0; group<3; group++) {
                    unsigned n = word(r,at);
                    at += 2;
                    for (unsigned k=0; k<n && r->valid; k++, at+=2)
                        if (!coverage(r,relative(r,sub,at),0,0)) possible = false;
                }
                if (possible) return false;
            } else if (substitutions && (type == 1 || type == 3)) {
                coverage(r,relative(r,sub,sub+2),sub,type);
            } else if ((substitutions && type == 4) ||
                       (!substitutions && (type == 1 || type == 2 || type == 4))) {
                // Ligatures, positioning, pair kerning and mark attachment
                // all require the first glyph in their coverage table.
                set->excluded |= coverage(r,relative(r,sub,sub+2),0,0);
            } else return false;
        }
    }
    return r->valid;
}

static bool eligible(CTFontRef font, Candidates *set, const CGGlyph *ids) {
    CFArrayRef tags = CTFontCopyAvailableTables(font,0);
    if (!tags) return false;
    bool supported = true, gs = false, gp = false;
    for (CFIndex i=0; i<CFArrayGetCount(tags); i++) {
        switch ((uint32_t)(uintptr_t)CFArrayGetValueAtIndex(tags,i)) {
        case 'morx': case 'mort': case 'kerx': case 'kern': case 'trak':
        case 'fvar': case 'Silf': case 'ankr': case 'opbd': supported = false; break;
        case 'GSUB': gs = true; break;
        case 'GPOS': gp = true; break;
        }
    }
    CFRelease(tags);
    if (!supported) return false;
    set->budget = 1<<20;
    for (unsigned i=0; alphabet[i]; ++i) set->origin[ids[i]] |= 1ULL<<i;
    if (gs && !inspect(set,CFBridgingRelease(CTFontCopyTable(font,'GSUB',0)),true)) return false;
    // The probe below requires final substitutions to be identity. GPOS
    // sees only the final glyphs. It cannot change their IDs.
    if (!gp) return true;
    memset(set->origin,0,sizeof(set->origin));
    for (unsigned i=0; alphabet[i]; ++i) set->origin[ids[i]] |= 1ULL<<i;
    return inspect(set,CFBridgingRelease(CTFontCopyTable(font,'GPOS',0)),false);
}

VUIGlyphMap VUIIndependentGlyphs(NSDictionary *attributes) {
    CTFontRef font = (__bridge CTFontRef)attributes[(__bridge NSString *)kCTFontAttributeName];
    VUIGlyphMap map = {0};
    if (!font) return map;
    UniChar chars[sizeof(alphabet)];
    CGGlyph ids[sizeof(alphabet)];
    for (unsigned i=0; alphabet[i]; ++i) chars[i] = alphabet[i];
    if (!CTFontGetGlyphsForCharacters(font,chars,ids,sizeof(alphabet)-1)) return map;
    Candidates *set = calloc(1,sizeof(Candidates));
    if (!set) return map;
    bool ok = eligible(font,set,ids);
    uint64_t excluded = set->excluded;
    free(set);
    if (!ok) return map;
    unsigned n = 0;
    for (unsigned i=0; alphabet[i]; ++i) {
        if (excluded & (1ULL<<i)) continue;
        chars[n] = alphabet[i];
        ids[n++] = ids[i];
    }
    if (!n) return map;
    NSString *s = [NSString stringWithCharacters:chars length:n];
    NSAttributedString *sample = [[NSAttributedString alloc] initWithString:s attributes:attributes];
    CTLineRef line = CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)sample);
    if (!line) return map;
    CTLineGetTypographicBounds(line,&map.ascent,NULL,NULL);
    CFArrayRef runs = CTLineGetGlyphRuns(line);
    if (CFArrayGetCount(runs) == 1) {
        CTRunRef run = CFArrayGetValueAtIndex(runs,0);
        const void *actual = CFDictionaryGetValue(CTRunGetAttributes(run),kCTFontAttributeName);
        if (actual && CFEqual(actual,font) && CTRunGetGlyphCount(run) == n && !CTRunGetStatus(run)) {
            CGGlyph glyphs[sizeof(alphabet)];
            CGSize widths[sizeof(alphabet)];
            CGPoint points[sizeof(alphabet)];
            CTRunGetGlyphs(run,CFRangeMake(0,n),glyphs);
            CTRunGetAdvances(run,CFRangeMake(0,n),widths);
            CTRunGetPositions(run,CFRangeMake(0,n),points);
            double x = 0;
            for (unsigned i=0; i<n; ++i) {
                if (glyphs[i]!=ids[i] || points[i].x!=x || points[i].y!=0 ||
                    widths[i].height!=0 || !(widths[i].width>0)) {
                    map = (VUIGlyphMap){0};
                    break;
                }
                map.id[chars[i]] = ids[i];
                map.advance[chars[i]] = widths[i].width;
                x += widths[i].width;
            }
        }
    }
    CFRelease(line);
    return map;
}
