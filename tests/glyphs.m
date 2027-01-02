// Exercise the real font filter and compare every position with Core Text.
// Optional arguments name additional local test fonts.
#import <AppKit/AppKit.h>
// Compile the private table reader into the test so malformed fixtures
// never have to be registered with a system font service.
#import "../native/IndependentGlyphs.m"

static void tables(void) {
    // One GPOS pair lookup with a single covered first glyph.
    uint8_t bytes[] = {0,1, 0,0, 0,0, 0,0, 0,10, 0,1, 0,4,
                       0,2, 0,0, 0,1, 0,8, 0,1, 0,4, 0,1, 0,1, 0,45};
    Candidates *set = calloc(1,sizeof(Candidates));
    NSCAssert(set, @"test allocation");
    // A changed digit can also be the *second* member of a pair.
    uint8_t kern[] = {0,0,0,1, 0,0,0,20,0,1, 0,1,0,6,0,0,0,0, 0,37,0,42,255,255};
    set->origin[42] = 2;
    for (size_t length=0; length<=sizeof(kern); ++length) {
        set->budget = 100;
        bool ok = decimalKern(set,[NSData dataWithBytes:kern length:length]);
        NSCAssert(ok == (length == sizeof(kern)), @"truncated kern pair");
    }
    NSCAssert(set->excluded == 2, @"missed second glyph");
    set->excluded = 0;
    set->origin[45] = 4;
    for (size_t length=0; length<=sizeof(bytes); length++) {
        set->budget = 100;
        bool ok = inspect(set,[NSData dataWithBytes:bytes length:length],false);
        NSCAssert(ok == (length == sizeof(bytes)), @"truncated coverage");
    }
    NSCAssert(set->excluded == 4, @"missed kerning");
    set->budget = 4;
    NSCAssert(!inspect(set,[NSData dataWithBytes:bytes length:sizeof(bytes)],false), @"budget");
    set->budget = 100;
    bytes[14] = 0xff;
    NSCAssert(!inspect(set,[NSData dataWithBytes:bytes length:sizeof(bytes)],false), @"unknown lookup");
    free(set);
}

static bool compare(NSDictionary *attributes, VUIGlyphMap *map, const char *input) {
    NSAttributedString *value = [[NSAttributedString alloc] initWithString:@(input) attributes:attributes];
    CTLineRef line = CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)value);
    NSCAssert(line, @"Core Text failed");
    CGFloat ascent = 0;
    CTLineGetTypographicBounds(line, &ascent, NULL, NULL);
    CFArrayRef runs = CTLineGetGlyphRuns(line);
    bool ok = ascent == map->ascent && CFArrayGetCount(runs) == 1;
    if (ok) {
        CTRunRef run = CFArrayGetValueAtIndex(runs, 0);
        NSUInteger n = strlen(input);
        ok = CTRunGetGlyphCount(run) == n && !CTRunGetStatus(run);
        if (ok) {
            CGPoint positions[256];
            CGGlyph ids[256];
            CTRunGetPositions(run,CFRangeMake(0,n),positions);
            CTRunGetGlyphs(run,CFRangeMake(0,n),ids);
            double x = 0;
            for (NSUInteger i=0; i<n; i++) {
                unsigned c = input[i];
                if (map->id[c]!=ids[i] || positions[i].x!=x || positions[i].y!=0) {
                    ok = false;
                    break;
                }
                x += map->advance[c];
            }
        }
    }
    CFRelease(line);
    return ok;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        tables();
        for (int i=1;i<argc;i++)
            if (!CTFontManagerRegisterFontsForURL((__bridge CFURLRef)[NSURL fileURLWithPath:@(argv[i])],
                                                   kCTFontManagerScopeProcess,NULL)) return 1;
        size_t active = 0, checked = 0;
        for (NSString *name in NSFontManager.sharedFontManager.availableFonts) {
            for (NSNumber *size in @[@11,@16,@23]) @autoreleasepool {
                NSFont *font = [NSFont fontWithName:name size:size.doubleValue];
                if (!font) continue;
                NSDictionary *attributes = @{NSFontAttributeName:font};
                VUIGlyphMap map = VUIIndependentGlyphs(attributes);
                char chars[128];
                unsigned count = 0;
                for (int c=1;c<128;c++) if (map.id[c]) chars[count++]=c;
                if (!count) continue;
                ++active;
                uint32_t seed = 913;
                for (int length=1;length<=256;length*=2) {
                    char input[257];
                    for (int j=0;j<length;j++) {
                        seed = seed * 1664525u + 1013904223u;
                        input[j] = chars[(seed>>8)%count];
                    }
                    input[length] = 0;
                    if (!compare(attributes,&map,input)) {
                        fprintf(stderr,"%s %d: different layout for %s\n",name.UTF8String,size.intValue,input);
                        return 1;
                    }
                    ++checked;
                }
            }
        }
        printf("%zu independent alphabets, %zu layouts checked\n",active,checked);
    }
}
