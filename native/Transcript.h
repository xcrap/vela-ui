#import <AppKit/AppKit.h>

// A bounded attributed transcript. Output is always treated as data.
@interface VUITranscript : NSObject
@property NSMutableAttributedString *value;
@property NSMutableString *sequence;
@property NSString *link;
@property NSUInteger escape, cursor;
@property NSColor *ink, *background;
@property BOOL bold, underline;
- (void)append:(NSString *)part;
- (NSArray *)links;
@end
