#import "Transcript.h"
#import "Host.h"

@implementation VUITranscript
- (instancetype)init {
    if ((self = [super init])) {
        _value = [NSMutableAttributedString new];
        _sequence = [NSMutableString new];
    }
    return self;
}
- (NSUInteger)lineStart {
    NSRange end = [self.value.string rangeOfString:@"\n" options:NSBackwardsSearch range:NSMakeRange(0,self.cursor)];
    return end.location == NSNotFound ? 0 : NSMaxRange(end);
}
- (void)back {
    if (self.cursor > 0 && [self.value.string characterAtIndex:self.cursor-1] != '\n')
        self.cursor = [self.value.string rangeOfComposedCharacterSequenceAtIndex:self.cursor-1].location;
}
- (void)write:(NSString *)text {
    BOOL newline = [text isEqual:@"\n"];
    if (newline) self.cursor = self.value.length;
    NSRange target = NSMakeRange(self.cursor,0);
    if (self.cursor < self.value.length)
        target = [self.value.string rangeOfComposedCharacterSequenceAtIndex:self.cursor];
    NSFont *font = [NSFont monospacedSystemFontOfSize:13 weight:self.bold ? NSFontWeightBold : NSFontWeightRegular];
    NSMutableDictionary *attrs = [@{NSFontAttributeName:font,
        NSForegroundColorAttributeName:self.ink ?: VUIColor(@"E8F7F1")} mutableCopy];
    if (self.background) attrs[NSBackgroundColorAttributeName] = self.background;
    if (self.underline || self.link) attrs[NSUnderlineStyleAttributeName] = @(NSUnderlineStyleSingle);
    // Keep links inert. The application decides what to do with a selection.
    if (self.link) attrs[@"VelaURL"] = self.link;
    NSAttributedString *piece = [[NSAttributedString alloc] initWithString:text attributes:attrs];
    [self.value replaceCharactersInRange:target withAttributedString:piece];
    self.cursor = target.location + piece.length;
}
- (void)control:(unichar)final {
    NSArray *args = [self.sequence componentsSeparatedByString:@";"];
    NSInteger number = [args.firstObject integerValue];
    if (final == 'J' && (number==2 || number==3)) {
        [self.value deleteCharactersInRange:NSMakeRange(0,self.value.length)];
        self.cursor = 0;
    } else if (final == 'K') {
        if (number == 2) self.cursor = self.lineStart;
        if (number == 0 || number == 2)
            [self.value deleteCharactersInRange:NSMakeRange(self.cursor,self.value.length-self.cursor)];
    } else if (final == 'D') {
        for (NSInteger i=0;i<MAX(1,MIN(4096,number));i++) [self back];
    } else if (final == 'C' || final == 'G') {
        if (final == 'G') { self.cursor = self.lineStart; number = MAX(1,number)-1; }
        else number = MAX(1,number);
        for (NSInteger i=0;i<MIN(4096,number);i++) {
            if (self.cursor == self.value.length) [self write:@" "];
            else self.cursor = NSMaxRange([self.value.string rangeOfComposedCharacterSequenceAtIndex:self.cursor]);
        }
    } else if (final == 'm') {
        NSArray *palette = @[@"151B20",@"DE7065",@"6FDFBC",@"EDBE69",@"8BB7FD",@"D6A4F5",@"61C9DB",@"E8F7F1",
                             @"8193A7",@"FF9999",@"A6F8BC",@"FFE99D",@"BDD4FF",@"EACBFF",@"BAF5FE",@"FFFFFF"];
        for (NSUInteger i=0;i<args.count;i++) {
            NSInteger code = [args[i] integerValue];
            if (code == 0) { self.ink = self.background = nil; self.bold = self.underline = NO; }
            if (code == 1 || code == 22) self.bold = code == 1;
            if (code == 4 || code == 24) self.underline = code == 4;
            if (code == 39) self.ink = nil;
            if (code == 49) self.background = nil;
            if (code >= 30 && code < 38) self.ink = VUIColor(palette[code-30]);
            if (code >= 90 && code < 98) self.ink = VUIColor(palette[code-82]);
            if (code >= 40 && code < 48) self.background = VUIColor(palette[code-40]);
            if (code >= 100 && code < 108) self.background = VUIColor(palette[code-92]);
            if ((code == 38 || code == 48) && i+4<args.count && [args[i+1] integerValue] == 2) {
                NSColor *color = [NSColor colorWithSRGBRed:([args[i+2] integerValue]&255)/255.0
                    green:([args[i+3] integerValue]&255)/255.0 blue:([args[i+4] integerValue]&255)/255.0 alpha:1];
                if (code==38) self.ink=color; else self.background=color;
                i+=4;
            }
        }
    }
}
- (void)endSequence {
    if ([self.sequence hasPrefix:@"8;"]) {
        self.link = nil;
        NSRange sep = [self.sequence rangeOfString:@";" options:0 range:NSMakeRange(2,self.sequence.length-2)];
        if (sep.length) {
            NSString *raw = [self.sequence substringFromIndex:NSMaxRange(sep)];
            NSURL *url = [NSURL URLWithString:raw];
            if (([url.scheme isEqual:@"https"] || [url.scheme isEqual:@"http"]) && url.host.length &&
                !url.user && !url.password) self.link = url.absoluteString;
        }
    }
    self.escape = 0;
}
- (void)append:(NSString *)part {
    for (NSUInteger i=0; i<part.length;) {
        unichar ch = [part characterAtIndex:i++];
        if (self.escape) {
            if (self.escape == 1) {
                self.escape = ch == '[' ? 2 : (ch == ']' || ch == 'P' || ch == '_') ? 3 : 0;
                [self.sequence setString:@""];
            } else if (self.escape == 2 && ch >= 64 && ch <= 126) {
                [self control:ch];
                self.escape = 0;
            } else if (self.escape == 3 && ch == 27) self.escape = 4;
            else if (self.escape == 4 || ch == 7) [self endSequence];
            else if (self.sequence.length < 4096) [self.sequence appendFormat:@"%C",ch];
            continue;
        }
        if (ch == 27) self.escape = 1;
        else if (ch == 13) self.cursor = self.lineStart;
        else if (ch == 8) [self back];
        else if (ch == 10) [self write:@"\n"];
        else if (ch == 9) [self write:@"\t"];
        else if (ch >= 32 && ch != 127) {
            NSRange glyph = [part rangeOfComposedCharacterSequenceAtIndex:i-1];
            [self write:[part substringWithRange:glyph]];
            i = NSMaxRange(glyph);
        }
    }
    if (self.value.length > 65536) {
        NSRange trim = [self.value.string rangeOfComposedCharacterSequencesForRange:NSMakeRange(0,self.value.length-65536)];
        [self.value deleteCharactersInRange:trim];
        self.cursor = self.cursor >= trim.length ? self.cursor-trim.length : 0;
    }
}
- (NSArray *)links {
    NSMutableArray *out = [NSMutableArray new];
    [self.value enumerateAttribute:@"VelaURL" inRange:NSMakeRange(0,self.value.length) options:0
        usingBlock:^(NSString *url, NSRange range, BOOL *stop) {
            if (url) [out addObject:@{@"url":url,@"at":@(range.location),@"length":@(range.length)}];
        }];
    return out;
}
@end
