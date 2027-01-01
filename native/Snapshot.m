#import "Host.h"

// The same view tree, actions and Vela event loop run offscreen. Restrict
// scripted input to snapshot runs so a normal launch never replays a file.
@implementation VUIHost (Snapshot)
- (NSString *)prepareSnapshot {
    NSArray<NSString *> *args = NSProcessInfo.processInfo.arguments;
    if (args.count < 2 || ![args[1] isEqual:@"--snapshot"]) {
        if ([args containsObject:@"--replay"] || [args containsObject:@"--inspect"])
            return @"--snapshot FILE must come before --replay or --inspect";
        return nil;
    }
    if (args.count < 3 || !(args.count % 2)) return @"expected --snapshot FILE [--replay JSON] [--inspect FILE]";
    self.snapshot = args[2];
    for (NSUInteger i = 3; i < args.count; i += 2) {
        if ([args[i] isEqual:@"--trace"]) self.trace = args[i + 1];
        else if ([args[i] isEqual:@"--semantics"]) self.semantics = args[i + 1];
        else if ([args[i] isEqual:@"--inspect"]) self.inspection = args[i + 1];
        else if ([args[i] isEqual:@"--replay"]) {
            NSData *data = [NSData dataWithContentsOfFile:args[i + 1]];
            id steps = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
            if (![steps isKindOfClass:NSArray.class]) return @"expected a JSON array of actions";
            self.steps = steps;
        } else return @"unknown snapshot option";
    }
    if (windows.count) {
        NSString *suffix = [NSString stringWithFormat:@".window-%lu",(unsigned long)windows.count + 1];
        if (self.trace) self.trace = [[self.trace.stringByDeletingPathExtension stringByAppendingString:suffix] stringByAppendingPathExtension:@"json"];
        if (self.semantics) self.semantics = [[self.semantics.stringByDeletingPathExtension stringByAppendingString:suffix] stringByAppendingPathExtension:@"json"];
        self.snapshot = [[self.snapshot.stringByDeletingPathExtension stringByAppendingString:suffix] stringByAppendingPathExtension:@"png"];
        if (self.inspection)
            self.inspection = [[self.inspection.stringByDeletingPathExtension stringByAppendingString:suffix] stringByAppendingPathExtension:@"json"];
    }
    return nil;
}

- (NSString *)play:(NSDictionary *)step {
    if (![step isKindOfClass:NSDictionary.class]) return @"invalid replay action";
    if (step[@"requestClose"]) {
        // Ask the real delegates, without actually terminating the snapshot runner.
        if ([step[@"requestClose"] isEqual:@"window"]) {
            if ([self windowShouldClose:self.window]) return @"window close was not intercepted";
        } else if ([step[@"requestClose"] isEqual:@"application"]) {
            if ([NSApp.delegate applicationShouldTerminate:NSApp] != NSTerminateCancel)
                return @"application quit was not intercepted";
        } else return @"expected window or application for requestClose";
        return nil;
    }
    if (step[@"advance"]) {
        NSInteger delta = [step[@"advance"] integerValue];
        if (delta < 0 || delta > 86400000) return @"invalid time step";
        self.testClock += delta;
        NSArray *due = [self.deadlines.allKeys sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
            NSComparisonResult order = [self.deadlines[a] compare:self.deadlines[b]];
            return order == NSOrderedSame ? [a compare:b] : order;
        }];
        for (NSString *key in due) if ([self.deadlines[key] unsignedLongLongValue] <= self.testClock) {
            [self.deadlines removeObjectForKey:key];
            [self send:VUITimer key:key value:@""];
        }
        if (self.frameKey) [self send:VUIFrame key:self.frameKey value:@(self.testClock).stringValue];
        if (!self.events.count) [self send:VUIWake key:@"" value:@"clock"];
        return nil;
    }
    if (step[@"focus"]) {
        NSView *v = self.views[step[@"focus"]];
        if (!v || ![self allowed:v]) return @"unavailable focus target";
        if ([self.kinds[v.identifier] isEqual:@"editor"]) v = [(NSScrollView *)v documentView];
        if (![self.window makeFirstResponder:v]) return @"target refused focus";
        self.keyboardFocus = YES;
        [self send:VUIFocus key:step[@"focus"] value:@""];
        return nil;
    }
    if (step[@"chord"]) {
        if (![step[@"chord"] isKindOfClass:NSString.class]) return @"invalid focused chord";
        [self routeKey:step[@"chord"] repeated:[step[@"repeat"] boolValue]];
        return self.events.count ? nil : @"unhandled focused chord";
    }
    if (step[@"shortcut"]) {
        NSString *key = step[@"shortcut"];
        if (![key isKindOfClass:NSString.class]) return @"invalid shortcut";
        BOOL enter = [key isEqual:@"return"], escape = [key isEqual:@"escape"];
        NSString *characters = enter ? @"\r" : escape ? @"\033" : key;
        NSEvent *event = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
            modifierFlags:enter || escape ? 0 : NSEventModifierFlagCommand timestamp:0
            windowNumber:self.window.windowNumber context:nil characters:characters
            charactersIgnoringModifiers:characters isARepeat:NO keyCode:enter ? 36 : escape ? 53 : 0];
        if ((![self shortcut:key] && ![self.window.contentView performKeyEquivalent:event]) || !self.events.count)
            return [@"unhandled shortcut: " stringByAppendingString:key];
        return nil;
    }
    if (step[@"width"] && step[@"height"]) {
        if (![step[@"width"] isKindOfClass:NSNumber.class] || ![step[@"height"] isKindOfClass:NSNumber.class])
            return @"invalid replay viewport";
        NSSize size = NSMakeSize([step[@"width"] integerValue], [step[@"height"] integerValue]);
        if (size.width < self.window.contentMinSize.width || size.height < self.window.contentMinSize.height ||
            size.width > 4096 || size.height > 4096) return @"invalid replay viewport";
        NSUInteger before = self.frames;
        self.testLive = [step[@"live"] boolValue];
        [self.window setContentSize:size];
        if (self.testLive) {
            // Ordered-out windows can defer the notification.
            if (self.frames == before) [self windowDidResize:[NSNotification notificationWithName:NSWindowDidResizeNotification object:self.window]];
            self.testLive = NO;
            if (self.frames == before || (step[@"expect"] && !self.views[step[@"expect"]]))
                return @"live resize did not present the expected control";
            return [self stepSnapshot];
        }
        [self send:VUIResize key:@"" value:@""];
        return nil;
    }
    NSString *key = step[@"key"], *value = step[@"value"];
    if (![key isKindOfClass:NSString.class] || (value && ![value isKindOfClass:NSString.class]))
        return @"expected a key and optional string value";
    NSView *view = self.views[key];
    NSString *kind = self.kinds[key];
    if (!view || view.isHiddenOrHasHiddenAncestor) return [@"missing control: " stringByAppendingString:key];
    if (![self allowed:view]) return @"blocked by modal";
    if ([view isKindOfClass:NSControl.class] && ![(NSControl *)view isEnabled])
        return [@"disabled control: " stringByAppendingString:key];
    if (step[@"files"]) {
        if (![view isKindOfClass:VUIGroup.class] || ![(VUIGroup *)view receivePaths:step[@"files"]])
            return @"invalid file drop";
        return nil;
    }
    if (step[@"preedit"] || step[@"commit"]) {
        if (![@[@"editor",@"field",@"search"] containsObject:kind]) return @"expected editable text";
        NSString *text = step[@"preedit"] ?: step[@"commit"];
        if (![text isKindOfClass:NSString.class]) return @"invalid composition";
        if (step[@"preedit"]) {
            self.composition[key] = text;
            [self send:VUIWake key:key value:[@"preedit " stringByAppendingString:text]];
            return nil;
        }
        [self.composition removeObjectForKey:key];
        value = text;
    }
    if ([kind isEqual:@"menu"] || [kind isEqual:@"choice"]) {
        NSInteger index = value.integerValue;
        BOOL choice = [kind isEqual:@"choice"];
        NSArray *items = [self.patches[key][choice ? 1 : 2] componentsSeparatedByString:@"\n"];
        if (index < 0 || index >= items.count) return @"invalid menu item";
        NSString *mask = self.styles[key][@"disabledItems"];
        if (index < mask.length && [mask characterAtIndex:index] == '1') return @"disabled menu item";
        [self send:choice ? VUIChange : VUIMenu key:key value:@(index).stringValue];
    } else if (self.styles[key][@"click"]) {
        [self send:VUIClick key:key value:@""];
    } else if (self.styles[key][@"pointer"]) {
        if ([value hasPrefix:@"down "]) self.capture = view;
        if ([value hasPrefix:@"up "] || [value isEqual:@"cancel"]) self.capture = nil;
        if ([value hasPrefix:@"move "]) self.hovered = view;
        if ([value isEqual:@"leave"]) self.hovered = nil;
        VUIAction a = [value hasPrefix:@"drag "] || [value isEqual:@"cancel"] ? VUIDrag :
                      [value hasPrefix:@"move "] || [value isEqual:@"leave"] ? VUIHover :
                      [value hasPrefix:@"wheel "] ? VUIWheel : VUIPointer;
        [self send:a key:key value:value ?: @""];
    } else if ([kind isEqual:@"scroll"]) {
        NSScrollView *scroll = (NSScrollView *)view;
        [scroll.documentView scrollPoint:NSMakePoint(0,value.integerValue)];
        [scroll reflectScrolledClipView:scroll.contentView];
    } else if ([@[@"field",@"search",@"password"] containsObject:kind]) {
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
        } else if ([kind isEqual:@"slider"]) control.doubleValue = value.doubleValue;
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
        if (![step isKindOfClass:NSDictionary.class]) return @"invalid replay action";
        VUIHost *target = step[@"window"] ? windows[step[@"window"]] : (windows[@"main"] ?: self);
        if (!target) return @"unknown replay window";
        for (VUIHost *sibling in windows.allValues) sibling.step++;
        return [target play:step];
    }
    NSString *error = [self captureAt:self.snapshot];
    if (error) return error;
    if (self.inspection) {
        NSDictionary *tree = self.inspect;
        NSData *json = [NSJSONSerialization dataWithJSONObject:tree options:NSJSONWritingSortedKeys error:nil];
        if (![json writeToFile:self.inspection atomically:YES]) return @"could not write inspection";
    }
    if (self.trace) {
        NSData *frames = [NSJSONSerialization dataWithJSONObject:self.timeline options:NSJSONWritingSortedKeys error:nil];
        if (![frames writeToFile:self.trace atomically:YES]) return @"could not write trace";
    }
    if (self.semantics) {
        NSMutableArray *nodes = self.semanticMap.allValues.mutableCopy;
        [nodes sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b){
            NSComparisonResult r = [a[@"order"] compare:b[@"order"]];
            if (r == 0) r = [a[@"frame"][1] compare:b[@"frame"][1]];
            if (r == 0) r = [a[@"frame"][0] compare:b[@"frame"][0]];
            return r == 0 ? [a[@"key"] compare:b[@"key"]] : r;
        }];
        NSData *semantics = [NSJSONSerialization dataWithJSONObject:nodes options:NSJSONWritingSortedKeys error:nil];
        if (![semantics writeToFile:self.semantics atomically:YES]) return @"could not write semantics";
    }
    self.closed = YES;
    return nil;
}
- (NSDictionary *)semanticMap {
    NSMutableDictionary *nodes = [NSMutableDictionary new];
    NSDictionary *tree = self.inspect;
    for (NSString *key in tree) {
        NSDictionary *info = tree[key];
        if ([info[@"hidden"] boolValue] || [info[@"blocked"] boolValue] || self.styles[key][@"decorative"]) continue;
        if ([info[@"role"] isEqual:@"AXUnknown"] && ![info[@"label"] length]) continue;
        id value = info[@"value"] ?: @"";
        if ([self.kinds[key] isEqual:@"password"]) value = @"";
        nodes[key] = @{@"key":key,@"parent":info[@"parent"],@"role":info[@"role"],@"label":info[@"label"],
           @"focus":info[@"focused"],@"level":self.styles[key][@"level"] ?: @"",
           @"locale":self.styles[key][@"locale"] ?: @"",@"order":@([self.styles[key][@"order"] integerValue]),
           @"enabled":info[@"enabled"] ?: @YES,@"selected":info[@"state"] ?: self.styles[key][@"selected"] ?: @0,
           @"expanded":self.styles[key][@"expanded"] ?: @"", @"value":value,
           @"frame":info[@"frame"]};
    }
    return nodes;
}
@end

static NSString *rgb(NSColor *color) {
    NSColor *c = [color colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
    if (!c || c.alphaComponent < .99) return @"";
    return [NSString stringWithFormat:@"%02X%02X%02X",(int)round(255*c.redComponent),
            (int)round(255*c.greenComponent),(int)round(255*c.blueComponent)];
}
// Bound the cost per label and sample only the captured surface. The two
// extrema estimate the strongest visible contrast, even on a gradient.
static double linearComponent(CGFloat channel) {
    return channel <= .04045 ? channel / 12.92 : pow((channel + .055) / 1.055, 2.4);
}
static NSNumber *sampleContrast(NSBitmapImageRep *image, NSView *root, NSRect area) {
    if (!image || NSIsEmptyRect(root.bounds) || NSIsEmptyRect(area)) return nil;
    double sx = image.pixelsWide / NSWidth(root.bounds), sy = image.pixelsHigh / NSHeight(root.bounds);
    NSInteger x0 = MAX(0,ceil(NSMinX(area)*sx)), x1 = MIN(image.pixelsWide,floor(NSMaxX(area)*sx));
    double top = root.isFlipped ? NSMinY(area) : NSHeight(root.bounds) - NSMaxY(area);
    NSInteger y0 = MAX(0,ceil(top*sy)), y1 = MIN(image.pixelsHigh,floor((top+NSHeight(area))*sy));
    double low = 1, high = 0;
    for (NSInteger y=y0; y<y1; y+=MAX(1,(y1-y0)/24)) {
        for (NSInteger x=x0; x<x1; x+=MAX(1,(x1-x0)/128)) {
            NSColor *pixel = [[image colorAtX:x y:y] colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
            if (pixel.alphaComponent < .99) continue;
            double l = .2126 * linearComponent(pixel.redComponent) + .7152 * linearComponent(pixel.greenComponent)
                     + .0722 * linearComponent(pixel.blueComponent);
            low = MIN(l,low);
            high = MAX(l,high);
        }
    }
    return high >= low ? @((high+.05)/(low+.05)) : nil;
}
@implementation VUIHost (Capture)
- (NSString *)captureAt:(NSString *)path {
    NSView *root = self.window.contentView;
    NSBitmapImageRep *bitmap = [root bitmapImageRepForCachingDisplayInRect:root.bounds];
    [root cacheDisplayInRect:root.bounds toBitmapImageRep:bitmap];
    if (self.inspection) self.inspectionBitmap = bitmap;
    NSData *png = [bitmap representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    if (![png writeToFile:path atomically:YES]) return @"could not write snapshot";
    return nil;
}
- (NSDictionary *)inspect {
    NSView *root = self.window.contentView;
    NSMutableDictionary *tree = [NSMutableDictionary new];
    for (NSString *key in self.views) {
        NSView *view = self.views[key];
        NSRect frame = [view convertRect:view.bounds toView:root];
        NSMutableDictionary *item = [@{@"kind":self.kinds[key], @"label":view.accessibilityLabel ?: @"",
            @"frame":@[@(frame.origin.x),@(frame.origin.y),@(frame.size.width),@(frame.size.height)]} mutableCopy];
        if ([view isKindOfClass:NSControl.class]) item[@"enabled"] = @([(NSControl *)view isEnabled]);
        if ([view isKindOfClass:NSTextField.class] && ![view isKindOfClass:NSSecureTextField.class]) item[@"value"] = [(NSTextField *)view stringValue];
        if ([self.kinds[key] isEqual:@"editor"]) item[@"value"] = [[(NSScrollView *)view documentView] string];
        if ([view isKindOfClass:NSSlider.class]) item[@"value"] = @([(NSSlider *)view integerValue]);
        if ([view isKindOfClass:NSSwitch.class]) item[@"state"] = @([(NSSwitch *)view state]);
        if ([view isKindOfClass:NSSegmentedControl.class]) item[@"value"] = @([(NSSegmentedControl *)view selectedSegment]);
        if ([view isKindOfClass:NSPopUpButton.class]) item[@"value"] = @([(NSPopUpButton *)view indexOfSelectedItem]);
        if ([self.kinds[key] isEqual:@"checkbox"]) item[@"state"] = @([(NSButton *)view state]);
        if ([view isKindOfClass:NSProgressIndicator.class]) item[@"value"] = @([(NSProgressIndicator *)view doubleValue]);
        NSView *parent = view.superview;
        if ([parent.superview isKindOfClass:NSClipView.class]) parent = parent.enclosingScrollView;
        item[@"parent"] = parent.identifier ?: @"";
        item[@"role"] = view.accessibilityRole ?: @"";
        item[@"z"] = @([view.superview.subviews indexOfObjectIdenticalTo:view]);
        item[@"pressed"] = @(self.capture == view);
        item[@"hover"] = @(self.hovered == view);
        if ([view isKindOfClass:NSScrollView.class]) item[@"scroll"] = @(((NSScrollView *)view).contentView.bounds.origin.y);
        item[@"help"] = view.toolTip ?: @"";
        item[@"focused"] = @([self.focused isEqual:key]);
        item[@"blocked"] = @(![self allowed:view]);
        item[@"hidden"] = @(view.isHiddenOrHasHiddenAncestor);
        if ([view isKindOfClass:NSButton.class]) item[@"state"] = @([(NSButton *)view state]);
        if ([view isKindOfClass:NSSlider.class]) item[@"value"] = @([(NSSlider *)view doubleValue]);
        if ([self.kinds[key] isEqual:@"choice"]) item[@"value"] = @([self.patches[key][2] integerValue]);
        if ([view isKindOfClass:VUICanvas.class]) item[@"dropped"] = @([(VUICanvas *)view dropped]);
        [view.effectiveAppearance performAsCurrentDrawingAppearance:^{
            if ([view isKindOfClass:NSTextField.class] || [view isKindOfClass:VUIButton.class]) {
                NSFont *font = [(NSControl *)view font];
                item[@"font"] = @(font.pointSize);
                BOOL button = [view isKindOfClass:VUIButton.class];
                NSColor *ink = button ? [(VUIButton *)view ink] : [(NSTextField *)view textColor];
                item[@"ink"] = rgb(ink);
                NSString *text = button ? [(NSButton *)view title] : [(NSTextField *)view stringValue];
                if (![view isKindOfClass:NSSecureTextField.class] && ![self.styles[key][@"text"] isEqual:@"hidden"] && font) {
                    if (!button && self.styles[key][@"lines"]) {
                        // Measure the full paragraph at its actual width. A
                        // single-line measurement misses vertical clipping.
                        NSSize constraint = NSMakeSize(MAX(1, NSWidth(view.bounds) - 4), CGFLOAT_MAX);
                        NSRect box = [[(NSTextField *)view attributedStringValue] boundingRectWithSize:constraint
                            options:NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingUsesFontLeading];
                        item[@"textWidth"] = @(ceil(NSWidth(box)));
                        item[@"textHeight"] = @(ceil(NSHeight(box)));
                    } else {
                        item[@"textWidth"] = @(ceil([text sizeWithAttributes:@{NSFontAttributeName:font}].width));
                    }
                }
            }
            item[@"fill"] = rgb(VUIColor(self.patches[key][4]));
        }];
        if (self.inspectionBitmap && [item[@"textWidth"] doubleValue] > 0 &&
            ![item[@"hidden"] boolValue] && ![item[@"blocked"] boolValue] &&
            [@[@"type",@"label",@"caption",@"title",@"action"] containsObject:self.kinds[key]]) {
            NSRect visible = [view convertRect:view.visibleRect toView:root];
            if (NSContainsRect(visible,frame)) {
                NSNumber *ratio = sampleContrast(self.inspectionBitmap,root,NSInsetRect(frame,2,2));
                if (ratio) item[@"sampledContrast"] = ratio;
            }
        }
        tree[key] = item;
    }
    return tree;
}
@end
