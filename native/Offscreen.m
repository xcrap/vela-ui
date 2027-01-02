#ifdef VELA_PACKAGE_UI
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <simd/simd.h>

// All operations run synchronously on the Vela thread. A frame's contents
// become readable only after the GPU has completed the render pass.
typedef struct { vector_float4 rect; uint32_t rgb; } Solid;
static id<MTLCommandQueue> queue;
static id<MTLRenderPipelineState> pipeline;
static id<MTLBuffer> instances, pixels;
static id<MTLTexture> target;
static NSUInteger pitch, count, capacity;
static Solid *solids;
static uint64_t generation;
static bool ready;
static id<MTLSharedEvent> fence;
static uint64_t serial;

static bool setup(void) {
    if (pipeline) return true;
    id<MTLDevice> device = MTLCreateSystemDefaultDevice();
    queue = [device newCommandQueue];
    if (!queue) return false;
    if (@available(macOS 12.0, *)) fence = [device newSharedEvent];
    NSString *source =
        @"#include <metal_stdlib>\nusing namespace metal;\n"
         "struct Solid { float4 rect; uint rgb; };"
         "struct Out { float4 p [[position]]; half4 color [[flat]]; };"
         "vertex Out rectVertex(uint i [[vertex_id]], uint k [[instance_id]],"
         "device const Solid *items [[buffer(0)]], constant float2 &scale [[buffer(1)]]) {"
         "  Solid s=items[k]; float2 corner=float2(i&1,i>>1);"
         "  float2 xy=s.rect.xy+s.rect.zw*corner;"
         "  Out out; out.p=float4(xy*scale+float2(-1,1),0,1);"
         "  out.color=half4(half3(uint3(s.rgb>>16,s.rgb>>8,s.rgb)&255u)/255.h,1); return out;"
         "}"
         "fragment half4 paint(Out in [[stage_in]]) { return in.color; }";
    NSError *error = nil;
    id<MTLLibrary> library = [device newLibraryWithSource:source options:nil error:&error];
    if (!library) { NSLog(@"Metal library: %@",error); return false; }
    MTLRenderPipelineDescriptor *desc = [MTLRenderPipelineDescriptor new];
    desc.vertexFunction = [library newFunctionWithName:@"rectVertex"];
    desc.fragmentFunction = [library newFunctionWithName:@"paint"];
    desc.colorAttachments[0].pixelFormat = MTLPixelFormatRGBA8Unorm;
    pipeline = [device newRenderPipelineStateWithDescriptor:desc error:&error];
    if (!pipeline) NSLog(@"Metal pipeline: %@",error);
    return pipeline != nil;
}

uint64_t vx_ext_uiTarget(uint64_t width, uint64_t height, uint64_t slots) {
    @autoreleasepool {
        if (target || !width || width>8192 || !height || height>8192 ||
            !slots || slots>1048576 || !setup()) return 0;
        id<MTLDevice> device = queue.device;
        MTLTextureDescriptor *desc = [MTLTextureDescriptor
            texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm
            width:width height:height mipmapped:NO];
        desc.storageMode = MTLStorageModeShared;
        desc.usage = MTLTextureUsageRenderTarget;
        NSUInteger align = [device minimumLinearTextureAlignmentForPixelFormat:desc.pixelFormat];
        if (!align) return 0;
        pitch = ((width*4 + align-1)/align)*align;
        id<MTLBuffer> bytes = [device newBufferWithLength:pitch*height options:MTLResourceStorageModeShared];
        id<MTLBuffer> quads = [device newBufferWithLength:slots*sizeof(Solid) options:MTLResourceStorageModeShared];
        if (!bytes || !quads) return 0;
        target = [bytes newTextureWithDescriptor:desc offset:0 bytesPerRow:pitch];
        if (!target) return 0;
        pixels = bytes;
        instances = quads;
        capacity = slots;
        solids = quads.contents;
        ready = false;
        count = 0;
        return ++generation;
    }
}

uint64_t vx_ext_uiSolid(uint64_t g, uint64_t x, uint64_t y, uint64_t w, uint64_t h, uint64_t rgb) {
    if (g!=generation || !solids || count==capacity || !w || !h ||
        x>8192 || y>8192 || w>8192 || h>8192 || rgb>0xffffff) return 0;
    solids[count++] = (Solid){ {x,y,w,h}, (uint32_t)rgb };
    ready = false;
    return 1;
}

uint64_t vx_ext_uiRender(uint64_t g) {
    @autoreleasepool {
        if (!target || g!=generation) return 0;
        ready = false;
        MTLRenderPassDescriptor *pass = [MTLRenderPassDescriptor renderPassDescriptor];
        pass.colorAttachments[0].texture = target;
        pass.colorAttachments[0].loadAction = MTLLoadActionClear;
        pass.colorAttachments[0].clearColor = MTLClearColorMake(0,0,0,1);
        pass.colorAttachments[0].storeAction = MTLStoreActionStore;
        id<MTLCommandBuffer> command = [queue commandBuffer];
        id<MTLRenderCommandEncoder> encoder = [command renderCommandEncoderWithDescriptor:pass];
        if (!encoder) return 0;
        vector_float2 scale = {2.f/target.width,-2.f/target.height};
        [encoder setRenderPipelineState:pipeline];
        [encoder setVertexBuffer:instances offset:0 atIndex:0];
        [encoder setVertexBytes:&scale length:sizeof(scale) atIndex:1];
        if (count) [encoder drawPrimitives:MTLPrimitiveTypeTriangleStrip vertexStart:0 vertexCount:4 instanceCount:count];
        [encoder endEncoding];
        // The last GPU operation signals CPU visibility of the completed
        // render target. Avoid waiting for the driver's completion callback
        // on unified-memory devices. Fall back on older systems and errors.
        if (fence) [command encodeSignalEvent:fence value:++serial];
        [command commit];
        if (@available(macOS 12.0, *)) {
            if (fence) ready = [fence waitUntilSignaledValue:serial timeoutMS:100];
        }
        if (!ready) {
            [command waitUntilCompleted];
            ready = command.status==MTLCommandBufferStatusCompleted;
        }
        count = 0;
        return ready;
    }
}

uint64_t vx_ext_uiPixel(uint64_t g, uint64_t x, uint64_t y) {
    if (g!=generation || !ready || x>=target.width || y>=target.height) return UINT64_MAX;
    uint8_t *p = (uint8_t *)pixels.contents + y*pitch + 4*x;
    return (p[0]<<16) | (p[1]<<8) | p[2];
}

uint64_t vx_ext_uiPixels(uint64_t g, const char *path, uint64_t append) {
    if (g!=generation || !ready || !path || !*path) return 0;
    FILE *f = fopen(path, append ? "ab" : "wb");
    if (!f) return 0;
    const uint8_t *p = pixels.contents;
    NSUInteger bytes = 4*target.width, height = target.height;
    bool ok = true;
    for (NSUInteger i=0; i<height && ok; ++i)
        ok = fwrite(p+i*pitch,1,bytes,f)==bytes;
    return fclose(f)==0 && ok;
}

uint64_t vx_ext_uiTargetEnd(uint64_t g) {
    if (g!=generation || !target) return 0;
    ready = false;
    solids = NULL;
    target = nil;
    pixels = instances = nil;
    return 1;
}
#endif
