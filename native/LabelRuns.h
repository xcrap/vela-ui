#import <AppKit/AppKit.h>
#import "IndependentGlyphs.h"

// The template owns the positioned runs. The instance owns the replacement
// glyph IDs, computed eagerly before handing the line back to the caller.
@interface VUILabelRuns : NSObject
@property(nonatomic, readonly) id line;
@property(nonatomic, readonly) const CGGlyph *glyphs;
@end

@interface VUILabelCache : NSObject
- (instancetype)initWithFont:(NSFont *)font;
- (id)shape:(const char *)bytes length:(NSUInteger)length
    fallback:(id (^)(void))shape;
@end
