#import <AppKit/AppKit.h>
#import "vela.h"

// Matches desktop.Action. Events own their strings until Vela retrieves them.
typedef NS_ENUM(NSUInteger, VUIAction) {
    VUIClick, VUIChange, VUISubmit, VUITimer, VUIResize, VUIClose, VUIScroll,
    VUIDismiss, VUIMenu, VUIPointer, VUIDrag, VUIHover, VUIWheel, VUIKey, VUIFocus, VUIFile, VUIFrame, VUIRequestClose, VUIWake, VUIDrop
};

@interface VUIShader : NSImageView
@property NSString *diagnostic;
- (NSString *)render:(NSString *)source;
@end
@interface VUIGroup : NSView <NSDraggingDestination>
@property NSGradient *gradient;
@property NSTrackingArea *tracking;
@property NSColor *highlight, *normal;
@property BOOL inside;
@property BOOL fileDrop;
@property NSArray<NSString *> *incomingPaths;
- (BOOL)canReceiveFiles;
- (BOOL)receivePaths:(NSArray<NSString *> *)paths;
@end

@interface VUIHost : NSObject <NSApplicationDelegate, NSWindowDelegate, NSTextFieldDelegate, NSTextViewDelegate>
@property NSWindow *window;
@property NSString *name;
@property NSString *modal;
@property NSString *returnFocus;
@property NSString *lastFocus;
@property BOOL confirmClose;
@property BOOL watchFocus;
@property NSMutableDictionary<NSString *, NSDictionary *> *styles;
@property NSMutableDictionary<NSString *, NSArray *> *patches;
@property NSMutableDictionary<NSString *, NSString *> *bindings;
@property NSMutableDictionary<NSString *, id> *sources, *terminals, *hotkeys;
@property NSUInteger updates, mounts, frames;
@property BOOL hasFocus;
@property NSView *capture;
@property (weak) NSView *hovered;
@property BOOL keyboardFocus;
@property NSEventModifierFlags modifiers;
@property NSMutableDictionary *cache, *metrics, *resources, *symbols;
@property NSMutableArray *timeline;
@property NSDictionary *priorSemantics;
@property uint64_t testClock;
@property NSUInteger changedRoles, createdViews, frameUpdates;
@property NSInteger motionPolicy, quitPolicy;
@property BOOL testLive;
@property id displayLink;
@property NSString *frameKey;
@property NSPopover *popover;
@property NSMutableDictionary *preferences;
@property NSMutableDictionary<NSString *, NSView *> *views;
@property NSMutableDictionary<NSString *, NSString *> *kinds;
@property NSMutableSet<NSString *> *seen;
@property NSMutableDictionary<NSString *, NSMutableArray *> *stackOrder;
@property NSMutableArray<NSArray *> *events;
@property NSMutableDictionary<NSString *, NSTimer *> *timers;
@property NSMutableDictionary<NSString *, NSTask *> *jobs;
@property NSArray *current;
@property NSString *focus;
@property BOOL started;
@property BOOL rendering;
@property BOOL closed;
@property NSString *snapshot, *trace, *semantics;
@property NSMutableDictionary *composition, *sharedFrames;
@property NSPoint lastPoint;
@property NSMutableDictionary *deadlines;
@property uint64_t frameStart, layoutStart, layoutMicros, coalescedTicks;
@property BOOL reusedLayout;
@property NSString *inspection;
@property NSBitmapImageRep *inspectionBitmap;
@property NSArray *steps;
@property NSUInteger step;
- (void)send:(VUIAction)action key:(NSString *)key value:(NSString *)value;
@end
extern VUIHost *host;
extern NSMutableDictionary<NSString *,VUIHost *> *windows;
void VUIWakePump(void);
vx_result VUIString(NSString *value);
@interface VUIHost (Interaction)
- (void)cancelPointer;
- (BOOL)routeKey:(NSString *)chord repeated:(BOOL)repeat;
- (BOOL)canDismiss:(BOOL)escape;
- (BOOL)allowed:(NSView *)view;
- (BOOL)route:(NSEvent *)event;
- (BOOL)shortcut:(NSString *)shortcut;
- (NSString *)focused;
- (void)resolveModal:(NSString *)key;
- (void)menuItem:(NSMenuItem *)item;
- (void)stopSources;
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
- (NSDictionary *)semanticMap;
@end

NSColor *VUIColor(NSString *value);
@interface VUISlider : NSSlider
@property NSString *thumb;
@property double mate;
@end
@interface VUICanvas : NSView
@property NSString *drawing;
@property NSUInteger dropped;
@end

@interface VUIText : NSTextField
@property NSAttributedString *rich;
@end
@interface VUIButton : NSButton
@property NSString *symbol;
@property NSColor *ink, *hover;
@property NSString *placement;
@property BOOL inside;
@property NSTrackingArea *tracking;
@end
NSDictionary *VUIOptions(NSString *options);
NSString *VUIStyle(NSView *view, NSDictionary *style, BOOL animate);
void VUIAnimate(NSView *view, NSRect prior, BOOL created, NSDictionary *style);
void VUIRemove(NSView *view, NSDictionary *style);
@interface VUIHost (Capture)
- (NSString *)captureAt:(NSString *)path;
- (NSDictionary *)inspect;
@end

void VUIEndTerminal(id session);
NSAttributedString *VUITerminalContent(NSString *key);
vx_result VUITerminalCommand(NSString *op, NSString *key, NSString *value);
vx_result VUIPlatform(NSString *op, NSString *key, NSString *value);

vx_result VUIExtras(NSString *op, NSString *key, NSString *value);
@protocol MTLTexture;
// Bind a shader-readable texture on the UI thread after its producer completes.
// Rebind after an in-place update so retained surfaces render the new content.
BOOL VUIBindTexture(NSString *key, id<MTLTexture> texture);
vx_result VUIResource(NSString *op, NSString *key, NSString *value);
vx_result VUITextOperation(NSString *op, NSString *key, NSString *value);
NSFont *VUIFont(CGFloat size, NSString *face);

BOOL VUIReflow(VUIHost *target);
