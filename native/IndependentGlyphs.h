// Some fonts have an alphabet of independent glyphs. Derive it once per
// style, using the font's own layout tables. Unsupported tables or failed
// checks leave the alphabet empty and every line goes through Core Text.
#import <Foundation/Foundation.h>
#import <CoreText/CoreText.h>

typedef struct {
    CGGlyph id[128];
    double advance[128];
    double ascent;
} VUIGlyphMap;

typedef struct {
    NSUInteger count;
    double ascent;
    CGPoint positions[]; // immediately followed by count CGGlyph values
} VUIFlatLine;

VUIGlyphMap VUIIndependentGlyphs(NSDictionary *attributes);

// A narrower proof for replacing equal-advance decimal glyphs in an
// already shaped line. An empty map always means shape the complete line.
typedef struct {
    CGGlyph id[10];
    CGFloat advance;
} VUIDecimalMap;
VUIDecimalMap VUIEquivalentDigits(CTFontRef font);
