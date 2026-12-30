#import "Host.h"
#import <Metal/Metal.h>

// Opt-in offscreen surface. Recompile only on a source change. The same
// texture is captured during replay, independent of CAMetalLayer drawables.
@implementation VUIShader {
    id<MTLDevice> _device;
    id<MTLCommandQueue> _queue;
    id<MTLRenderPipelineState> _pipeline;
    NSString *_source;
    NSSize _size;
}
- (NSString *)render:(NSString *)source {
    if (NSIsEmptyRect(self.bounds)) return nil;
    if (!_device) {
        _device = MTLCreateSystemDefaultDevice();
        _queue = [_device newCommandQueue];
    }
    if (!_queue) return @"Metal unavailable";
    if (![_source isEqual:source]) {
        NSError *error = nil;
        NSString *vertex = @"#include <metal_stdlib>\nusing namespace metal;\n"
            "struct Pixel {float4 position [[position]];float2 uv;};\n"
            "vertex Pixel surface(uint i [[vertex_id]]) {"
            "float2 uv=float2((i<<1)&2,i&2);return {float4(uv*float2(2,-2)+float2(-1,1),0,1),uv};}\n";
        id<MTLLibrary> lib = [_device newLibraryWithSource:[vertex stringByAppendingString:source]
                                                   options:nil error:&error];
        if (!lib) return error.localizedDescription ?: @"invalid Metal shader";
        MTLRenderPipelineDescriptor *desc = [MTLRenderPipelineDescriptor new];
        desc.vertexFunction = [lib newFunctionWithName:@"surface"];
        desc.fragmentFunction = [lib newFunctionWithName:@"paint"];
        if (!desc.fragmentFunction) return @"expected fragment function paint";
        desc.colorAttachments[0].pixelFormat = MTLPixelFormatRGBA8Unorm;
        id<MTLRenderPipelineState> candidate = [_device newRenderPipelineStateWithDescriptor:desc error:&error];
        if (!candidate) return error.localizedDescription ?: @"invalid Metal pipeline";
        _pipeline = candidate;
        _source = source;
    } else if (NSEqualSizes(_size,self.bounds.size)) return nil;
    CGFloat scale = self.window.backingScaleFactor ?: 1;
    NSUInteger w = ceil(self.bounds.size.width*scale), h = ceil(self.bounds.size.height*scale);
    if (!w || !h || w > 8192 || h > 8192 || w*h > 16777216) return @"shader surface too large";
    MTLTextureDescriptor *desc = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm
                                                                                  width:w height:h mipmapped:NO];
    desc.storageMode = MTLStorageModeShared;
    desc.usage = MTLTextureUsageRenderTarget;
    id<MTLTexture> tex = [_device newTextureWithDescriptor:desc];
    if (!tex) return @"surface allocation failed";
    MTLRenderPassDescriptor *pass = [MTLRenderPassDescriptor renderPassDescriptor];
    pass.colorAttachments[0].texture = tex;
    pass.colorAttachments[0].loadAction = MTLLoadActionClear;
    pass.colorAttachments[0].storeAction = MTLStoreActionStore;
    id<MTLCommandBuffer> commands = [_queue commandBuffer];
    id<MTLRenderCommandEncoder> encoder = [commands renderCommandEncoderWithDescriptor:pass];
    [encoder setRenderPipelineState:_pipeline];
    [encoder drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
    [encoder endEncoding];
    [commands commit];
    [commands waitUntilCompleted];
    if (commands.status != MTLCommandBufferStatusCompleted) return @"Metal render failed";
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:w pixelsHigh:h
        bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace
        bytesPerRow:w*4 bitsPerPixel:32];
    if (!rep) return @"surface readback failed";
    [tex getBytes:rep.bitmapData bytesPerRow:w*4 fromRegion:MTLRegionMake2D(0,0,w,h) mipmapLevel:0];
    _size = self.bounds.size;
    rep.size = _size;
    self.image = [[NSImage alloc] initWithSize:_size];
    [self.image addRepresentation:rep];
    return nil;
}
@end
