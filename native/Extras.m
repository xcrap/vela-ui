#import "Host.h"

// Build off the menu bar, then swap the complete tree in one step.
static vx_result tree(NSString *key, NSString *value) {
    NSArray *rows = [value componentsSeparatedByString:@"\n"];
    NSMenu *root = [[NSMenu alloc] initWithTitle:rows.firstObject];
    root.autoenablesItems = NO;
    NSMutableArray<NSMenu *> *levels = [NSMutableArray arrayWithObject:root];
    for (NSUInteger i=1;i<rows.count;i++) {
        NSArray *a = [rows[i] componentsSeparatedByString:@"\t"];
        if (a.count != 5) return vx_error("invalid menu item");
        NSUInteger level = [a[0] integerValue];
        if (level > 32 || level > levels.count) return vx_error("skipped menu level");
        if (level == levels.count) {
            NSMenuItem *parent = levels.lastObject.itemArray.lastObject;
            if (!parent || parent.separatorItem) return vx_error("missing menu parent");
            NSMenu *submenu = [[NSMenu alloc] initWithTitle:parent.title];
            submenu.autoenablesItems = NO;
            parent.action = NULL;
            parent.submenu = submenu;
            [levels addObject:submenu];
        }
        while (levels.count > level+1) [levels removeLastObject];
        NSMenu *menu = levels.lastObject;
        if ([a[1] isEqual:@"-"]) { [menu addItem:NSMenuItem.separatorItem]; continue; }
        NSMenuItem *item = [menu addItemWithTitle:a[1] action:@selector(menuItem:) keyEquivalent:a[2]];
        item.target = host;
        item.representedObject = key;
        item.tag = i-1;
        item.state = [a[3] boolValue] ? NSControlStateValueOn : NSControlStateValueOff;
        item.enabled = [a[4] boolValue];
    }
    if (!host.snapshot) {
        NSString *identifier = [@"vela.menu." stringByAppendingString:key];
        NSMenuItem *top = nil;
        for (NSMenuItem *item in NSApp.mainMenu.itemArray) if ([item.identifier isEqual:identifier]) top = item;
        if (!top) top = [NSApp.mainMenu addItemWithTitle:root.title action:nil keyEquivalent:@""];
        top.identifier = identifier;
        top.title = root.title;
        top.submenu = root;
    }
    return vx_ok("",0);
}
static vx_result popup(NSView *view, NSString *value) {
    NSRange split = [value rangeOfString:@"\n"];
    if (!view || split.location == NSNotFound) return vx_error("expected popover anchor and options");
    NSArray *parts = [[value substringToIndex:split.location] componentsSeparatedByString:@" "];
    if (parts.count != 4) return vx_error("invalid popup settings");
    NSUInteger edge = [parts[0] integerValue], align = [parts[1] integerValue];
    if (edge>3 || align>2) return vx_error("invalid popup position");
    NSRectEdge edges[] = {NSRectEdgeMinX,NSRectEdgeMaxX,NSRectEdgeMinY,NSRectEdgeMaxY};
    if (!view.flipped && edge>=2) edge = 5-edge;
    NSRect anchor = view.bounds;
    if (edge < 2) {
        anchor.origin.y = MAX(0,anchor.size.height-1)*align/2;
        anchor.size.height = 1;
    } else {
        anchor.origin.x = MAX(0,anchor.size.width-1)*align/2;
        anchor.size.width = 1;
    }
    [host.popover close];
    NSPopover *popover = [NSPopover new];
    popover.behavior = [parts[3] boolValue] ? NSPopoverBehaviorTransient : NSPopoverBehaviorApplicationDefined;
    NSTextField *label = [NSTextField wrappingLabelWithString:[value substringFromIndex:NSMaxRange(split)]];
    label.preferredMaxLayoutWidth = MAX(60,MIN(1600,[parts[2] doubleValue]));
    [label sizeToFit];
    NSViewController *vc = [NSViewController new];
    vc.view = [[NSView alloc] initWithFrame:NSInsetRect(label.bounds,-16,-16)];
    [label setFrameOrigin:NSMakePoint(16,16)];
    [vc.view addSubview:label];
    popover.contentViewController = vc;
    host.popover = popover;
    [popover showRelativeToRect:anchor ofView:view preferredEdge:edges[edge]];
    return vx_ok("",0);
}

static vx_result clipboard(NSString *op, NSString *value) {
    NSPasteboard *board = NSPasteboard.generalPasteboard;
    if ([op isEqual:@"clipboard.paths"]) {
        NSMutableArray *paths = [NSMutableArray new];
        for (NSURL *url in [board readObjectsForClasses:@[NSURL.class] options:@{NSPasteboardURLReadingFileURLsOnlyKey:@YES}]) {
            if ([url.path containsString:@"\n"]) return vx_error("path contains newline");
            [paths addObject:url.path];
        }
        return VUIString([paths componentsJoinedByString:@"\n"]);
    }
    if ([op isEqual:@"clipboard.save"]) {
        NSImage *img = [[NSImage alloc] initWithPasteboard:board];
        NSBitmapImageRep *rep = img ? [NSBitmapImageRep imageRepWithData:img.TIFFRepresentation] : nil;
        NSData *png = [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
        return [png writeToFile:value options:NSDataWritingWithoutOverwriting error:nil] ? vx_ok("",0) : vx_error("cannot save clipboard PNG");
    }
    NSMutableArray *items = [NSMutableArray new];
    if ([op isEqual:@"clipboard.files"]) {
        for (NSString *path in [value componentsSeparatedByString:@"\n"]) {
            if (!path.isAbsolutePath || ![NSFileManager.defaultManager fileExistsAtPath:path]) return vx_error("missing clipboard file");
            [items addObject:[NSURL fileURLWithPath:path]];
        }
    } else if ([op isEqual:@"clipboard.image"]) {
        NSImage *img = [[NSImage alloc] initWithContentsOfFile:value];
        if (!img.valid) return vx_error("invalid clipboard picture");
        [items addObject:img];
    } else return vx_error("unknown clipboard operation");
    [board clearContents];
    return [board writeObjects:items] ? vx_ok("",0) : vx_error("clipboard write failed");
}

vx_result VUIExtras(NSString *op, NSString *key, NSString *value) {
    NSWindow *window = host.window;
    if ([op isEqual:@"menu.tree"]) return tree(key,value);
    if ([op isEqual:@"quit.policy"]) {
        if (value.integerValue > 2) return vx_error("unknown quit policy");
        host.quitPolicy = value.integerValue;
        return vx_ok("",0);
    }
    if (host.snapshot) return vx_error("service disabled while capturing");
    if ([op isEqual:@"popup"]) return popup(host.views[key],value);
    if ([op isEqual:@"popup.close"]) [host.popover close];
    else if ([op isEqual:@"tabs"]) {
        window.tabbingIdentifier = key;
        window.tabbingMode = value.integerValue == 1 ? NSWindowTabbingModePreferred :
                             value.integerValue == 2 ? NSWindowTabbingModeDisallowed : NSWindowTabbingModeAutomatic;
    } else if ([op isEqual:@"tab.join"]) {
        if (!windows[key] || host == windows[key]) return vx_error("unknown tab");
        [window addTabbedWindow:windows[key].window ordered:NSWindowAbove];
    } else if ([op isEqual:@"toolbar"]) {
        if (value.integerValue > 4) return vx_error("unknown toolbar style");
        window.toolbarStyle = value.integerValue;
        window.titleVisibility = key.boolValue ? NSWindowTitleVisible : NSWindowTitleHidden;
        if (!window.toolbar) window.toolbar = [[NSToolbar alloc] initWithIdentifier:@"vela.toolbar"];
    } else if ([op isEqual:@"privacy"]) {
        // AppKit policy request only. New macOS capture APIs may ignore it.
        window.sharingType = value.boolValue ? NSWindowSharingNone : NSWindowSharingReadOnly;
    } else if ([op isEqual:@"onDisplay"]) {
        if (value.integerValue < 0 || value.integerValue >= NSScreen.screens.count) return vx_error("unknown display");
        NSRect screen = NSScreen.screens[value.integerValue].visibleFrame;
        NSRect bounds = window.frame;
        [window setFrameOrigin:NSMakePoint(NSMidX(screen)-NSWidth(bounds)/2,NSMidY(screen)-NSHeight(bounds)/2)];
    } else if ([op hasPrefix:@"clipboard."]) return clipboard(op,value);
    else return VUIPlatform(op,key,value);
    return vx_ok("",0);
}
