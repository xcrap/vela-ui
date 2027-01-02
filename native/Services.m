#import "Host.h"
#import <QuartzCore/QuartzCore.h>
#import <fcntl.h>

static vx_result json(id object) {
    NSData *data = [NSJSONSerialization dataWithJSONObject:object options:NSJSONWritingSortedKeys error:nil];
    return data ? vx_ok(data.bytes,data.length) : vx_error("cannot encode host state");
}

@implementation VUIHost (Frames)
- (void)tick:(id)link {
    if (self.closed || !self.frameKey) return;
    if ([self.events.lastObject.firstObject integerValue] == VUIFrame) {
        self.coalescedTicks++;
        return;
    }
    [self send:VUIFrame key:self.frameKey value:@((uint64_t)(NSProcessInfo.processInfo.systemUptime*1000)).stringValue];
    VUIWakePump();
}
@end

static void cancel(NSString *key) {
    [host.timers[key] invalidate];
    [host.timers removeObjectForKey:key];
    if (host.sources[key]) {
        dispatch_source_cancel(host.sources[key]);
        [host.sources removeObjectForKey:key];
    }
    [host.deadlines removeObjectForKey:key];
    if ([host.frameKey isEqual:key]) {
        [host.displayLink invalidate];
        host.displayLink = nil;
        host.frameKey = nil;
    }
    NSIndexSet *pending = [host.events indexesOfObjectsPassingTest:^BOOL(NSArray *event, NSUInteger i, BOOL *stop) {
        NSInteger kind = [event[0] integerValue];
        return (kind == VUITimer || kind == VUIFrame || kind == VUIWake) && [event[1] isEqual:key];
    }];
    [host.events removeObjectsAtIndexes:pending];
}

// Only re-enter this application's explicit worker. Each task has
// a private address space. All notifications and lifecycle changes run on main.
static vx_result startJob(NSString *key, NSString *value) {
    BOOL text = [value hasPrefix:@"t"];
    BOOL valid = text ? value.length <= 8193 && value.length%2 &&
        [value rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdef"].invertedSet
            options:0 range:NSMakeRange(1,value.length-1)].location == NSNotFound :
        value.length <= 19 && [value isEqual:@(value.longLongValue).stringValue] && value.longLongValue >= 0;
    if (!host || ![key hasPrefix:@"ui.task."] || host.jobs[key] || host.jobs.count >= 8 ||
        !valid)
        return vx_error("invalid task or worker limit reached");
    NSTask *task = [NSTask new];
    task.executableURL = NSBundle.mainBundle.executableURL;
    if (!task.executableURL) return vx_error("missing application executable");
    task.arguments = @[@"--vela-ui-work", value];
    task.standardInput = NSFileHandle.fileHandleWithNullDevice;
    NSPipe *output = [NSPipe pipe];
    task.standardOutput = output;
    if (![task launchAndReturnError:nil]) return vx_error("could not launch worker");
    host.jobs[key] = task;
    __weak VUIHost *owner = host;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        @autoreleasepool {
            NSFileHandle *pipe = output.fileHandleForReading;
            // Keep the child from blocking if it accidentally prints a log.
            NSMutableData *data = [NSMutableData new];
            for (;;) {
                NSData *part = [pipe readDataOfLength:1024];
                if (!part.length) break;
                if (data.length + part.length > (text ? 8194 : 32)) {
                    if (task.running) [task terminate];
                    data = nil;
                    break;
                }
                [data appendData:part];
            }
            [pipe closeFile];
            [task waitUntilExit];
            NSString *reply = data && !task.terminationStatus ?
                [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
            reply = [reply stringByTrimmingCharactersInSet:NSCharacterSet.newlineCharacterSet];
            dispatch_async(dispatch_get_main_queue(), ^{
                VUIHost *target = owner;
                if (target.jobs[key] != task) return;
                [target.jobs removeObjectForKey:key];
                [target send:VUIWake key:key value:reply ?: @"failed"];
                VUIWakePump();
            });
        }
    });
    return vx_ok("", 0);
}

static vx_result effect(NSString *op, NSString *key, NSString *value) {
    NSWindow *window = host.window;
    NSView *view = host.views[key];
    VUIHost *owner = host;
    if ([op isEqual:@"task.start"]) return startJob(key, value);
    if ([op isEqual:@"task.cancel"]) {
        NSTask *task = host.jobs[key];
        [host.jobs removeObjectForKey:key];
        if (task.running) [task terminate];
        cancel(key);
        return vx_ok("",0);
    }
    if ([op hasPrefix:@"shader."] || [op hasPrefix:@"resource."] || [op isEqual:@"symbols"])
        return VUIResource(op,key,value);
    if ([op isEqual:@"displays"]) {
        NSMutableArray *screens = [NSMutableArray new];
        for (NSScreen *screen in NSScreen.screens) {
            NSRect r = screen.visibleFrame;
            [screens addObject:@{@"name":screen.localizedName,@"scale":@(screen.backingScaleFactor),
                @"current":@(window.screen == screen),@"bounds":@[@(r.origin.x),@(r.origin.y),@(r.size.width),@(r.size.height)]}];
        }
        return json(screens);
    }
    if ([op isEqual:@"focusVisible"]) return VUIString(host.keyboardFocus ? @"1" : @"0");
    if ([op isEqual:@"input.state"]) {
        if (!view) return vx_error("unknown input target");
        NSView *hit = [window.contentView hitTest:[window mouseLocationOutsideOfEventStream]];
        return json(@{@"hover":@(hit == view),@"inside":@([hit isDescendantOf:view]),
                      @"pressed":@(host.capture == view),@"focused":@([host.focused isEqual:key]),
                      @"buttons":@(NSEvent.pressedMouseButtons),@"modifiers":@(host.modifiers)});
    }
    if ([op isEqual:@"timeline"]) return json(host.timeline ?: @[]);
    if ([op isEqual:@"axFocus"]) {
        if (!view || ![host allowed:view]) return vx_error("unknown accessibility target");
        [view setAccessibilityFocused:YES];
        if (!host.snapshot) NSAccessibilityPostNotification(view, NSAccessibilityFocusedUIElementChangedNotification);
        return vx_ok("",0);
    }
    if ([op isEqual:@"menu.tree"] || [op isEqual:@"quit.policy"]) return VUIExtras(op,key,value);
    if ([op isEqual:@"current"]) return VUIString(host.name);
    if ([op isEqual:@"select"]) {
        if (!windows[key]) return vx_error("unknown window");
        host = windows[key];
    } else if ([op isEqual:@"capabilities"]) {
        return VUIString(@"appkit windows panels clipboard menu editor files popover accessibility capture displaylink hotkey terminal tasks text.metrics text.shape images triangles shader.reload");
    } else if ([op isEqual:@"inspect"]) return json(host.inspect);
    else if ([op isEqual:@"diagnostics"]) {
        return json(@{@"frames":@(host.frames), @"mounted":@(host.mounts), @"updated":@(host.updates),
                      @"views":@(host.views.count),@"timers":@(host.timers.count),@"queued":@(host.events.count)});
    } else if ([op isEqual:@"capture"]) {
        NSString *error = [host captureAt:key];
        if (error) return vx_error(error.UTF8String);
    } else if ([op isEqual:@"bind"]) {
        if (value.length) host.bindings[key] = value;
        else [host.bindings removeObjectForKey:key];
    } else if ([op isEqual:@"display"]) {
        NSScreen *screen = window.screen ?: NSScreen.mainScreen;
        NSRect area = screen.visibleFrame;
        return json(@{@"width":@(area.size.width),@"height":@(area.size.height),@"scale":@(screen.backingScaleFactor),
                      @"hz":@(screen.maximumFramesPerSecond),@"titlebar":@(window.frame.size.height-window.contentLayoutRect.size.height)});
    } else if ([op isEqual:@"minimum"]) {
        if (key.integerValue < 1 || value.integerValue < 1 || key.integerValue > 16384 || value.integerValue > 16384)
            return vx_error("invalid window minimum");
        window.contentMinSize = NSMakeSize(key.integerValue,value.integerValue);
    } else if ([op isEqual:@"title"]) window.title = value;
    else if ([op isEqual:@"closing"]) host.confirmClose = value.boolValue;
    else if ([op isEqual:@"focus"]) return VUIString(host.focused);
    else if ([op isEqual:@"focusEvents"]) host.watchFocus = value.boolValue;
    else if ([op isEqual:@"scroll"]) {
        if (![view isKindOfClass:NSScrollView.class]) return vx_error("unknown scroll view");
        NSScrollView *scroll = (NSScrollView *)view;
        [scroll.documentView scrollPoint:NSMakePoint(0,MAX(0,value.doubleValue))];
        [scroll reflectScrolledClipView:scroll.contentView];
    } else if ([op hasPrefix:@"text."] || [op isEqual:@"measure"]) {
        return VUITextOperation(op,key,value);
    } else if ([@[@"selection",@"selectText",@"undo",@"redo"] containsObject:op]) {
        NSTextView *text = nil;
        if ([host.kinds[key] isEqual:@"editor"]) text = [(NSScrollView *)view documentView];
        else if ([view isKindOfClass:NSTextField.class]) text = (NSTextView *)[(NSTextField *)view currentEditor];
        if (!text || ![host allowed:view]) return vx_error("editor unavailable");
        if ([op isEqual:@"selection"]) return VUIString(NSStringFromRange(text.selectedRange));
        if ([op isEqual:@"undo"]) [text.undoManager undo];
        else if ([op isEqual:@"redo"]) [text.undoManager redo];
        else {
            NSArray *parts = [value componentsSeparatedByString:@" "];
            if (parts.count != 2) return vx_error("expected selection start and length");
            NSUInteger at = [parts[0] integerValue], n = [parts[1] integerValue];
            if (at > text.string.length || n > text.string.length-at) return vx_error("invalid UTF-16 range");
            text.selectedRange = NSMakeRange(at,n);
            [text scrollRangeToVisible:text.selectedRange];
        }
    } else if ([op isEqual:@"load"] || [op isEqual:@"save"]) {
        NSString *pref = [@"vela.ui." stringByAppendingString:key];
        if (host.snapshot) {
            if (!host.preferences) host.preferences = [NSMutableDictionary new];
            if ([op isEqual:@"load"]) return VUIString(host.preferences[pref] ?: @"");
            host.preferences[pref] = value;
        } else {
            NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
            if ([op isEqual:@"load"]) return VUIString([defaults stringForKey:pref] ?: @"");
            [defaults setObject:value forKey:pref];
        }
    } else if ([op isEqual:@"send"]) [host send:VUIWake key:key value:value];
    else if ([op isEqual:@"cancel"]) cancel(key);
    else if ([op isEqual:@"watch"]) {
        int fd = value.intValue;
        if (fd < 0 || fcntl(fd,F_GETFD) < 0) return vx_error("invalid file descriptor");
        cancel(key);
        dispatch_source_t source = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ,fd,0,dispatch_get_main_queue());
        if (!source) return vx_error("could not watch descriptor");
        __weak VUIHost *weak = host;
        dispatch_source_set_event_handler(source, ^{
            VUIHost *current = weak;
            if (!current || current.sources[key] != source) return;
            dispatch_source_cancel(source);
            [current.sources removeObjectForKey:key];
            [current send:VUIWake key:key value:value];
            VUIWakePump();
        });
        host.sources[key] = source;
        dispatch_resume(source);
    } else if ([op isEqual:@"frame"]) {
        [host.displayLink invalidate];
        host.frameKey = key;
        NSInteger fps = MAX(1,MIN(240,value.integerValue));
        if (host.snapshot) return vx_ok("",0);
        if (@available(macOS 14.0,*)) {
            CADisplayLink *link = [window displayLinkWithTarget:host selector:@selector(tick:)];
            link.preferredFrameRateRange = CAFrameRateRangeMake(1,fps,fps);
            [link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
            host.displayLink = link;
        } else host.displayLink = [NSTimer scheduledTimerWithTimeInterval:1.0/fps target:host selector:@selector(tick:) userInfo:nil repeats:YES];
    } else if ([@[@"terminal.feed",@"terminal.links",@"terminal.close",@"terminal.screen",
                  @"terminal.images",@"terminal.resize"] containsObject:op]) {
        return VUITerminalCommand(op, key, value);
    } else if (host.snapshot) {
        if ([@[@"announce",@"visible",@"menu",@"haptic",@"badge"] containsObject:op]) return vx_ok("",0);
        return vx_error("system service unavailable during snapshot");
    } else if ([op hasPrefix:@"terminal."]) return VUITerminalCommand(op, key, value);
    else if ([op isEqual:@"visible"]) {
        if (value.boolValue) [window makeKeyAndOrderFront:nil];
        else [window orderOut:nil];
    } else if ([op isEqual:@"announce"]) {
        NSAccessibilityPostNotificationWithUserInfo(window,NSAccessibilityAnnouncementRequestedNotification,
            @{NSAccessibilityAnnouncementKey:value,NSAccessibilityPriorityKey:@(NSAccessibilityPriorityHigh)});
    } else if ([op isEqual:@"menu"]) {
        NSArray *items = [value componentsSeparatedByString:@"\n"];
        NSMenu *menu = [[NSMenu alloc] initWithTitle:items[0]];
        for (NSUInteger i=1;i<items.count;i++) {
            NSMenuItem *item = [menu addItemWithTitle:items[i] action:@selector(menuItem:) keyEquivalent:@""];
            item.target = host;
            item.tag = i-1;
            item.representedObject = key;
        }
        [NSApp.mainMenu addItemWithTitle:items[0] action:nil keyEquivalent:@""].submenu = menu;
    } else if ([op isEqual:@"open"] || [op isEqual:@"saveAs"]) {
        NSSavePanel *panel = [op isEqual:@"open"] ? NSOpenPanel.openPanel : NSSavePanel.savePanel;
        if (value.length) panel.nameFieldStringValue = value;
        [panel beginSheetModalForWindow:window completionHandler:^(NSModalResponse response) {
            [owner send:VUIFile key:key value:response == NSModalResponseOK ? panel.URL.path ?: @"" : @""];
            VUIWakePump();
        }];
    } else if ([op isEqual:@"alert"]) {
        NSAlert *alert = [NSAlert new];
        alert.messageText = value;
        [alert addButtonWithTitle:@"OK"];
        [alert addButtonWithTitle:@"Cancel"];
        [alert beginSheetModalForWindow:window completionHandler:^(NSModalResponse response) {
            [owner send:VUISubmit key:key value:response == NSAlertFirstButtonReturn ? @"1" : @"0"];
            VUIWakePump();
        }];
    } else if ([op isEqual:@"popover"]) {
        if (!view) return vx_error("unknown popover anchor");
        [host.popover close];
        host.popover = [NSPopover new];
        host.popover.behavior = NSPopoverBehaviorTransient;
        NSViewController *vc = [NSViewController new];
        NSTextField *label = [NSTextField wrappingLabelWithString:value];
        label.preferredMaxLayoutWidth = 280;
        [label sizeToFit];
        vc.view = [[NSView alloc] initWithFrame:NSInsetRect(label.bounds,-16,-16)];
        [label setFrameOrigin:NSMakePoint(16,16)];
        [vc.view addSubview:label];
        host.popover.contentViewController = vc;
        [host.popover showRelativeToRect:view.bounds ofView:view preferredEdge:NSRectEdgeMaxY];
    } else if ([op isEqual:@"copy"]) {
        [NSPasteboard.generalPasteboard clearContents];
        if (![NSPasteboard.generalPasteboard setString:value forType:NSPasteboardTypeString]) return vx_error("clipboard write failed");
    } else if ([op isEqual:@"paste"]) return VUIString([NSPasteboard.generalPasteboard stringForType:NSPasteboardTypeString] ?: @"");
    else if ([op isEqual:@"url"]) {
        NSURL *url = [NSURL URLWithString:value];
        if (![@[@"https",@"http"] containsObject:url.scheme.lowercaseString] || !url.host.length ||
            ![NSWorkspace.sharedWorkspace openURL:url]) return vx_error("cannot open web URL");
    } else if ([op isEqual:@"reveal"]) [NSWorkspace.sharedWorkspace activateFileViewerSelectingURLs:@[[NSURL fileURLWithPath:value]]];
    else if ([op isEqual:@"badge"]) NSApp.dockTile.badgeLabel = value;
    else if ([op isEqual:@"haptic"]) [NSHapticFeedbackManager.defaultPerformer performFeedbackPattern:NSHapticFeedbackPatternAlignment performanceTime:NSHapticFeedbackPerformanceTimeNow];
    else return VUIExtras(op,key,value);
    return vx_ok("",0);
}

vx_result vx_ext_uiService(const char *op, const char *key, const char *value) {
    @autoreleasepool { return effect(@(op),@(key),@(value)); }
}
