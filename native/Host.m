#import "Host.h"
#import <malloc/malloc.h>

VUIHost *host;
NSMutableDictionary<NSString *, VUIHost *> *windows;
void VUIWakePump(void) {
    [NSApp postEvent:[NSEvent otherEventWithType:NSEventTypeApplicationDefined location:NSZeroPoint
       modifierFlags:0 timestamp:0 windowNumber:0 context:nil subtype:0 data1:0 data2:0] atStart:NO];
}

vx_result VUIString(NSString *value) {
    return vx_ok(value.UTF8String, [value lengthOfBytesUsingEncoding:NSUTF8StringEncoding]);
}

@implementation VUIHost
- (void)send:(VUIAction)action key:(NSString *)key value:(NSString *)value {
    if (self.rendering || self.closed) return;
    if ((action == VUIHover || action == VUIDrag) && [self.events.lastObject.firstObject integerValue] == action &&
        [self.events.lastObject[1] isEqual:key]) [self.events removeLastObject];
    if (action == VUIScroll && [self.events.lastObject.firstObject integerValue] == VUIScroll &&
        [self.events.lastObject[1] isEqual:key]) [self.events removeLastObject];
    if (action == VUIResize && [self.events.lastObject.firstObject integerValue] == VUIResize) return;
    NSView *source = self.views[key];
    BOOL bound = action == VUIDrop || action <= VUISubmit || (action >= VUIScroll && action <= VUIWheel);
    if (source && bound && ![self allowed:source]) return;
    [self.events addObject:@[@(action), key, value, (bound && source) ? source : NSNull.null, @(clock_gettime_nsec_np(CLOCK_UPTIME_RAW))]];
}
- (void)scrolled:(NSNotification *)note {
    NSClipView *clip = note.object;
    NSString *key = clip.enclosingScrollView.identifier;
    if (!key || ![self.seen containsObject:key]) return;
    [self send:VUIScroll key:key value:@((NSInteger)MAX(0,clip.bounds.origin.y)).stringValue];
}
- (void)windowDidResize:(NSNotification *)note {
    if ((self.window.inLiveResize || self.testLive) && VUIReflow(self)) return;
    [self send:VUIResize key:@"" value:@""];
}
- (BOOL)windowShouldClose:(NSWindow *)window {
    if (!self.confirmClose && self.quitPolicy != 2) return YES;
    [self send:VUIRequestClose key:@"" value:@""];
    return NO;
}
- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)sender {
    // AppKit sends Quit directly to the application, bypassing windowShouldClose:.
    for (VUIHost *item in windows.allValues) {
        if (item.confirmClose && !item.closed) {
            [item send:VUIRequestClose key:@"" value:@"application"];
            return NSTerminateCancel;
        }
    }
    return NSTerminateNow;
}
- (void)windowDidResignKey:(NSNotification *)note { [self cancelPointer]; }
- (void)windowWillClose:(NSNotification *)note {
    self.closed = YES;
    [self stopSources];
    if (self.quitPolicy == 1 && [self.name isEqual:@"main"])
        for (VUIHost *sibling in windows.allValues) if (sibling != self && !sibling.closed) [sibling.window close];
}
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

vx_result vx_ext_uiCreate(const char *name, const char *title, uint64_t w, uint64_t h, uint64_t mode) {
    @autoreleasepool {
        NSArray *arguments = NSProcessInfo.processInfo.arguments;
        if (arguments.count > 1 && [arguments[1] isEqual:@"--vela-ui-work"])
            return vx_error("workers cannot open windows");
        if (!*name || windows[@(name)]) return vx_error("missing or duplicate window key");
        BOOL first = windows == nil;
        if (!w || !h || w > 16384 || h > 16384) return vx_error("window size must be 1..16384 points");
        [NSApplication sharedApplication];
        host = [VUIHost new];
        if (!windows) windows = [NSMutableDictionary new];
        host.name = @(name);
        host.styles = [NSMutableDictionary new];
        host.patches = [NSMutableDictionary new];
        host.bindings = [NSMutableDictionary new];
        host.terminals = [NSMutableDictionary new];
        host.sources = [NSMutableDictionary new];
        host.views = [NSMutableDictionary new];
        host.kinds = [NSMutableDictionary new];
        host.events = [NSMutableArray new];
        host.seen = [NSMutableSet new];
        host.timers = [NSMutableDictionary new];
        host.jobs = [NSMutableDictionary new];
        host.deadlines = [NSMutableDictionary new];
        host.timeline = [NSMutableArray new];
        host.composition = [NSMutableDictionary new];
        host.metrics = [NSMutableDictionary new];
        host.resources = [NSMutableDictionary new];
        host.symbols = [NSMutableDictionary new];
        NSString *error = [host prepareSnapshot];
        if (error) return vx_error(error.UTF8String);
        if (first) [NSApp setActivationPolicy:host.snapshot ? NSApplicationActivationPolicyProhibited : NSApplicationActivationPolicyRegular];
        NSWindowStyleMask style = NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                                  NSWindowStyleMaskResizable | NSWindowStyleMaskMiniaturizable;
        if (mode) style |= NSWindowStyleMaskUtilityWindow;
        if (mode == 2) style |= NSWindowStyleMaskNonactivatingPanel | NSWindowStyleMaskHUDWindow;
        NSWindow *window = [[(mode ? NSPanel.class : NSWindow.class) alloc] initWithContentRect:NSMakeRect(0,0,w,h)
                                                      styleMask:style backing:NSBackingStoreBuffered defer:NO];
        if (!window) return vx_error("could not create window");
        window.releasedWhenClosed = NO;
        window.title = @(title);
        window.contentView = [[VUIGroup alloc] initWithFrame:NSMakeRect(0,0,w,h)];
        window.contentMinSize = NSMakeSize(w, h);
        window.contentView.wantsLayer = YES;
        window.delegate = host;
        window.acceptsMouseMovedEvents = YES;
        host.window = window;
        windows[host.name] = host;
        if (mode) window.level = NSFloatingWindowLevel;
        if (!host.snapshot) {
            if (first) installMenu(window.title);
            [window center];
            if (!first) [window setFrameOrigin:NSMakePoint(window.frame.origin.x+180,window.frame.origin.y+60)];
        }
        if (first) {
            NSApp.delegate = host;
            [NSApp finishLaunching];
        }
        return vx_ok("", 0);
    }
}

vx_result vx_ext_uiOpen(const char *title, uint64_t w, uint64_t h) {
    return vx_ext_uiCreate("main", title, w, h, 0);
}
uint64_t vx_ext_uiWidth(void) { return host.window.contentView.bounds.size.width; }
uint64_t vx_ext_uiHeight(void) { return host.window.contentView.bounds.size.height; }
void vx_ext_uiTheme(uint64_t theme) {
    @autoreleasepool {
        NSAppearance *appearance = nil;
        if (theme) appearance = [NSAppearance appearanceNamed:theme == 1 ? NSAppearanceNameAqua : NSAppearanceNameDarkAqua];
        if (host.window.appearance != appearance) {
            host.window.appearance = appearance;
            [host.patches removeAllObjects];
        }
    }
}
void vx_ext_uiFocus(const char *key) { @autoreleasepool { host.focus = @(key); } }
void vx_ext_uiAfter(const char *key, uint64_t milliseconds) {
    @autoreleasepool {
        NSString *name = @(key);
        [host.timers[name] invalidate];
        if (host.snapshot) { host.deadlines[name] = @(host.testClock + milliseconds); return; }
        __weak VUIHost *owner = host;
        host.timers[name] = [NSTimer scheduledTimerWithTimeInterval:milliseconds / 1000.0 repeats:NO block:^(NSTimer *timer) {
            [owner.timers removeObjectForKey:name];
            [owner send:VUITimer key:name value:@""];
            VUIWakePump();
        }];
    }
}
void vx_ext_uiFullscreen(void) {
    @autoreleasepool { if (!host.snapshot) [host.window toggleFullScreen:nil]; }
}
void vx_ext_uiQuit(void) { @autoreleasepool { [host.window close]; host.closed = YES; } }
void vx_ext_uiLayoutStart(void) {
    host.layoutStart = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
}

void vx_ext_uiBegin(uint64_t reuse) {
    uint64_t now = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
    host.layoutMicros = host.layoutStart ? (now - host.layoutStart) / 1000 : 0;
    host.layoutStart = 0;
    host.reusedLayout = reuse != 0;
    host.rendering = YES;
    host.sharedFrames = [NSMutableDictionary new];
    for (NSString *key in host.views) {
        NSString *tag = host.styles[key][@"shared"];
        NSView *source = host.views[key];
        if (tag.length && source.window && !source.hidden)
            host.sharedFrames[tag] = [NSValue valueWithRect:[source convertRect:source.bounds toView:nil]];
    }
    host.frameStart = now;
    host.frameUpdates = 0;
    host.changedRoles = 0;
    host.createdViews = 0;
    [host.seen removeAllObjects];
    host.stackOrder = [NSMutableDictionary new];
}

vx_result vx_ext_uiMount(const char *kind, const char *key, const char *parent, const char *label,
                         const char *value, uint64_t x, uint64_t y, uint64_t w, uint64_t h,
                         uint64_t content, const char *tint, const char *fill, const char *shortcut,
                         const char *tip, const char *disabled, const char *options) {
    @autoreleasepool {
        NSString *name = @(key), *role = @(kind);
        NSView *owner = *parent ? host.views[@(parent)] : host.window.contentView;
        if ([owner isKindOfClass:NSScrollView.class]) owner = [(NSScrollView *)owner documentView];
        NSView *view = host.views[name];
        BOOL created = ![host.kinds[name] isEqual:role];
        if (created) {
            host.createdViews++;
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
        NSRect prior = [view convertRect:view.bounds toView:owner];
        if (view.superview != owner) [owner addSubview:view];
        BOOL hidden = w == 0 || h == 0;
        if (view.hidden != hidden) view.hidden = hidden;
        NSRect frame = NSMakeRect(x,y,w,h);
        if (!NSEqualRects(view.frame, frame)) view.frame = frame;
        if (*tip ? ![view.toolTip isEqual:@(tip)] : view.toolTip != nil)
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
        host.mounts++;
        NSArray *patch = @[role,@(label),@(value),@(tint),@(fill),@(shortcut),@(tip),@(disabled),@(options),@(w),@(h)];
        BOOL animate = host.started && !host.snapshot && !NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
        NSDictionary *s = host.styles[name];
        if (!created && [host.patches[name] isEqual:patch] &&
            (![view isKindOfClass:NSControl.class] || [@[@"type",@"title",@"label",@"caption",@"icon",@"image",@"shader"] containsObject:role]) &&
            ![role isEqual:@"editor"] && (![view isKindOfClass:NSControl.class] || [(NSControl *)view isEnabled])) {
            if (animate) VUIAnimate(view,prior,NO,s);
            return vx_ok("",0);
        }
        host.updates++;
        host.frameUpdates++;
        host.patches[name] = patch;
        if (!host.cache || host.cache.count > 2048) host.cache = [NSMutableDictionary new];
        NSString *styleKey = @(options);
        s = host.cache[styleKey];
        if (!s) { s = VUIOptions(styleKey); host.cache[styleKey] = s; }
        NSDictionary *old = host.styles[name];
        if (created || ![(old[@"role"] ?: @"") isEqual:(s[@"role"] ?: @"")] ||
            ![(old[@"label"] ?: @"") isEqual:(s[@"label"] ?: @"")] ||
            ![(old[@"selected"] ?: @"") isEqual:(s[@"selected"] ?: @"")] ||
            ![(old[@"expanded"] ?: @"") isEqual:(s[@"expanded"] ?: @"")]) host.changedRoles++;
        host.styles[name] = s;
        if ([view isKindOfClass:VUIGroup.class]) {
            VUIGroup *group = (VUIGroup *)view;
            BOOL accepts = [s[@"fileDrop"] boolValue] && !*disabled;
            if (accepts != group.fileDrop) {
                group.fileDrop = accepts;
                group.incomingPaths = nil;
                if (accepts) [group registerForDraggedTypes:@[NSPasteboardTypeFileURL]];
                else [group unregisterDraggedTypes];
            }
        }
        NSString *error = [host configure:view kind:role label:@(label) value:@(value)
                                     tint:@(tint) fill:@(fill) shortcut:@(shortcut) enabled:!*disabled];
        if (!error) error = VUIStyle(view, s, animate);
        if (!error && [role isEqual:@"slider"]) [(NSSlider *)view setDoubleValue:[@(value) doubleValue]];
        NSValue *origin = s[@"shared"] ? host.sharedFrames[s[@"shared"]] : nil;
        if (created && origin) prior = [owner convertRect:origin.rectValue fromView:nil];
        if (animate) VUIAnimate(view,prior,created && !origin,s);
        if (error) return vx_error([NSString stringWithFormat:@"%@ at %@", error, name].UTF8String);
        return vx_ok("",0);
    }
}

void vx_ext_uiPresent(void) {
  @autoreleasepool {
    host.frames++;
    for (NSString *key in host.views.allKeys) {
        if ([host.seen containsObject:key]) continue;
        if (host.capture == host.views[key]) [host cancelPointer];
        [host.composition removeObjectForKey:key];
        VUIRemove(host.views[key], host.snapshot ? nil : host.styles[key]);
        [host.styles removeObjectForKey:key];
        [host.patches removeObjectForKey:key];
        [host.views removeObjectForKey:key];
        [host.kinds removeObjectForKey:key];
    }
    for (NSString *key in host.stackOrder) {
        NSView *stack = host.views[key];
        if (![stack.subviews isEqual:host.stackOrder[key]]) stack.subviews = host.stackOrder[key];
    }
    NSString *modal = nil;
    for (NSString *key in host.styles) if (host.styles[key][@"modal"]) {
        if (!modal || [host.views[key] isDescendantOf:host.views[modal]]) modal = key;
    }
    [host resolveModal:modal];
    if (!host.started && !host.snapshot) {
        [host.window makeKeyAndOrderFront:nil];
        [NSApp activateIgnoringOtherApps:YES];
    }
    if (host.focus) {
        NSView *target = host.views[host.focus];
        if ([target isKindOfClass:NSScrollView.class]) target = [(NSScrollView *)target documentView];
        if (target && [host allowed:target]) [host.window makeFirstResponder:target];
        host.focus = nil;
    }
    [host.window recalculateKeyViewLoop];
    [host.window.contentView layoutSubtreeIfNeeded];
    [host.window displayIfNeeded];
    uint64_t mounted = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
    uint64_t micros = (mounted - host.frameStart) / 1000;
    NSInteger reason = host.current ? [host.current[0] integerValue] : -1;
    NSString *phase = !host.started || host.createdViews ? @"rebuild" :
                      reason == VUIResize ? @"relayout" : host.frameUpdates ? @"paint" : @"idle";
    NSMutableDictionary *sample = [@{@"frame":@(host.frames), @"phase":phase, @"mountMicros":@(micros),
        @"layoutMicros":@(host.layoutMicros), @"reusedLayout":@(host.reusedLayout),
        @"frameMicros":@(micros + host.layoutMicros),
        @"created":@(host.createdViews), @"views":@(host.views.count), @"updated":@(host.frameUpdates),
        @"styleCount":@(host.cache.count), @"semanticUpdates":@(host.changedRoles),
        @"focus":host.focused, @"action":@(reason), @"key":host.current[1] ?: @"",
        @"hover":host.hovered.identifier ?: @"", @"pressed":host.capture.identifier ?: @""} mutableCopy];
    if (host.current.count > 4)
        sample[@"eventToMountMicros"] = @((mounted - [host.current[4] unsignedLongLongValue]) / 1000);
    sample[@"coalescedTicks"] = @(host.coalescedTicks);
    host.coalescedTicks = 0;
    if (host.trace) {
        // Sample before encoding the trace itself. These are live process
        // allocations in the default zone, not the sum of all malloc calls.
        malloc_statistics_t memory = {0};
        malloc_zone_statistics(malloc_default_zone(),&memory);
        sample[@"liveBytes"] = @(memory.size_in_use);
        sample[@"liveBlocks"] = @(memory.blocks_in_use);
        NSDictionary *current = host.semanticMap;
        NSMutableDictionary *delta = [NSMutableDictionary new];
        for (NSString *key in current)
            if (![current[key] isEqual:host.priorSemantics[key]]) delta[key] = current[key];
        for (NSString *key in host.priorSemantics)
            if (!current[key]) delta[key] = NSNull.null;
        host.priorSemantics = current;
        sample[@"semanticUpdates"] = @(delta.count);
        sample[@"semanticBytes"] = @(delta.count ? [NSJSONSerialization dataWithJSONObject:delta options:0 error:nil].length : 0);
        NSMutableDictionary *scrolls = [NSMutableDictionary new];
        for (NSString *key in host.views) {
            NSView *view = host.views[key];
            if ([view isKindOfClass:NSScrollView.class]) scrolls[key] = @(((NSScrollView *)view).contentView.bounds.origin.y);
        }
        sample[@"scrolls"] = scrolls;
        sample[@"clock"] = @(host.testClock);
        sample[@"composition"] = host.composition.allKeys;
    }
    [host.timeline addObject:sample];
    if (!host.trace && host.timeline.count > 120) [host.timeline removeObjectAtIndex:0];
    host.started = YES;
    host.rendering = NO;
  }
}

vx_count vx_ext_uiWait(void) {
    @autoreleasepool {
        host.current = nil;
        for (VUIHost *item in windows.allValues) item.current = nil;
        if (host.snapshot && !host.events.count && !host.jobs.count) {
            NSString *error = [host stepSnapshot];
            if (error) return (vx_count){0, vx_error(error.UTF8String).error};
        }
        while (YES) {
            for (VUIHost *candidate in windows.allValues) {
                if (candidate.closed) {
                    host = candidate;
                    host.current = @[@(VUIClose), @"", @""];
                    [host stopSources];
                    [windows removeObjectForKey:host.name];
                    break;
                }
                while (candidate.events.count) {
                    NSArray *event = candidate.events.firstObject;
                    [candidate.events removeObjectAtIndex:0];
                    if (event[3] != NSNull.null && (candidate.views[event[1]] != event[3] || ![candidate allowed:event[3]])) continue;
                    if ([event[0] integerValue] == VUIDrop && ![(VUIGroup *)event[3] canReceiveFiles]) continue;
                    host = candidate;
                    host.current = event;
                    break;
                }
                if (candidate.current) break;
            }
            if (host.current) break;
            @autoreleasepool {
                NSEvent *event = [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:NSDate.distantFuture
                                                       inMode:NSDefaultRunLoopMode dequeue:YES];
                VUIHost *target = (VUIHost *)event.window.delegate;
                if (event && (![target isKindOfClass:VUIHost.class] || ![target route:event])) [NSApp sendEvent:event];
                [NSApp updateWindows];
                for (VUIHost *item in windows.allValues) if (item.watchFocus) {
                    NSString *key = item.focused;
                    if (![key isEqual:item.lastFocus]) {
                        item.lastFocus = key;
                        [item send:VUIFocus key:key value:@""];
                    }
                }
            }
        }
        return (vx_count){[host.current[0] unsignedIntegerValue], vx_ok("",0).error};
    }
}
vx_result vx_ext_uiKey(void) { @autoreleasepool { return VUIString(host.current[1]); } }
vx_result vx_ext_uiValue(void) { @autoreleasepool { return VUIString(host.current[2]); } }

uint64_t vx_ext_uiClock(void) {
    @autoreleasepool { return (uint64_t)(NSProcessInfo.processInfo.systemUptime * 1000); }
}
uint64_t vx_ext_uiReduced(void) {
    @autoreleasepool { return host.snapshot != nil || NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion; }
}

#ifndef VELA_PACKAGE_UI
// The legacy adapter already executes synchronously on the UI thread.
vx_result vx_ext_uiStage(const char *kind, const char *key, const char *parent, const char *label,
                         const char *value, uint64_t x, uint64_t y, uint64_t w, uint64_t h,
                         uint64_t content, const char *tint, const char *fill, const char *shortcut,
                         const char *tip, const char *disabled, const char *options) {
    return vx_ext_uiMount(kind,key,parent,label,value,x,y,w,h,content,tint,fill,shortcut,tip,disabled,options);
}
vx_result vx_ext_uiCommit(void) { vx_ext_uiPresent(); return vx_ok("",0); }
uint64_t vx_ext_uiNanoseconds(void) { return clock_gettime_nsec_np(CLOCK_UPTIME_RAW); }
uint64_t vx_ext_uiThreadNanoseconds(void) { return clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID); }
#endif
