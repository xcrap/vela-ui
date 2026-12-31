#import "Transcript.h"

// Screen state is session-local. A recording takes the same path as a PTY.
@interface VUIScreen : VUITranscript
@property (copy) void (^send)(NSData *);
- (void)resize:(int)cols rows:(int)rows;
- (void)feed:(NSData *)bytes;
- (BOOL)key:(NSString *)name;
- (void)paste:(NSString *)text;
- (NSUInteger)imageCount;
@end
