#import "Host.h"
#import <QuartzCore/QuartzCore.h>

@implementation VUIHost (Interaction)
- (void)menuItem:(NSMenuItem *)item {
    [self send:[self.kinds[item.representedObject] isEqual:@"choice"] ? VUIChange : VUIMenu key:item.representedObject value:@(item.tag).stringValue];
}
- (BOOL)allowed:(NSView *)view {
    return !self.modal || [view isDescendantOf:self.views[self.modal]];
}
- (NSString *)focused {
    NSResponder *r = self.window.firstResponder;
    if ([r isKindOfClass:NSTextView.class] && [(NSTextView *)r isFieldEditor])
        r = (NSResponder *)[(NSTextView *)r delegate];
    return [r isKindOfClass:NSView.class] ? ((NSView *)r).identifier ?: @"" : @"";
}
- (void)resolveModal:(NSString *)key {
    if (!key && self.modal) {
        if (!self.focus) self.focus = self.returnFocus;
        self.returnFocus = nil;
    }
    if (key && !self.modal) {
        self.returnFocus = self.focused;
        [self.window makeFirstResponder:nil];
    }
    self.modal = key;
    for (NSString *name in self.views) {
        NSView *view = self.views[name];
        if (![self allowed:view]) {
            if ([view isKindOfClass:NSControl.class]) [(NSControl *)view setEnabled:NO];
            if ([self.kinds[name] isEqual:@"editor"]) [[(NSScrollView *)view documentView] setEditable:NO];
        }
    }
    if (key && !self.focus && ![self allowed:self.views[self.focused]]) [self cycle:NO];
}
- (void)cycle:(BOOL)backwards {
    NSView *scope = self.views[self.modal] ?: self.window.contentView;
    NSMutableArray *queue = [NSMutableArray arrayWithObject:scope];
    NSMutableArray *choices = [NSMutableArray new];
    while (queue.count) {
        NSView *v = queue.lastObject;
        [queue removeLastObject];
        if (v.isHiddenOrHasHiddenAncestor) continue;
        if ([v isKindOfClass:NSControl.class] && [(NSControl *)v isEnabled] &&
            ([v isKindOfClass:NSButton.class] || v.acceptsFirstResponder)) [choices addObject:v];
        else if ([self.kinds[v.identifier ?: @""] isEqual:@"editor"]) [choices addObject:[(NSScrollView *)v documentView]];
        else for (NSView *child in v.subviews.reverseObjectEnumerator) [queue addObject:child];
    }
    if (!choices.count) return;
    NSUInteger i = [choices indexOfObject:self.views[self.focused]];
    if (i == NSNotFound) i = backwards ? 0 : choices.count-1;
    NSView *target = choices[(i + (backwards ? choices.count - 1 : 1)) % choices.count];
    [self.window makeFirstResponder:target];
}
- (BOOL)shortcut:(NSString *)shortcut {
    if (self.modal && [shortcut isEqual:@"escape"]) {
        [self send:VUIDismiss key:self.modal value:@"escape"];
        return YES;
    }
    for (NSString *name in self.patches) {
        NSView *view = self.views[name];
        if ([self.patches[name][5] isEqual:shortcut] && [self allowed:view] && !view.isHiddenOrHasHiddenAncestor &&
            [view isKindOfClass:NSButton.class] && [(NSButton *)view isEnabled]) {
            [(NSButton *)view performClick:nil];
            return YES;
        }
    }
    NSString *key = self.bindings[shortcut];
    if (key && !self.modal) {
        [self send:VUIKey key:key value:shortcut];
        return YES;
    }
    return NO;
}
- (BOOL)route:(NSEvent *)e {
    if (e.type == NSEventTypeKeyUp) {
        NSString *up = [@"up+" stringByAppendingString:e.charactersIgnoringModifiers.lowercaseString ?: @""];
        return self.bindings[up] ? [self shortcut:up] : NO;
    }
    if (e.type == NSEventTypeKeyDown) {
        if ([self.window.firstResponder isKindOfClass:NSTextView.class] &&
            [(NSTextView *)self.window.firstResponder hasMarkedText]) return NO;
        if (e.keyCode == 48 && self.modal) {
            [self cycle:(e.modifierFlags & NSEventModifierFlagShift) != 0];
            return YES;
        }
        if (e.keyCode == 53) return [self shortcut:@"escape"];
        if (e.keyCode == 36 && ![self.window.firstResponder isKindOfClass:NSTextView.class])
            return [self shortcut:@"return"];
        NSString *s = e.charactersIgnoringModifiers.lowercaseString ?: @"";
        if (e.keyCode == 126) s = @"up";
        if (e.keyCode == 125) s = @"down";
        if (e.keyCode == 123) s = @"left";
        if (e.keyCode == 124) s = @"right";
        if (e.modifierFlags & NSEventModifierFlagShift) s = [@"shift+" stringByAppendingString:s];
        if (e.modifierFlags & NSEventModifierFlagOption) s = [@"alt+" stringByAppendingString:s];
        if (e.modifierFlags & NSEventModifierFlagControl) s = [@"ctrl+" stringByAppendingString:s];
        if (!(e.modifierFlags & NSEventModifierFlagCommand)) {
            if ([self.window.firstResponder isKindOfClass:NSTextView.class]) return NO;
            s = [@"key+" stringByAppendingString:s];
        }
        return [self shortcut:s];
    }
    BOOL down = e.type == NSEventTypeLeftMouseDown;
    BOOL up = e.type == NSEventTypeLeftMouseUp;
    BOOL drag = e.type == NSEventTypeLeftMouseDragged;
    if (!down && !up && !drag && e.type != NSEventTypeRightMouseDown && e.type != NSEventTypeOtherMouseDown &&
        e.type != NSEventTypeMouseMoved && e.type != NSEventTypeScrollWheel) return NO;
    NSView *hit = [self.window.contentView hitTest:e.locationInWindow];
    if (!hit && !self.capture) return NO;
    if (!hit) hit = self.capture;
    if (![self allowed:hit]) return YES;
    if (down && self.modal && hit == self.views[self.modal]) {
        [self send:VUIDismiss key:self.modal value:@"backdrop"];
        return YES;
    }
    BOOL captured = self.capture != nil;
    NSView *view = (drag || up) && captured ? self.capture : hit;
    while (view) {
        NSDictionary *s = self.styles[view.identifier ?: @""];
        if (s[@"pointer"] || s[@"click"]) break;
        if ([view isKindOfClass:NSButton.class]) return NO;
        view = view.superview;
    }
    if (up) self.capture = nil;
    if (!view) return NO;
    NSString *key = view.identifier;
    NSDictionary *s = self.styles[key];
    if (e.type == NSEventTypeMouseMoved) {
        NSString *cursor = s[@"pointer"];
        NSCursor *c = [cursor isEqual:@"resize"] ? NSCursor.resizeLeftRightCursor :
                      [cursor isEqual:@"crosshair"] ? NSCursor.crosshairCursor : NSCursor.pointingHandCursor;
        [c set];
    }
    if (down) self.capture = view;
    NSPoint pt = [view convertPoint:e.locationInWindow fromView:nil];
    if (s[@"click"] && up && captured && NSPointInRect(pt,view.bounds)) {
        [self send:VUIClick key:key value:@""];
        return YES;
    }
    if (!s[@"pointer"]) return down || up;
    VUIAction action = drag ? VUIDrag : e.type == NSEventTypeMouseMoved ? VUIHover :
                       e.type == NSEventTypeScrollWheel ? VUIWheel : VUIPointer;
    if (action == VUIWheel) pt = NSMakePoint(e.scrollingDeltaX,e.scrollingDeltaY);
    NSString *phase = down ? @"down" : up ? @"up" : drag ? @"drag" :
                     e.type == NSEventTypeRightMouseDown ? @"right" : e.type == NSEventTypeOtherMouseDown ? @"middle" : @"move";
    [self send:action key:key value:[NSString stringWithFormat:@"%@ %.3f %.3f %lu %.6f %lu %lu %lu %d", phase,pt.x,pt.y,
        (unsigned long)e.modifierFlags,e.timestamp,(unsigned long)(down||up?e.clickCount:0),
        (unsigned long)(action==VUIWheel?e.phase:0),(unsigned long)(action==VUIWheel?e.momentumPhase:0),
        action==VUIWheel && e.hasPreciseScrollingDeltas]];
    return action != VUIWheel;
}
- (void)stopSources {
    for (NSTimer *timer in self.timers.allValues) [timer invalidate];
    for (id term in self.terminals.allValues) VUIEndTerminal(term);
    [self.terminals removeAllObjects];
    [self.hotkeys removeAllObjects];
    for (id source in self.sources.allValues) dispatch_source_cancel(source);
    [self.displayLink invalidate];
    self.displayLink = nil;
}
@end
