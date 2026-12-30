#import <AppKit/AppKit.h>
#import "vela.h"

// Matches desktop.Action. Events own their strings until Vela retrieves them.
typedef NS_ENUM(NSUInteger, VUIAction) {
    VUIClick, VUIChange, VUISubmit, VUITimer, VUIResize, VUIClose, VUIScroll
};

@interface VUIGroup : NSView
@end

@interface VUIHost : NSObject <NSWindowDelegate, NSTextFieldDelegate, NSTextViewDelegate>
@property NSWindow *window;
@property NSMutableDictionary<NSString *, NSView *> *views;
@property NSMutableDictionary<NSString *, NSString *> *kinds;
@property NSMutableSet<NSString *> *seen;
@property NSMutableDictionary<NSString *, NSMutableArray *> *stackOrder;
@property NSMutableArray<NSArray *> *events;
@property NSMutableDictionary<NSString *, NSTimer *> *timers;
@property NSArray *current;
@property NSString *focus;
@property BOOL started;
@property BOOL rendering;
@property BOOL closed;
@property NSString *snapshot;
@property NSString *inspection;
@property NSArray *steps;
@property NSUInteger step;
- (void)send:(VUIAction)action key:(NSString *)key value:(NSString *)value;
@end
@interface VUIHost (Controls)
- (void)activate:(NSControl *)control;
- (NSView *)make:(NSString *)kind;
- (NSString *)configure:(NSView *)view kind:(NSString *)kind label:(NSString *)label
                  value:(NSString *)value tint:(NSString *)tint fill:(NSString *)fill
               shortcut:(NSString *)shortcut enabled:(BOOL)enabled;
@end
@interface VUIHost (Snapshot)
- (NSString *)prepareSnapshot;
- (NSString *)stepSnapshot;
@end

NSColor *VUIColor(NSString *value);
@interface VUICanvas : NSView
@property NSString *drawing;
@end
