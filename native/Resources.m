#import "Host.h"

static void invalidate(NSString *name) {
    for (NSString *key in host.styles) {
        NSDictionary *s = host.styles[key];
        if ([s[@"mesh"] isEqual:name] || [s[@"texture"] isEqual:name]) [host.patches removeObjectForKey:key];
    }
}
vx_result vx_ext_uiUpload(const char *key, uint64_t w, uint64_t h, const uint8_t *bytes, uint64_t count) {
    @autoreleasepool {
        if (!host || !*key || !count || count > 64*1024*1024) return vx_error("invalid resource");
        NSString *name = @(key);
        if (!w && !h) {
            if (count%36) return vx_error("incomplete triangle");
            host.resources[name] = @{@"vertices":[NSData dataWithBytes:bytes length:count]};
        } else {
            if (!w || !h || w>8192 || h>8192 || w*h*4!=count) return vx_error("invalid image dimensions");
            NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:w pixelsHigh:h
                bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace
                bitmapFormat:NSBitmapFormatAlphaNonpremultiplied bytesPerRow:w*4 bitsPerPixel:32];
            if (!rep) return vx_error("image allocation failed");
            memcpy(rep.bitmapData,bytes,count);
            NSImage *image = [[NSImage alloc] initWithSize:NSMakeSize(w,h)];
            [image addRepresentation:rep];
            host.resources[name] = @{@"pixels":[NSData dataWithBytes:bytes length:count],@"w":@(w),@"h":@(h),@"image":image};
        }
        invalidate(name);
        return vx_ok("",0);
    }
}
vx_result VUIResource(NSString *op, NSString *key, NSString *value) {
    if ([op isEqual:@"resource.release"]) {
        if (!host.resources[key]) return vx_error("unknown resource");
        [host.resources removeObjectForKey:key];
        invalidate(key);
        return vx_ok("",0);
    }
    if ([op isEqual:@"symbols"]) {
        for (NSString *name in [value componentsSeparatedByString:@"\n"]) {
            NSImage *image = [NSImage imageWithSystemSymbolName:name accessibilityDescription:nil];
            if (!image) return vx_error("unknown symbol");
            host.symbols[name] = image;
        }
        return vx_ok("",0);
    }
    VUIShader *shader = (VUIShader *)host.views[key];
    if (![shader isKindOfClass:VUIShader.class] || host.styles[key][@"mesh"]) return vx_error("unknown shader");
    if ([op isEqual:@"shader.status"]) return VUIString(shader.diagnostic ?: @"ready");
    if (![op isEqual:@"shader.reload"]) return vx_error("unknown shader operation");
    shader.diagnostic = [shader render:value];
    if (shader.diagnostic) return vx_error(shader.diagnostic.UTF8String);
    [host.patches removeObjectForKey:key];
    return vx_ok("",0);
}
