#import "Host.h"

// The same view tree, actions and Vela event loop run offscreen. Restrict
// scripted input to snapshot runs so a normal launch never replays a file.
@implementation VUIHost (Snapshot)
- (NSString *)prepareSnapshot {
    NSArray<NSString *> *args = NSProcessInfo.processInfo.arguments;
    if (args.count < 2 || ![args[1] isEqual:@"--snapshot"]) return nil;
    if (args.count < 3 || !(args.count % 2)) return @"expected --snapshot FILE [--replay JSON] [--inspect FILE]";
    self.snapshot = args[2];
    for (NSUInteger i = 3; i < args.count; i += 2) {
        if ([args[i] isEqual:@"--inspect"]) self.inspection = args[i + 1];
        else if ([args[i] isEqual:@"--replay"]) {
            NSData *data = [NSData dataWithContentsOfFile:args[i + 1]];
            id steps = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
            if (![steps isKindOfClass:NSArray.class]) return @"expected a JSON array of actions";
            self.steps = steps;
        } else return @"unknown snapshot option";
    }
    return nil;
}

- (NSString *)play:(NSDictionary *)step {
    if (![step isKindOfClass:NSDictionary.class]) return @"invalid replay action";
    if (step[@"shortcut"]) {
        NSString *key = step[@"shortcut"];
        if (![key isKindOfClass:NSString.class]) return @"invalid shortcut";
        BOOL enter = [key isEqual:@"return"], escape = [key isEqual:@"escape"];
        NSString *characters = enter ? @"\r" : escape ? @"\033" : key;
        NSEvent *event = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
            modifierFlags:enter || escape ? 0 : NSEventModifierFlagCommand timestamp:0
            windowNumber:self.window.windowNumber context:nil characters:characters
            charactersIgnoringModifiers:characters isARepeat:NO keyCode:enter ? 36 : escape ? 53 : 0];
        if (![self.window.contentView performKeyEquivalent:event] || !self.events.count)
            return [@"unhandled shortcut: " stringByAppendingString:key];
        return nil;
    }
    if (step[@"width"] && step[@"height"]) {
        if (![step[@"width"] isKindOfClass:NSNumber.class] || ![step[@"height"] isKindOfClass:NSNumber.class])
            return @"invalid replay viewport";
        NSSize size = NSMakeSize([step[@"width"] integerValue], [step[@"height"] integerValue]);
        if (size.width < self.window.contentMinSize.width || size.height < self.window.contentMinSize.height ||
            size.width > 4096 || size.height > 4096) return @"invalid replay viewport";
        [self.window setContentSize:size];
        [self send:VUIResize key:@"" value:@""];
        return nil;
    }
    NSString *key = step[@"key"], *value = step[@"value"];
    if (![key isKindOfClass:NSString.class] || (value && ![value isKindOfClass:NSString.class]))
        return @"expected a key and optional string value";
    NSView *view = self.views[key];
    NSString *kind = self.kinds[key];
    if (!view || view.isHiddenOrHasHiddenAncestor) return [@"missing control: " stringByAppendingString:key];
    if ([view isKindOfClass:NSControl.class] && ![(NSControl *)view isEnabled])
        return [@"disabled control: " stringByAppendingString:key];
    if ([kind isEqual:@"scroll"]) {
        NSScrollView *scroll = (NSScrollView *)view;
        [scroll.documentView scrollPoint:NSMakePoint(0,value.integerValue)];
        [scroll reflectScrolledClipView:scroll.contentView];
    } else if ([kind isEqual:@"field"]) {
        NSTextField *field = (NSTextField *)view;
        if (value) field.stringValue = value;
        if ([step[@"submit"] isEqual:@YES]) [field sendAction:field.action to:field.target];
        else [self controlTextDidChange:[NSNotification notificationWithName:NSControlTextDidChangeNotification object:field]];
    } else if ([kind isEqual:@"editor"]) {
        NSTextView *text = [(NSScrollView *)view documentView];
        if (!text.editable) return @"disabled editor";
        text.string = value ?: @"";
        [self textDidChange:[NSNotification notificationWithName:NSTextDidChangeNotification object:text]];
    } else if ([view isKindOfClass:NSButton.class] && ![kind isEqual:@"select"]) {
        [(NSButton *)view performClick:nil];
    } else {
        NSControl *control = (NSControl *)view;
        if ([kind isEqual:@"toggle"]) {
            NSSwitch *toggle = (NSSwitch *)view;
            toggle.state = !toggle.state;
        } else if ([kind isEqual:@"slider"]) control.integerValue = value.integerValue;
        else if ([kind isEqual:@"segments"]) {
            NSSegmentedControl *s = (NSSegmentedControl *)view;
            if (value.integerValue < 0 || value.integerValue >= s.segmentCount) return @"invalid segment";
            s.selectedSegment = value.integerValue;
        } else if ([kind isEqual:@"select"]) {
            NSPopUpButton *s = (NSPopUpButton *)view;
            if (value.integerValue < 0 || value.integerValue >= s.numberOfItems) return @"invalid choice";
            [s selectItemAtIndex:value.integerValue];
        } else return @"expected an interactive control";
        [control sendAction:control.action to:control.target];
    }
    if (!self.events.count) return [@"control sent no action: " stringByAppendingString:key];
    return nil;
}

- (NSString *)stepSnapshot {
    if (self.step < self.steps.count) {
        NSDictionary *step = self.steps[self.step];
        self.step++;
        return [self play:step];
    }
    NSView *root = self.window.contentView;
    NSBitmapImageRep *bitmap = [root bitmapImageRepForCachingDisplayInRect:root.bounds];
    [root cacheDisplayInRect:root.bounds toBitmapImageRep:bitmap];
    NSData *png = [bitmap representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    if (![png writeToFile:self.snapshot atomically:YES]) return @"could not write snapshot";
    if (self.inspection) {
        NSMutableDictionary *tree = [NSMutableDictionary new];
        for (NSString *key in self.views) {
            NSView *view = self.views[key];
            NSRect frame = [view convertRect:view.bounds toView:root];
            NSMutableDictionary *item = [@{@"kind":self.kinds[key], @"label":view.accessibilityLabel ?: @"",
                @"frame":@[@(frame.origin.x),@(frame.origin.y),@(frame.size.width),@(frame.size.height)]} mutableCopy];
            if ([view isKindOfClass:NSControl.class]) item[@"enabled"] = @([(NSControl *)view isEnabled]);
            if ([view isKindOfClass:NSTextField.class]) item[@"value"] = [(NSTextField *)view stringValue];
            if ([self.kinds[key] isEqual:@"editor"]) item[@"value"] = [[(NSScrollView *)view documentView] string];
            if ([view isKindOfClass:NSSlider.class]) item[@"value"] = @([(NSSlider *)view integerValue]);
            if ([view isKindOfClass:NSSwitch.class]) item[@"state"] = @([(NSSwitch *)view state]);
            if ([view isKindOfClass:NSSegmentedControl.class]) item[@"value"] = @([(NSSegmentedControl *)view selectedSegment]);
            if ([view isKindOfClass:NSPopUpButton.class]) item[@"value"] = @([(NSPopUpButton *)view indexOfSelectedItem]);
            if ([self.kinds[key] isEqual:@"checkbox"]) item[@"state"] = @([(NSButton *)view state]);
            if ([view isKindOfClass:NSProgressIndicator.class]) item[@"value"] = @([(NSProgressIndicator *)view doubleValue]);
            tree[key] = item;
        }
        NSData *json = [NSJSONSerialization dataWithJSONObject:tree options:NSJSONWritingSortedKeys error:nil];
        if (![json writeToFile:self.inspection atomically:YES]) return @"could not write inspection";
    }
    self.closed = YES;
    return nil;
}
@end
