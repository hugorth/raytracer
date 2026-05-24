#pragma once

#import <MetalKit/MetalKit.h>

#include "Scene.h"

namespace rt {

class Renderer {
public:
    explicit Renderer(MTKView* view);
    ~Renderer();

    Renderer(const Renderer&) = delete;
    Renderer& operator=(const Renderer&) = delete;

    [[nodiscard]] bool isReady() const;
    [[nodiscard]] NSString* lastError() const;
    void drawableSizeWillChange(CGSize size);
    void draw(MTKView* view, const SceneState& scene, float timeSeconds);

private:
    void buildPipeline();
    void uploadFrameData(const SceneState& scene, CGSize drawableSize, float timeSeconds);

    static constexpr std::size_t kMaxPrimitives = 128;

    id<MTLDevice> _device = nil;
    id<MTLCommandQueue> _commandQueue = nil;
    id<MTLLibrary> _library = nil;
    id<MTLComputePipelineState> _pipelineState = nil;
    id<MTLBuffer> _uniformBuffer = nil;
    id<MTLBuffer> _primitiveBuffer = nil;
    NSString* _lastError = nil;
};

}  // namespace rt
