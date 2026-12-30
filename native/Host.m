#import "Host.h"

static VUIHost *host;

static vx_result result(NSString *value) {
    return vx_ok(value.UTF8String, [value lengthOfBytesUsingEncoding:NSUTF8StringEncoding]);
}

@implementation VUIHost
- (void)send:(VUIAction)action key:(NSString *)key value:(NSString *)value {
    if (self.rendering || self.closed) return;
    if (action == VUIScroll && [self.events.lastObject.firstObject integerValue] == VUIScroll &&
        [self.events.lastObject[1] isEqual:key]) [self.events removeLastObject];
    if (action == VUIResize && [self.events.lastObject.firstObject integerValue] == VUIResize) return;
    [self.events addObject:@[@(action), key, value]];
}
- (void)scrolled:(NSNotification *)note {
    NSClipView *clip = note.object;
    NSString *key = clip.enclosingScrollView.identifier;
    if (!key || ![self.seen containsObject:key]) return;
    [self send:VUIScroll key:key value:@((NSInteger)MAX(0,clip.bounds.origin.y)).stringValue];
}
- (void)windowDidResize:(NSNotification *)note { [self send:VUIResize key:@"" value:@""]; }
- (void)windowWillClose:(NSNotification *)note { self.closed = YES; }
@end

static void installMenu(NSString *title) {
    NSMenu *bar = [NSMenu new];
    NSMenu *app = [[NSMenu alloc] initWithTitle:title];
    [bar addItemWithTitle:title action:nil keyEquivalent:@""].submenu = app;
    [app addItemWithTitle:@"Close Window" action:@selector(performClose:) keyEquivalent:@"w"];
    [app addItemWithTitle:[@"Quit " stringByAppendingString:title] action:@selector(terminate:) keyEquivalent:@"q"];
    NSMenu *edit = [[NSMenu alloc] initWithTitle:@"Edit"];
    [bar addItemWithTitle:@"Edit" action:nil keyEquivalent:@""].submenu = edit;
    [edit addItemWithTitle:@"Undo" action:@selector(undo:) keyEquivalent:@"z"];
    [edit addItemWithTitle:@"Redo" action:@selector(redo:) keyEquivalent:@"Z"];
    [edit addItem:[NSMenuItem separatorItem]];
    [edit addItemWithTitle:@"Cut" action:@selector(cut:) keyEquivalent:@"x"];
    [edit addItemWithTitle:@"Copy" action:@selector(copy:) keyEquivalent:@"c"];
    [edit addItemWithTitle:@"Paste" action:@selector(paste:) keyEquivalent:@"v"];
    [edit addItemWithTitle:@"Select All" action:@selector(selectAll:) keyEquivalent:@"a"];
    NSApp.mainMenu = bar;
}

vx_result vx_ext_uiOpen(const char *title, uint64_t w, uint64_t h) {
    @autoreleasepool {
        if (host) return vx_error("window.open supports one window per process");
        if (!w || !h || w > 16384 || h > 16384) return vx_error("window size must be 1..16384 points");
        [NSApplication sharedApplication];
        host = [VUIHost new];
        host.views = [NSMutableDictionary new];
        host.kinds = [NSMutableDictionary new];
        host.events = [NSMutableArray new];
        host.seen = [NSMutableSet new];
        host.timers = [NSMutableDictionary new];
        NSString *error = [host prepareSnapshot];
        if (error) return vx_error(error.UTF8String);
        [NSApp setActivationPolicy:host.snapshot ? NSApplicationActivationPolicyProhibited : NSApplicationActivationPolicyRegular];
        NSWindowStyleMask style = NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                                  NSWindowStyleMaskResizable | NSWindowStyleMaskMiniaturizable;
        NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,w,h)
                                                      styleMask:style backing:NSBackingStoreBuffered defer:NO];
        if (!window) return vx_error("could not create window");
        window.releasedWhenClosed = NO;
        window.title = @(title);
        window.contentView = [[VUIGroup alloc] initWithFrame:NSMakeRect(0,0,w,h)];
        window.contentMinSize = NSMakeSize(w, h);
        window.contentView.wantsLayer = YES;
        window.delegate = host;
        host.window = window;
        if (!host.snapshot) {
            installMenu(window.title);
            [window center];
        }
        [NSApp finishLaunching];
        return vx_ok("", 0);
    }
}

uint64_t vx_ext_uiWidth(void) { return host.window.contentView.bounds.size.width; }
uint64_t vx_ext_uiHeight(void) { return host.window.contentView.bounds.size.height; }
void vx_ext_uiTheme(uint64_t theme) {
    @autoreleasepool {
        NSAppearance *appearance = nil;
        if (theme) appearance = [NSAppearance appearanceNamed:theme == 1 ? NSAppearanceNameAqua : NSAppearanceNameDarkAqua];
        if (host.window.appearance != appearance) host.window.appearance = appearance;
    }
}
void vx_ext_uiFocus(const char *key) { @autoreleasepool { host.focus = @(key); } }
void vx_ext_uiAfter(const char *key, uint64_t milliseconds) {
    @autoreleasepool {
        NSString *name = @(key);
        [host.timers[name] invalidate];
        host.timers[name] = [NSTimer scheduledTimerWithTimeInterval:milliseconds / 1000.0 repeats:NO block:^(NSTimer *timer) {
            [host.timers removeObjectForKey:name];
            [host send:VUITimer key:name value:@""];
            // Wake a blocking nextEventMatchingMask even when there is no mouse input.
            [NSApp postEvent:[NSEvent otherEventWithType:NSEventTypeApplicationDefined location:NSZeroPoint
                                          modifierFlags:0 timestamp:0 windowNumber:0 context:nil
                                                subtype:0 data1:0 data2:0] atStart:NO];
        }];
    }
}
void vx_ext_uiFullscreen(void) {
    @autoreleasepool { if (!host.snapshot) [host.window toggleFullScreen:nil]; }
}
void vx_ext_uiQuit(void) { @autoreleasepool { [host.window close]; host.closed = YES; } }
void vx_ext_uiBegin(void) {
    host.rendering = YES;
    [host.seen removeAllObjects];
    host.stackOrder = [NSMutableDictionary new];
}

vx_result vx_ext_uiMount(const char *kind, const char *key, const char *parent, const char *label,
                         const char *value, uint64_t x, uint64_t y, uint64_t w, uint64_t h,
                         uint64_t content, const char *tint, const char *fill, const char *shortcut,
                         const char *tip, const char *disabled) {
    @autoreleasepool {
        NSString *name = @(key), *role = @(kind);
        NSView *owner = *parent ? host.views[@(parent)] : host.window.contentView;
        if ([owner isKindOfClass:NSScrollView.class]) owner = [(NSScrollView *)owner documentView];
        NSView *view = host.views[name];
        if (![host.kinds[name] isEqual:role]) {
            [view removeFromSuperview];
            view = [host make:role];
            if (!view) return vx_error([@"unknown desktop role: " stringByAppendingString:role].UTF8String);
            view.identifier = name;
            [view setAccessibilityIdentifier:name];
            host.views[name] = view;
            host.kinds[name] = role;
        }
        [host.seen addObject:name];
        if ([role isEqual:@"stack"]) host.stackOrder[name] = [NSMutableArray new];
        [host.stackOrder[@(parent)] addObject:view];
        if (view.superview != owner) [owner addSubview:view];
        view.hidden = w == 0 || h == 0;
        view.frame = NSMakeRect(x,y,w,h);
        view.toolTip = *tip ? @(tip) : nil;
        if ([role isEqual:@"scroll"]) {
            NSScrollView *scroll = (NSScrollView *)view;
            NSClipView *clip = scroll.contentView;
            BOOL virtualList = [@(value) isEqual:@"virtual"];
            if ((clip.identifier != nil) != virtualList) {
                if (virtualList) clip.postsBoundsChangedNotifications = YES;
                clip.identifier = virtualList ? name : nil;
                NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
                [center removeObserver:host name:NSViewBoundsDidChangeNotification object:clip];
                if (virtualList) [center addObserver:host selector:@selector(scrolled:)
                                              name:NSViewBoundsDidChangeNotification object:clip];
            }
            [scroll.documentView setFrameSize:NSMakeSize(scroll.contentSize.width, MAX(h,content))];
        }
        NSString *error = [host configure:view kind:role label:@(label) value:@(value)
                                     tint:@(tint) fill:@(fill) shortcut:@(shortcut) enabled:!*disabled];
        if (error) return vx_error([NSString stringWithFormat:@"%@ at %@", error, name].UTF8String);
        return vx_ok("",0);
    }
}

static void present(void) {
    for (NSString *key in host.views.allKeys) {
        if ([host.seen containsObject:key]) continue;
        [host.views[key] removeFromSuperview];
        [host.views removeObjectForKey:key];
        [host.kinds removeObjectForKey:key];
    }
    for (NSString *key in host.stackOrder) {
        NSView *stack = host.views[key];
        if (![stack.subviews isEqual:host.stackOrder[key]]) stack.subviews = host.stackOrder[key];
    }
    if (!host.started && !host.snapshot) {
        [host.window makeKeyAndOrderFront:nil];
        [NSApp activateIgnoringOtherApps:YES];
    }
    if (host.focus) {
        NSView *target = host.views[host.focus];
        if ([target isKindOfClass:NSScrollView.class]) target = [(NSScrollView *)target documentView];
        if (target) [host.window makeFirstResponder:target];
        host.focus = nil;
    }
    [host.window recalculateKeyViewLoop];
    [host.window.contentView layoutSubtreeIfNeeded];
    [host.window displayIfNeeded];
    host.started = YES;
    host.rendering = NO;
}

vx_count vx_ext_uiWait(void) {
    @autoreleasepool {
        present();
        if (host.snapshot) {
            NSString *error = [host stepSnapshot];
            if (error) return (vx_count){0, vx_error(error.UTF8String).error};
        }
        while (!host.closed && !host.events.count) {
            @autoreleasepool {
                NSEvent *event = [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:NSDate.distantFuture
                                                       inMode:NSDefaultRunLoopMode dequeue:YES];
                if (event) [NSApp sendEvent:event];
                [NSApp updateWindows];
            }
        }
        if (host.closed) host.current = @[@(VUIClose), @"", @""];
        else {
            host.current = host.events.firstObject;
            [host.events removeObjectAtIndex:0];
        }
        return (vx_count){[host.current[0] unsignedIntegerValue], vx_ok("",0).error};
    }
}
vx_result vx_ext_uiKey(void) { @autoreleasepool { return result(host.current[1]); } }
vx_result vx_ext_uiValue(void) { @autoreleasepool { return result(host.current[2]); } }

uint64_t vx_ext_uiClock(void) {
    @autoreleasepool { return (uint64_t)(NSProcessInfo.processInfo.systemUptime * 1000); }
}
uint64_t vx_ext_uiReduced(void) {
    @autoreleasepool { return host.snapshot != nil || NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion; }
}
