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
    CGFloat _scale;
    NSDictionary *_geometry, *_texture;
}
- (NSString *)render:(NSString *)source {
    if (NSIsEmptyRect(self.bounds)) return nil;
    if (!_device) {
        _device = MTLCreateSystemDefaultDevice();
        _queue = [_device newCommandQueue];
    }
    if (!_queue) return @"Metal unavailable";
    NSDictionary *styles = host.styles[self.identifier];
    NSString *mesh = styles[@"mesh"], *image = styles[@"texture"];
    NSDictionary *geometry = mesh ? host.resources[mesh] : nil;
    NSDictionary *texture = image ? host.resources[image] : nil;
    NSData *vertices = geometry[@"vertices"];
    if (mesh && !vertices) return @"missing vertex buffer";
    if (image && !texture[@"pixels"] && !texture[@"sampled"]) return @"missing texture";
    if (mesh) source = image ? @"textured" : @"triangles";
    CGFloat scale = self.window.backingScaleFactor ?: 1;
    if (![_source isEqual:source]) {
        NSError *error = nil;
        NSString *vertex = @"#include <metal_stdlib>\nusing namespace metal;\n"
            "struct Pixel {float4 position [[position]];float2 uv;};\n"
            "vertex Pixel surface(uint i [[vertex_id]]) {"
            "float2 uv=float2((i<<1)&2,i&2);return {float4(uv*float2(2,-2)+float2(-1,1),0,1),uv};}\n";
        if (mesh) {
            vertex = @"#include <metal_stdlib>\nusing namespace metal;\n"
                "struct Vertex {packed_ushort2 xy,uv; packed_uchar4 rgba;};"
                "struct Pixel {float4 position [[position]];float2 uv;float4 color;};"
                "vertex Pixel surface(device const Vertex *p [[buffer(0)]],uint i [[vertex_id]]) {"
                "float2 xy=float2(p[i].xy)/65535.0; return {float4(xy*float2(2,-2)+float2(-1,1),0,1),"
                "float2(p[i].uv)/65535.0,float4(p[i].rgba)/255.0};}";
            vertex = [vertex stringByAppendingString:image ?
                @"fragment float4 paint(Pixel p [[stage_in]],texture2d<float> tex [[texture(0)]]){"
                 "constexpr sampler s(coord::normalized, address::clamp_to_edge,filter::linear);return p.color*tex.sample(s,p.uv);}"
                : @"fragment float4 paint(Pixel p [[stage_in]]){return p.color;}"];
        }
        id<MTLLibrary> lib = [_device newLibraryWithSource:(mesh ? vertex : [vertex stringByAppendingString:source])
                                                   options:nil error:&error];
        if (!lib) return error.localizedDescription ?: @"invalid Metal shader";
        MTLRenderPipelineDescriptor *desc = [MTLRenderPipelineDescriptor new];
        desc.vertexFunction = [lib newFunctionWithName:@"surface"];
        desc.fragmentFunction = [lib newFunctionWithName:@"paint"];
        if (!desc.fragmentFunction) return @"expected fragment function paint";
        desc.colorAttachments[0].pixelFormat = MTLPixelFormatRGBA8Unorm;
        if (mesh) {
            MTLRenderPipelineColorAttachmentDescriptor *a = desc.colorAttachments[0];
            a.blendingEnabled = YES;
            a.sourceRGBBlendFactor = MTLBlendFactorSourceAlpha;
            a.sourceAlphaBlendFactor = MTLBlendFactorOne;
            a.destinationRGBBlendFactor = a.destinationAlphaBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
        }
        id<MTLRenderPipelineState> candidate = [_device newRenderPipelineStateWithDescriptor:desc error:&error];
        if (!candidate) return error.localizedDescription ?: @"invalid Metal pipeline";
        _pipeline = candidate;
        _source = source;
        _size = NSZeroSize;
    } else if (NSEqualSizes(_size,self.bounds.size) && _geometry == geometry && _texture == texture && _scale == scale) return nil;
    id<MTLBuffer> buffer = nil;
    id<MTLTexture> sampled = texture[@"sampled"];
    if (sampled && sampled.device != _device) return @"texture belongs to another device";
    if (vertices) {
        buffer = [_device newBufferWithBytes:vertices.bytes length:vertices.length options:MTLResourceStorageModeShared];
        if (!buffer) return @"mesh allocation failed";
    }
    if (texture && !sampled) {
        NSUInteger tw = [texture[@"w"] unsignedIntegerValue], th = [texture[@"h"] unsignedIntegerValue];
        MTLTextureDescriptor *d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm
                                                                                    width:tw height:th mipmapped:NO];
        d.usage = MTLTextureUsageShaderRead;
        d.storageMode = MTLStorageModeShared;
        sampled = [_device newTextureWithDescriptor:d];
        if (!sampled) return @"texture allocation failed";
        [sampled replaceRegion:MTLRegionMake2D(0,0,tw,th) mipmapLevel:0 withBytes:[texture[@"pixels"] bytes] bytesPerRow:tw*4];
    }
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
    if (buffer) [encoder setVertexBuffer:buffer offset:0 atIndex:0];
    if (sampled) [encoder setFragmentTexture:sampled atIndex:0];
    [encoder drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:(mesh ? vertices.length/12 : 3)];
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
    _scale = scale;
    _geometry = geometry;
    _texture = texture;
    rep.size = _size;
    self.image = [[NSImage alloc] initWithSize:_size];
    [self.image addRepresentation:rep];
    return nil;
}
@end
