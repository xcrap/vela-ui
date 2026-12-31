#import "Screen.h"
#import <vterm.h>
#import <ImageIO/ImageIO.h>
#import <zlib.h>

@interface VUIScreen () {
    VTerm *_vt;
    VTermScreen *_screen;
    NSMutableString *_packet, *_payload;
    NSDictionary *_options;
    NSMutableDictionary<NSNumber *, NSImage *> *_images;
    NSMutableDictionary<NSString *, NSNumber *> *_placements;
    NSMutableArray<NSAttributedString *> *_history;
    NSUInteger _bytes;
    BOOL _alternate;
}
@end

static void output(const char *data, size_t count, void *owner) {
    VUIScreen *s = (__bridge VUIScreen *)owner;
    if (s.send) s.send([NSData dataWithBytes:data length:count]);
}

static NSColor *ink(VTermScreen *screen, VTermColor color) {
    if (VTERM_COLOR_IS_DEFAULT_FG(&color)) return [NSColor colorWithWhite:.93 alpha:1];
    if (VTERM_COLOR_IS_DEFAULT_BG(&color)) return NSColor.clearColor;
    vterm_screen_convert_color_to_rgb(screen, &color);
    return [NSColor colorWithSRGBRed:color.rgb.red/255. green:color.rgb.green/255.
                                blue:color.rgb.blue/255. alpha:1];
}

// Do not pass names, files or shared-memory handles from an escape sequence
// to the OS. Only decode bounded inline pixels. Inspect dimensions before
// asking ImageIO to decompress a PNG.
static NSImage *decode(NSDictionary *opts, NSData *bytes) {
    int format = [opts[@"f"] ?: @"32" intValue];
    NSInteger w = [opts[@"s"] integerValue], h = [opts[@"v"] integerValue];
    if (format == 100) {
        if (bytes.length < 24 || memcmp(bytes.bytes,"\211PNG\r\n\032\n",8)) return nil;
        CGImageSourceRef src = CGImageSourceCreateWithData((__bridge CFDataRef)bytes,NULL);
        if (!src) return nil;
        NSDictionary *info = CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(src,0,NULL));
        w = [info[(__bridge NSString *)kCGImagePropertyPixelWidth] integerValue];
        h = [info[(__bridge NSString *)kCGImagePropertyPixelHeight] integerValue];
        CGImageRef frame = NULL;
        if (w>0 && h>0 && w<=2048 && h<=2048) frame = CGImageSourceCreateImageAtIndex(src,0,NULL);
        CFRelease(src);
        if (!frame) return nil;
        NSImage *result = [[NSImage alloc] initWithCGImage:frame size:NSMakeSize(w,h)];
        CGImageRelease(frame);
        return result;
    }
    if ((format != 24 && format != 32) || w<1 || h<1 || w>2048 || h>2048) return nil;
    NSUInteger stride = w*(format/8);
    if (bytes.length != stride*h) return nil;
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
        pixelsWide:w pixelsHigh:h bitsPerSample:8 samplesPerPixel:format/8 hasAlpha:format==32 isPlanar:NO
        colorSpaceName:NSDeviceRGBColorSpace bitmapFormat:NSBitmapFormatAlphaNonpremultiplied
        bytesPerRow:stride bitsPerPixel:format];
    if (!rep.bitmapData) return nil;
    memcpy(rep.bitmapData,bytes.bytes,bytes.length);
    NSImage *result = [[NSImage alloc] initWithSize:NSMakeSize(w,h)];
    [result addRepresentation:rep];
    return result;
}

@implementation VUIScreen
- (void)kitty:(NSString *)packet {
    if (![packet hasPrefix:@"G"]) return;
    NSRange sep = [packet rangeOfString:@";"];
    NSUInteger end = sep.location == NSNotFound ? packet.length : sep.location;
    NSMutableDictionary *opts = [NSMutableDictionary new];
    for (NSString *pair in [[packet substringWithRange:NSMakeRange(1,end-1)] componentsSeparatedByString:@","]) {
        if (pair.length >= 3 && [pair characterAtIndex:1]=='=') opts[[pair substringToIndex:1]] = [pair substringFromIndex:2];
    }
    if (!_payload) {
        _payload = [NSMutableString new];
        _options = opts;
    }
    if (end < packet.length) [_payload appendString:[packet substringFromIndex:end+1]];
    if (_payload.length > 12*1024*1024) { _payload = nil; _options = nil; return; }
    if ([opts[@"m"] boolValue]) return;
    NSString *data = _payload;
    _payload = nil;
    NSDictionary *flags = _options;
    _options = nil;
    NSString *action = flags[@"a"] ?: @"t";
    NSNumber *identifier = @([flags[@"i"] integerValue]);
    if ([action isEqual:@"d"]) {
        if (flags[@"i"]) {
            [_images removeObjectForKey:identifier];
            [_placements removeObjectsForKeys:[_placements allKeysForObject:identifier]];
        } else {
            [_images removeAllObjects];
            [_placements removeAllObjects];
        }
        return;
    }
    if (flags[@"t"] && ![flags[@"t"] isEqual:@"d"]) return;
    if ([action isEqual:@"T"] || [action isEqual:@"t"] || [action isEqual:@"q"]) {
        NSData *bytes = [[NSData alloc] initWithBase64EncodedString:data options:0];
        if ([flags[@"o"] isEqual:@"z"]) {
            uLongf n = 16*1024*1024;
            NSMutableData *expanded = [NSMutableData dataWithLength:n];
            if (uncompress(expanded.mutableBytes,&n,bytes.bytes,bytes.length)!=Z_OK) return;
            expanded.length = n;
            bytes = expanded;
        }
        NSImage *image = decode(flags,bytes);
        if (!image) return;
        if (![action isEqual:@"q"]) {
            NSUInteger pixels = image.size.width*image.size.height;
            for (NSNumber *key in _images) if (![key isEqual:identifier])
                pixels += _images[key].size.width*_images[key].size.height;
            if (pixels > 8*1024*1024 || (!_images[identifier] && _images.count>=64)) return;
            _images[identifier] = image;
        }
        if (self.send && identifier.integerValue && ![flags[@"q"] intValue]) {
            NSString *reply = [NSString stringWithFormat:@"\033_Gi=%@;OK\033\\",identifier];
            self.send([reply dataUsingEncoding:NSASCIIStringEncoding]);
        }
    }
    if (([action isEqual:@"T"] || [action isEqual:@"p"]) && _images[identifier] && _placements.count<256) {
        VTermPos pos;
        vterm_state_get_cursorpos(vterm_obtain_state(_vt),&pos);
        _placements[[NSString stringWithFormat:@"%d,%d",pos.row,pos.col]] = identifier;
    }
}
static int apc(VTermStringFragment frag, void *owner) {
    VUIScreen *s = (__bridge VUIScreen *)owner;
    if (frag.initial) s->_packet = [NSMutableString new];
    NSString *part = [[NSString alloc] initWithBytes:frag.str length:frag.len encoding:NSASCIIStringEncoding];
    if (!part || s->_packet.length+frag.len>65536) s->_packet = nil;
    else [s->_packet appendString:part];
    if (frag.final) {
        [s kitty:s->_packet];
        s->_packet = nil;
    }
    return 1;
}

- (NSAttributedString *)line:(int)row cols:(int)cols cells:(const VTermScreenCell *)cells {
    NSMutableAttributedString *line = [NSMutableAttributedString new];
    NSUInteger keep = 0;
    for (int col=0;col<cols;col++) {
        VTermScreenCell cell = {0};
        if (cells) cell = cells[col];
        else vterm_screen_get_cell(_screen,(VTermPos){row,col}, &cell);
        if (cell.chars[0] == UINT32_MAX) continue;
        if (_placements.count && !cells) {
            NSNumber *key = _placements[[NSString stringWithFormat:@"%d,%d",row,col]];
            NSImage *image = key ? _images[key] : nil;
            if (image) {
                NSTextAttachment *a = [NSTextAttachment new];
                a.image = image;
                CGFloat scale = MIN(1, MIN(480/image.size.width,240/image.size.height));
                a.bounds = NSMakeRect(0,0,image.size.width*scale,image.size.height*scale);
                [line appendAttributedString:[NSAttributedString attributedStringWithAttachment:a]];
                keep = line.length;
                continue;
            }
        }
        int count = 0;
        while (count<VTERM_MAX_CHARS_PER_CELL && cell.chars[count]) count++;
        NSString *text = count && !cell.attrs.conceal ?
            [[NSString alloc] initWithBytes:cell.chars length:count*4 encoding:NSUTF32LittleEndianStringEncoding] : @" ";
        NSColor *fg = ink(_screen,cell.fg), *bg = ink(_screen,cell.bg);
        if (cell.attrs.reverse) { NSColor *tmp=fg; fg=bg.alphaComponent ? bg : NSColor.blackColor; bg=tmp; }
        NSDictionary *attrs = @{
            NSFontAttributeName:[NSFont monospacedSystemFontOfSize:13 weight:cell.attrs.bold ? NSFontWeightBold : NSFontWeightRegular],
            NSForegroundColorAttributeName:fg, NSBackgroundColorAttributeName:bg,
            NSObliquenessAttributeName:@(cell.attrs.italic ? .2 : 0),
            NSUnderlineStyleAttributeName:@(cell.attrs.underline ? NSUnderlineStyleSingle : 0),
            NSStrikethroughStyleAttributeName:@(cell.attrs.strike ? NSUnderlineStyleSingle : 0)};
        [line appendAttributedString:[[NSAttributedString alloc] initWithString:text ?: @"�" attributes:attrs]];
        if (count || bg.alphaComponent) keep = line.length;
    }
    [line deleteCharactersInRange:NSMakeRange(keep,line.length-keep)];
    return line;
}

static int scroll(int cols, const VTermScreenCell *cells, void *owner) {
    VUIScreen *s = (__bridge VUIScreen *)owner;
    NSAttributedString *line = [s line:0 cols:cols cells:cells];
    [s->_history addObject:line];
    s->_bytes += line.length;
    while (s->_history.count>1000 || s->_bytes>65536) {
        s->_bytes -= s->_history.firstObject.length;
        [s->_history removeObjectAtIndex:0];
    }
    return 1;
}
static int property(VTermProp prop, VTermValue *value, void *owner) {
    VUIScreen *s = (__bridge VUIScreen *)owner;
    if (prop == VTERM_PROP_ALTSCREEN) {
        s->_alternate = value->boolean;
        [s->_placements removeAllObjects];
    }
    return 1;
}
- (instancetype)init {
    if ((self = [super init])) {
        _vt = vterm_new(24,80);
        vterm_set_utf8(_vt,1);
        _screen = vterm_obtain_screen(_vt);
        _history = [NSMutableArray new];
        _images = [NSMutableDictionary new];
        _placements = [NSMutableDictionary new];
        static const VTermStateFallbacks handlers = {.apc=apc};
        static const VTermScreenCallbacks events = {.sb_pushline=scroll,.settermprop=property};
        vterm_screen_set_callbacks(_screen,&events,(__bridge void *)self);
        vterm_screen_set_unrecognised_fallbacks(_screen,&handlers,(__bridge void *)self);
        vterm_output_set_callback(_vt,output,(__bridge void *)self);
        vterm_screen_enable_altscreen(_screen,1);
        vterm_screen_enable_reflow(_screen,true);
        vterm_screen_reset(_screen,1);
    }
    return self;
}
- (void)dealloc { if (_vt) vterm_free(_vt); }
- (NSUInteger)imageCount { return _images.count; }
- (void)resize:(int)cols rows:(int)rows {
    vterm_set_size(_vt,rows,cols);
    [self feed:nil];
}
- (void)feed:(NSData *)bytes {
    if (bytes.length) vterm_input_write(_vt,bytes.bytes,bytes.length);
    vterm_screen_flush_damage(_screen);
    int rows, cols;
    vterm_get_size(_vt,&rows,&cols);
    NSMutableAttributedString *result = [NSMutableAttributedString new];
    NSAttributedString *newline = [[NSAttributedString alloc] initWithString:@"\n"];
    if (!_alternate) for (NSAttributedString *line in _history) {
        [result appendAttributedString:line];
        [result appendAttributedString:newline];
    }
    NSUInteger keep = result.length;
    for (int i=0;i<rows;i++) @autoreleasepool {
        NSAttributedString *line = [self line:i cols:cols cells:NULL];
        [result appendAttributedString:line];
        if (line.length) keep = result.length;
        [result appendAttributedString:newline];
    }
    [result deleteCharactersInRange:NSMakeRange(keep,result.length-keep)];
    self.value = result;
}
- (BOOL)key:(NSString *)name {
    NSArray *keys = @[@"enter",@"tab",@"backspace",@"escape",@"up",@"down",@"left",@"right",
                      @"insert",@"delete",@"home",@"end",@"pageup",@"pagedown"];
    NSUInteger index = [keys indexOfObject:name.lowercaseString];
    if (index == NSNotFound) return NO;
    vterm_keyboard_key(_vt,(VTermKey)(index+1),VTERM_MOD_NONE);
    return YES;
}
- (void)paste:(NSString *)text {
    vterm_keyboard_start_paste(_vt);
    self.send([text dataUsingEncoding:NSUTF8StringEncoding]);
    vterm_keyboard_end_paste(_vt);
}
@end
