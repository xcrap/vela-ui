#import "Host.h"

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
    if ([kind isEqual:@"divider"]) {
        NSBox *line = [NSBox new];
        line.boxType = NSBoxSeparator;
        return line;
    }
    if ([kind isEqual:@"canvas"]) return [VUICanvas new];
    if ([kind isEqual:@"icon"] || [kind isEqual:@"image"]) return [NSImageView new];
    if ([kind isEqual:@"button"] || [kind isEqual:@"primary"])
        return [NSButton buttonWithTitle:@"" target:self action:@selector(activate:)];
    if ([kind isEqual:@"checkbox"])
        return [NSButton checkboxWithTitle:@"" target:self action:@selector(activate:)];
    if ([kind isEqual:@"field"]) {
        NSTextField *field = [NSTextField textFieldWithString:@""];
        field.bezelStyle = NSTextFieldRoundedBezel;
        field.delegate = self;
        field.target = self;
        field.action = @selector(activate:);
        field.cell.sendsActionOnEndEditing = NO;
        return field;
    }
    if ([kind isEqual:@"toggle"]) return [NSSwitch new];
    if ([kind isEqual:@"slider"]) return [NSSlider sliderWithValue:0 minValue:0 maxValue:100
                                                         target:self action:@selector(activate:)];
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
    if (background || [view isKindOfClass:VUIGroup.class]) {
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
    if ([view isKindOfClass:NSButton.class] && ![kind isEqual:@"select"]) {
        NSButton *button = (NSButton *)view;
        button.title = label;
        if ([kind isEqual:@"checkbox"]) button.state = value.integerValue;
        else {
            button.bezelColor = [kind isEqual:@"primary"] ? (ink ?: NSColor.controlAccentColor) : nil;
            button.controlSize = NSControlSizeLarge;
        }
        BOOL enter = [shortcut isEqual:@"return"], escape = [shortcut isEqual:@"escape"];
        button.keyEquivalent = enter ? @"\r" : escape ? @"\033" : shortcut;
        button.keyEquivalentModifierMask = enter || escape ? 0 : NSEventModifierFlagCommand;
    } else if ([kind isEqual:@"field"]) {
        NSTextField *field = (NSTextField *)view;
        field.placeholderString = label;
        field.font = [NSFont systemFontOfSize:14];
        if (![field.stringValue isEqual:value]) field.stringValue = value;
    } else if ([view isKindOfClass:NSTextField.class]) {
        NSTextField *field = (NSTextField *)view;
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
        [text setAccessibilityLabel:label];
        if (![text.string isEqual:value]) text.string = value;
    } else if ([kind isEqual:@"toggle"]) {
        ((NSSwitch *)view).state = value.integerValue;
    } else if ([kind isEqual:@"slider"]) {
        ((NSSlider *)view).integerValue = value.integerValue;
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
    } else if ([view isKindOfClass:NSImageView.class]) {
        NSImageView *image = (NSImageView *)view;
        image.imageScaling = NSImageScaleProportionallyUpOrDown;
        if ([kind isEqual:@"icon"]) {
            image.image = [NSImage imageWithSystemSymbolName:value accessibilityDescription:label];
            image.contentTintColor = ink ?: NSColor.labelColor;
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
    if (label.length && ![kind isEqual:@"segments"] && ![kind isEqual:@"select"])
        [view setAccessibilityLabel:label];
    return nil;
}

- (void)activate:(NSControl *)sender {
    NSString *key = sender.identifier;
    NSString *kind = self.kinds[key];
    if ([kind isEqual:@"field"]) [self send:VUISubmit key:key value:sender.stringValue];
    else if ([kind isEqual:@"toggle"])
        [self send:VUIChange key:key value:[(NSSwitch *)sender state] ? @"1" : @"0"];
    else if ([kind isEqual:@"checkbox"])
        [self send:VUIChange key:key value:[(NSButton *)sender state] ? @"1" : @"0"];
    else if ([kind isEqual:@"slider"]) [self send:VUIChange key:key value:@(sender.integerValue).stringValue];
    else if ([kind isEqual:@"segments"])
        [self send:VUIChange key:key value:@([(NSSegmentedControl *)sender selectedSegment]).stringValue];
    else if ([kind isEqual:@"select"])
        [self send:VUIChange key:key value:@([(NSPopUpButton *)sender indexOfSelectedItem]).stringValue];
    else [self send:VUIClick key:key value:@""];
}

- (void)controlTextDidChange:(NSNotification *)note {
    NSTextField *field = note.object;
    if (![(NSTextView *)field.currentEditor hasMarkedText])
        [self send:VUIChange key:field.identifier value:field.stringValue];
}

- (void)textDidChange:(NSNotification *)note {
    NSTextView *editor = note.object;
    if (!editor.hasMarkedText) [self send:VUIChange key:editor.identifier value:editor.string];
}
@end
