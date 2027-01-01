#import <QuartzCore/QuartzCore.h>
#import "Host.h"

@interface VUISearchCell : NSSearchFieldCell
@end
@implementation VUISearchCell
- (NSRect)innerRect:(NSRect)rect {
    if (!self.isBezeled && rect.size.height > 20) {
        rect.origin.y += floor((rect.size.height-20)/2);
        rect.size.height = 20;
        rect.origin.x += 5;
        rect.size.width = MAX(0,rect.size.width-10);
    }
    return rect;
}
- (void)drawWithFrame:(NSRect)frame inView:(NSView *)view {
    [super drawWithFrame:[self innerRect:frame] inView:view];
}
- (void)selectWithFrame:(NSRect)rect inView:(NSView *)view editor:(NSText *)editor delegate:(id)delegate
                   start:(NSInteger)start length:(NSInteger)length {
    [super selectWithFrame:[self innerRect:rect] inView:view editor:editor delegate:delegate start:start length:length];
}
- (void)editWithFrame:(NSRect)rect inView:(NSView *)view editor:(NSText *)editor delegate:(id)delegate event:(NSEvent *)event {
    [super editWithFrame:[self innerRect:rect] inView:view editor:editor delegate:delegate event:event];
}
@end

@implementation VUIHost (Controls)

- (NSView *)make:(NSString *)kind {
    if ([@[@"column", @"row", @"stack", @"grid", @"space"] containsObject:kind])
        return [VUIGroup new];
    if ([kind isEqual:@"scroll"] || [kind isEqual:@"editor"]) {
        NSScrollView *scroll = [NSScrollView new];
        scroll.hasVerticalScroller = YES;
        scroll.drawsBackground = NO;
        if ([kind isEqual:@"editor"]) {
            NSTextView *text = [NSTextView new];
            text.richText = NO;
            text.allowsUndo = YES;
            text.delegate = self;
            text.textContainerInset = NSMakeSize(6, 6);
            text.textContainer.widthTracksTextView = YES;
            text.autoresizingMask = NSViewWidthSizable;
            text.font = [NSFont systemFontOfSize:14];
            scroll.documentView = text;
            scroll.borderType = NSBezelBorder;
        } else {
            scroll.documentView = [VUIGroup new];
        }
        return scroll;
    }
    if ([@[@"label", @"caption", @"title"] containsObject:kind])
        return [NSTextField labelWithString:@""];
    if ([kind isEqual:@"type"]) {
        VUIText *label = [VUIText new];
        label.bezeled = NO;
        label.drawsBackground = NO;
        label.editable = NO;
        label.selectable = NO;
        return label;
    }
    if ([kind isEqual:@"action"] || [kind isEqual:@"menu"] || [kind isEqual:@"choice"]) {
        VUIButton *button = [VUIButton new];
        button.bordered = NO;
        button.font = [NSFont systemFontOfSize:13 weight:NSFontWeightMedium];
        return button;
    }
    if ([kind isEqual:@"meter"]) {
        NSLevelIndicator *meter = [NSLevelIndicator new];
        meter.levelIndicatorStyle = NSLevelIndicatorStyleContinuousCapacity;
        meter.maxValue = 100;
        return meter;
    }
    if ([kind isEqual:@"radio"]) return [NSButton radioButtonWithTitle:@"" target:self action:@selector(activate:)];
    if ([kind isEqual:@"divider"]) {
        NSBox *line = [NSBox new];
        line.boxType = NSBoxSeparator;
        return line;
    }
    if ([kind isEqual:@"material"]) return [NSVisualEffectView new];
    if ([kind isEqual:@"shader"]) return [VUIShader new];
    if ([kind isEqual:@"canvas"]) return [VUICanvas new];
    if ([kind isEqual:@"icon"] || [kind isEqual:@"image"]) return [NSImageView new];
    if ([kind isEqual:@"button"] || [kind isEqual:@"primary"])
        return [NSButton buttonWithTitle:@"" target:self action:@selector(activate:)];
    if ([kind isEqual:@"checkbox"])
        return [NSButton checkboxWithTitle:@"" target:self action:@selector(activate:)];
    if ([@[@"field",@"search",@"password"] containsObject:kind]) {
        NSTextField *field = [kind isEqual:@"search"] ? [NSSearchField new] :
                             [kind isEqual:@"password"] ? [NSSecureTextField new] : [NSTextField textFieldWithString:@""];
        if ([kind isEqual:@"search"]) {
            field.cell = [[VUISearchCell alloc] initTextCell:@""];
            field.editable = YES;
            field.selectable = YES;
            field.cell.usesSingleLineMode = YES;
            field.cell.scrollable = YES;
        }
        field.bezelStyle = NSTextFieldRoundedBezel;
        field.delegate = self;
        field.target = self;
        field.action = @selector(activate:);
        field.cell.sendsActionOnEndEditing = NO;
        return field;
    }
    if ([kind isEqual:@"toggle"]) return [NSSwitch new];
    if ([kind isEqual:@"slider"]) {
        VUISlider *slider = [VUISlider new];
        slider.target = self;
        slider.action = @selector(activate:);
        return slider;
    }
    if ([kind isEqual:@"segments"]) return [NSSegmentedControl new];
    if ([kind isEqual:@"select"]) return [NSPopUpButton new];
    if ([kind isEqual:@"spinner"] || [kind isEqual:@"progress"]) {
        NSProgressIndicator *bar = [NSProgressIndicator new];
        bar.indeterminate = [kind isEqual:@"spinner"];
        bar.style = bar.indeterminate ? NSProgressIndicatorStyleSpinning : NSProgressIndicatorStyleBar;
        if (bar.indeterminate) [bar startAnimation:nil];
        return bar;
    }
    return nil;
}

- (NSString *)configure:(NSView *)view kind:(NSString *)kind label:(NSString *)label
                  value:(NSString *)value tint:(NSString *)tint fill:(NSString *)fill
               shortcut:(NSString *)shortcut enabled:(BOOL)enabled {
    NSColor *ink = VUIColor(tint), *background = VUIColor(fill);
    if ((tint.length && !ink) || (fill.length && !background)) return @"invalid color";
    if (background || view.wantsLayer || [view isKindOfClass:VUIGroup.class]) {
        view.wantsLayer = YES;
        [view.effectiveAppearance performAsCurrentDrawingAppearance:^{
            view.layer.backgroundColor = background.CGColor;
        }];
        view.layer.cornerRadius = background ? 14 : 0;
    }
    if ([view isKindOfClass:NSControl.class]) {
        NSControl *control = (NSControl *)view;
        control.enabled = enabled;
        if (![kind isEqual:@"label"] && ![kind isEqual:@"title"] && ![kind isEqual:@"caption"]) {
            control.target = self;
            control.action = @selector(activate:);
        }
    }
    if ([kind isEqual:@"material"]) {
        NSVisualEffectView *surface = (NSVisualEffectView *)view;
        surface.blendingMode = NSVisualEffectBlendingModeWithinWindow;
        surface.material = value.integerValue == 1 ? NSVisualEffectMaterialPopover :
                           value.integerValue == 2 ? NSVisualEffectMaterialHUDWindow : NSVisualEffectMaterialSidebar;
        surface.state = NSVisualEffectStateActive;
    } else if ([view isKindOfClass:NSButton.class] && ![kind isEqual:@"select"]) {
        NSButton *button = (NSButton *)view;
        button.title = label;
        if ([kind isEqual:@"checkbox"] || [kind isEqual:@"radio"]) {
            button.allowsMixedState = value.integerValue == -1;
            button.state = value.integerValue;
        } else if ([button isKindOfClass:VUIButton.class]) {
            BOOL choice = [kind isEqual:@"choice"];
            if (choice) button.title = [label componentsSeparatedByString:@"\n"][value.integerValue];
            ((VUIButton *)button).symbol = ([kind isEqual:@"menu"] || choice) ? @"chevron.down" : value;
            ((VUIButton *)button).ink = ink ?: NSColor.labelColor;
            button.font = [NSFont systemFontOfSize:13 weight:NSFontWeightMedium];
        }
        else {
            button.bezelColor = [kind isEqual:@"primary"] ? (ink ?: NSColor.controlAccentColor) : nil;
            button.controlSize = NSControlSizeLarge;
        }
        BOOL enter = [shortcut isEqual:@"return"], escape = [shortcut isEqual:@"escape"];
        button.keyEquivalent = enter ? @"\r" : escape ? @"\033" : shortcut;
        button.keyEquivalentModifierMask = enter || escape ? 0 : NSEventModifierFlagCommand;
    } else if ([@[@"field",@"search",@"password"] containsObject:kind]) {
        NSTextField *field = (NSTextField *)view;
        field.placeholderString = label;
        if ([kind isEqual:@"search"]) {
            field.controlSize = NSControlSizeLarge;
            field.bezeled = !self.styles[view.identifier][@"border"];
            field.drawsBackground = field.bezeled;
            field.placeholderAttributedString = [[NSAttributedString alloc] initWithString:label attributes:@{
                NSForegroundColorAttributeName:NSColor.secondaryLabelColor, NSFontAttributeName:field.font}];
        }
        field.font = [NSFont systemFontOfSize:14];
        if (![kind isEqual:@"password"] && ![(NSTextView *)field.currentEditor hasMarkedText] &&
            ![field.stringValue isEqual:value]) field.stringValue = value;
    } else if ([view isKindOfClass:NSTextField.class]) {
        NSTextField *field = (NSTextField *)view;
        if (self.styles[view.identifier][@"roll"] && ![field.stringValue isEqual:label] && self.started &&
            !self.snapshot && !NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) {
            CATransition *roll = [CATransition animation];
            roll.type = kCATransitionPush;
            roll.subtype = kCATransitionFromTop;
            roll.duration = .18;
            [view.layer addAnimation:roll forKey:@"roll"];
        }
        field.stringValue = label;
        field.lineBreakMode = NSLineBreakByTruncatingTail;
        BOOL caption = [kind isEqual:@"caption"];
        field.textColor = ink ?: (caption ? NSColor.secondaryLabelColor : NSColor.labelColor);
        field.font = [kind isEqual:@"title"] ? [NSFont systemFontOfSize:MIN(256,MAX(1,value.integerValue))
                                                              weight:NSFontWeightBold]
                                             : [NSFont systemFontOfSize:caption ? 12 : 14];
    } else if ([kind isEqual:@"editor"]) {
        NSScrollView *scroll = (NSScrollView *)view;
        NSTextView *text = scroll.documentView;
        text.identifier = view.identifier;
        text.editable = enabled;
        BOOL reading = [self.styles[view.identifier][@"reading"] boolValue];
        BOOL article = reading && !enabled && view.superview.enclosingScrollView.documentView == view.superview;
        scroll.hasVerticalScroller = !article;
        text.font = [NSFont systemFontOfSize:reading ? 16 : 14];
        text.textContainerInset = NSMakeSize(reading ? 0 : 7,reading ? 1 : 9);
        text.drawsBackground = !reading;
        scroll.borderType = reading || self.styles[view.identifier][@"plain"] || self.styles[view.identifier][@"border"] ? NSNoBorder : NSBezelBorder;
        if (reading) text.textColor = NSColor.labelColor;
        if (self.styles[view.identifier][@"terminal"]) {
            text.font = [NSFont monospacedSystemFontOfSize:13 weight:NSFontWeightRegular];
            text.backgroundColor = VUIColor(@"151B20");
            text.textColor = VUIColor(@"E8F7F1");
        }
        [text setAccessibilityLabel:label];
        NSString *sessionKey = self.styles[view.identifier][@"terminal"];
        NSAttributedString *content = sessionKey ? VUITerminalContent(sessionKey) : nil;
        if (content && [value isEqual:content.string]) {
            if (![text.textStorage isEqualToAttributedString:content]) {
                NSRange selected = text.selectedRange;
                [text.textStorage setAttributedString:content];
                if (selected.length && NSMaxRange(selected) <= content.length) text.selectedRange = selected;
                else [text scrollRangeToVisible:NSMakeRange(content.length,0)];
            }
        } else if (!text.hasMarkedText && ![text.string isEqual:value]) {
            NSRange old = text.selectedRange;
            text.string = value;
            text.selectedRange = NSMakeRange(MIN(old.location,value.length),0);
            if (self.styles[view.identifier][@"terminal"]) [text scrollRangeToVisible:NSMakeRange(value.length,0)];
        }
        // A read-only article ends its parent scroll area. Let the parent
        // scroll the cover, heading and body together at the current width.
        if (article) {
            [text setFrameSize:NSMakeSize(scroll.contentSize.width, text.frame.size.height)];
            [text.layoutManager ensureLayoutForTextContainer:text.textContainer];
            NSRect used = [text.layoutManager usedRectForTextContainer:text.textContainer];
            CGFloat height = ceil(NSMaxY(used)) + 2 * text.textContainerInset.height;
            [scroll setFrameSize:NSMakeSize(scroll.frame.size.width, MAX(height,scroll.frame.size.height))];
            NSView *page = scroll.superview;
            [page setFrameSize:NSMakeSize(page.frame.size.width, MAX(NSMaxY(scroll.frame),page.frame.size.height))];
        }
    } else if ([kind isEqual:@"toggle"]) {
        NSSwitch *toggle = (NSSwitch *)view;
        NSDictionary *s = self.styles[view.identifier];
        toggle.controlSize = [s[@"compact"] boolValue] ? NSControlSizeSmall : NSControlSizeRegular;
        if (toggle.state != value.integerValue && self.started && !self.snapshot && !NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) {
            [NSAnimationContext runAnimationGroup:^(NSAnimationContext *ctx) {
                ctx.duration = s[@"duration"] ? [s[@"duration"] doubleValue]/1000 : .16;
                toggle.animator.state = value.integerValue;
            } completionHandler:nil];
        } else toggle.state = value.integerValue;
    } else if ([kind isEqual:@"slider"]) {
        ((NSSlider *)view).doubleValue = value.doubleValue;
    } else if ([kind isEqual:@"meter"]) {
        ((NSLevelIndicator *)view).doubleValue = value.doubleValue;
    } else if ([kind isEqual:@"progress"]) {
        NSProgressIndicator *bar = (NSProgressIndicator *)view;
        if (self.started && !self.snapshot && !NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) {
            [NSAnimationContext runAnimationGroup:^(NSAnimationContext *ctx) {
                ctx.duration = 0.18;
                bar.animator.doubleValue = value.doubleValue;
            } completionHandler:nil];
        } else bar.doubleValue = value.doubleValue;
    } else if ([kind isEqual:@"segments"]) {
        NSSegmentedControl *segments = (NSSegmentedControl *)view;
        NSArray *items = [label componentsSeparatedByString:@"\n"];
        segments.segmentCount = items.count;
        for (NSInteger i = 0; i < segments.segmentCount; i++) {
            [segments setLabel:items[i] forSegment:i];
            [segments setWidth:MAX(1, (view.frame.size.width - 6) / items.count) forSegment:i];
        }
        segments.selectedSegment = value.integerValue;
    } else if ([kind isEqual:@"select"]) {
        NSPopUpButton *menu = (NSPopUpButton *)view;
        NSArray *items = [label componentsSeparatedByString:@"\n"];
        if (![menu.itemTitles isEqual:items]) {
            [menu removeAllItems];
            for (NSString *s in items)
                [menu.menu addItem:[[NSMenuItem alloc] initWithTitle:s action:nil keyEquivalent:@""]];
        }
        [menu selectItemAtIndex:value.integerValue];
    } else if ([kind isEqual:@"shader"]) {
        NSString *error = [(VUIShader *)view render:value];
        if (error) return error;
    } else if ([view isKindOfClass:NSImageView.class]) {
        NSImageView *image = (NSImageView *)view;
        image.imageScaling = NSImageScaleProportionallyUpOrDown;
        if ([kind isEqual:@"icon"]) {
            NSDictionary *s = self.styles[view.identifier];
            NSImage *base = self.symbols[value] ?: [NSImage imageWithSystemSymbolName:value accessibilityDescription:label];
            NSImageSymbolConfiguration *config = [NSImageSymbolConfiguration configurationWithPointSize:MAX(1,NSHeight(view.bounds))
                                        weight:[s[@"weight"] boolValue] ? NSFontWeightBold : NSFontWeightRegular];
            if ([s[@"multicolor"] boolValue]) config = [config configurationByApplyingConfiguration:
                [NSImageSymbolConfiguration configurationPreferringMulticolor]];
            image.image = [base imageWithSymbolConfiguration:config];
            image.contentTintColor = [s[@"multicolor"] boolValue] ? nil : (ink ?: NSColor.labelColor);
        } else if (self.styles[view.identifier][@"texture"]) {
            image.image = self.resources[value][@"image"];
        } else if ([value hasPrefix:@"data:image/png;base64,"] || [value hasPrefix:@"data:image/svg+xml;base64,"]) {
            NSString *encoded = [value substringFromIndex:NSMaxRange([value rangeOfString:@","])];
            NSData *data = [[NSData alloc] initWithBase64EncodedString:encoded options:0];
            image.image = data ? [[NSImage alloc] initWithData:data] : nil;
        } else image.image = [[NSImage alloc] initWithContentsOfFile:value];
        if (!image.image) return @"cannot load image or symbol";
    } else if ([kind isEqual:@"canvas"]) {
        VUICanvas *canvas = (VUICanvas *)view;
        canvas.drawing = value;
        canvas.wantsLayer = YES;
        canvas.layer.cornerRadius = 14;
        canvas.layer.masksToBounds = YES;
        canvas.needsDisplay = YES;
    }
    // Declare the role on the view itself. Offscreen AppKit controls can
    // otherwise expose an unknown role until the accessibility API is active.
    static NSDictionary *roles;
    if (!roles) roles = @{
        @"action":NSAccessibilityButtonRole, @"button":NSAccessibilityButtonRole, @"primary":NSAccessibilityButtonRole,
        @"menu":NSAccessibilityMenuButtonRole, @"choice":NSAccessibilityPopUpButtonRole, @"select":NSAccessibilityPopUpButtonRole,
        @"radio":NSAccessibilityRadioButtonRole, @"checkbox":NSAccessibilityCheckBoxRole, @"toggle":NSAccessibilityCheckBoxRole,
        @"field":NSAccessibilityTextFieldRole, @"search":NSAccessibilityTextFieldRole, @"password":NSAccessibilityTextFieldRole,
        @"segments":NSAccessibilityRadioGroupRole, @"slider":NSAccessibilitySliderRole,
        @"label":NSAccessibilityStaticTextRole, @"type":NSAccessibilityStaticTextRole,
        @"title":NSAccessibilityStaticTextRole, @"caption":NSAccessibilityStaticTextRole,
        @"progress":NSAccessibilityProgressIndicatorRole, @"spinner":NSAccessibilityProgressIndicatorRole,
        @"meter":NSAccessibilityLevelIndicatorRole, @"scroll":NSAccessibilityScrollAreaRole,
        @"icon":NSAccessibilityImageRole, @"image":NSAccessibilityImageRole, @"canvas":NSAccessibilityImageRole,
        @"shader":NSAccessibilityImageRole
    };
    if (roles[kind]) [view setAccessibilityRole:roles[kind]];
    if ([kind isEqual:@"canvas"]) [view setAccessibilityElement:label.length != 0];
    if ([kind isEqual:@"choice"]) [view setAccessibilityValue:[(NSButton *)view title]];
    if (label.length && ![kind isEqual:@"segments"] && ![kind isEqual:@"select"])
        [view setAccessibilityLabel:label];
    return nil;
}

- (void)activate:(NSControl *)sender {
    NSString *key = sender.identifier;
    NSString *kind = self.kinds[key];
    if ([kind isEqual:@"menu"] || [kind isEqual:@"choice"]) {
        NSMenu *menu = [NSMenu new];
        BOOL choice = [kind isEqual:@"choice"];
        NSString *items = self.patches[key][choice ? 1 : 2];
        menu.autoenablesItems = NO;
        NSString *disabled = self.styles[key][@"disabledItems"];
        menu.minimumWidth = sender.bounds.size.width;
        for (NSString *label in [items componentsSeparatedByString:@"\n"]) {
            NSMenuItem *item = [menu addItemWithTitle:label action:@selector(menuItem:) keyEquivalent:@""];
            item.target = self;
            item.representedObject = key;
            item.tag = menu.numberOfItems - 1;
            item.enabled = item.tag >= disabled.length || [disabled characterAtIndex:item.tag] != '1';
            if (choice && item.tag == [self.patches[key][2] integerValue]) item.state = NSControlStateValueOn;
        }
        [menu popUpMenuPositioningItem:nil atLocation:NSMakePoint(0,sender.bounds.size.height) inView:sender];
    } else if ([@[@"field",@"search",@"password"] containsObject:kind]) [self send:VUISubmit key:key value:sender.stringValue];
    else if ([kind isEqual:@"toggle"])
        [self send:VUIChange key:key value:[(NSSwitch *)sender state] ? @"1" : @"0"];
    else if ([kind isEqual:@"checkbox"] || [kind isEqual:@"radio"])
        [self send:VUIChange key:key value:[(NSButton *)sender state] ? @"1" : @"0"];
    else if ([kind isEqual:@"slider"]) {
        NSSlider *slider = (NSSlider *)sender;
        NSDictionary *s = self.styles[key];
        double step = s[@"step"] ? [s[@"step"] doubleValue] : 1;
        double x = slider.minValue + round((slider.doubleValue-slider.minValue)/step)*step;
        if (s[@"floor"]) x = MAX(x,[s[@"floor"] doubleValue]);
        if (s[@"ceiling"]) x = MIN(x,[s[@"ceiling"] doubleValue]);
        slider.doubleValue = MIN(slider.maxValue, MAX(slider.minValue,x));
        [self send:VUIChange key:key value:@(slider.doubleValue).stringValue];
    }
    else if ([kind isEqual:@"segments"])
        [self send:VUIChange key:key value:@([(NSSegmentedControl *)sender selectedSegment]).stringValue];
    else if ([kind isEqual:@"select"])
        [self send:VUIChange key:key value:@([(NSPopUpButton *)sender indexOfSelectedItem]).stringValue];
    else [self send:VUIClick key:key value:@""];
}

- (NSString *)limited:(NSString *)string key:(NSString *)key {
    NSUInteger limit = [self.styles[key][@"limit"] integerValue];
    if (!limit || string.length <= limit) return string;
    __block NSUInteger count = 0, end = 0;
    [string enumerateSubstringsInRange:NSMakeRange(0,string.length) options:NSStringEnumerationByComposedCharacterSequences
        usingBlock:^(NSString *part, NSRange range, NSRange enclosing, BOOL *stop) {
            end = NSMaxRange(range);
            if (++count == limit) *stop = YES;
        }];
    return [string substringToIndex:end];
}
- (void)controlTextDidChange:(NSNotification *)note {
    NSTextField *field = note.object;
    if ([(NSTextView *)field.currentEditor hasMarkedText] && self.styles[field.identifier][@"composition"] && ![field isKindOfClass:NSSecureTextField.class])
        [self send:VUIWake key:field.identifier value:[@"preedit " stringByAppendingString:field.stringValue]];
    if (![(NSTextView *)field.currentEditor hasMarkedText]) {
        NSString *value = [self limited:field.stringValue key:field.identifier];
        if (![value isEqual:field.stringValue]) field.stringValue = value;
        [self send:VUIChange key:field.identifier value:value];
    }
}

- (void)textDidChange:(NSNotification *)note {
    NSTextView *editor = note.object;
    if (editor.hasMarkedText && self.styles[editor.identifier][@"composition"])
        [self send:VUIWake key:editor.identifier value:[@"preedit " stringByAppendingString:editor.string]];
    if (!editor.hasMarkedText) {
        NSString *value = [self limited:editor.string key:editor.identifier];
        if (![value isEqual:editor.string]) editor.string = value;
        [self send:VUIChange key:editor.identifier value:value];
    }
}
@end
