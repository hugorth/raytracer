#import "Renderer.h"

#include "ShaderTypes.h"

#import <Foundation/Foundation.h>
#import <Metal/Metal.h>

#include <algorithm>
#include <cmath>

namespace rt {

namespace {

float radians(float degrees) {
    return degrees * 0.01745329251994329577f;
}

simd_float3 cameraPosition(const Camera& camera) {
    const float cosPitch = std::cos(camera.pitch);
    const float sinPitch = std::sin(camera.pitch);
    const float sinYaw = std::sin(camera.yaw);
    const float cosYaw = std::cos(camera.yaw);

    return camera.target + simd_make_float3(
        camera.distance * cosPitch * sinYaw,
        camera.distance * sinPitch,
        camera.distance * cosPitch * cosYaw
    );
}

simd_float3 safeNormalize(simd_float3 value, simd_float3 fallback) {
    const float length = simd_length(value);
    if (length < 1.0e-4f) {
        return fallback;
    }
    return value / length;
}

GPUPrimitive makeGPUPrimitive(const Primitive& primitive) {
    GPUPrimitive gpu {};
    gpu.position_radius = simd_make_float4(
        primitive.position.x,
        primitive.position.y,
        primitive.position.z,
        primitive.radius
    );

    switch (primitive.type) {
        case PrimitiveType::Sphere:
            gpu.size_type = simd_make_float4(0.0f, 0.0f, 0.0f, static_cast<float>(PRIMITIVE_SPHERE));
            break;
        case PrimitiveType::Plane:
            gpu.size_type = simd_make_float4(
                primitive.planeNormal.x,
                primitive.planeNormal.y,
                primitive.planeNormal.z,
                static_cast<float>(PRIMITIVE_PLANE)
            );
            break;
        case PrimitiveType::Box:
            gpu.size_type = simd_make_float4(
                primitive.size.x,
                primitive.size.y,
                primitive.size.z,
                static_cast<float>(PRIMITIVE_BOX)
            );
            break;
    }

    gpu.albedo_reflectivity = simd_make_float4(
        primitive.material.color.x,
        primitive.material.color.y,
        primitive.material.color.z,
        primitive.material.reflectivity
    );
    gpu.emission_smoothness = simd_make_float4(
        primitive.material.emission.x,
        primitive.material.emission.y,
        primitive.material.emission.z,
        primitive.material.smoothness
    );

    return gpu;
}

}  // namespace

Renderer::Renderer(MTKView* view)
    : _device(view.device),
      _commandQueue([_device newCommandQueue]),
      _uniformBuffer([_device newBufferWithLength:sizeof(GPUFrameUniforms)
                                          options:MTLResourceStorageModeShared]),
      _primitiveBuffer([_device newBufferWithLength:sizeof(GPUPrimitive) * kMaxPrimitives
                                            options:MTLResourceStorageModeShared]) {
    buildPipeline();
}

Renderer::~Renderer() = default;

bool Renderer::isReady() const {
    return _pipelineState != nil;
}

NSString* Renderer::lastError() const {
    return _lastError;
}

void Renderer::drawableSizeWillChange(CGSize) {
}

void Renderer::buildPipeline() {
    NSString* shaderPath = [[NSBundle mainBundle] pathForResource:@"RayTracer" ofType:@"metal"];
    NSString* shaderTypesPath = [[NSBundle mainBundle] pathForResource:@"ShaderTypes" ofType:@"h"];
    NSError* error = nil;

    if (shaderPath == nil || shaderTypesPath == nil) {
        _lastError = @"Impossible de trouver les ressources shader dans le bundle.";
        NSLog(@"%@", _lastError);
        return;
    }

    NSString* source = [NSString stringWithContentsOfFile:shaderPath
                                                 encoding:NSUTF8StringEncoding
                                                    error:&error];
    if (source == nil) {
        _lastError = error.localizedDescription != nil ? error.localizedDescription
                                                       : @"Lecture du shader impossible.";
        NSLog(@"%@", _lastError);
        return;
    }

    NSString* shaderTypes = [NSString stringWithContentsOfFile:shaderTypesPath
                                                      encoding:NSUTF8StringEncoding
                                                         error:&error];
    if (shaderTypes == nil) {
        _lastError = error.localizedDescription != nil ? error.localizedDescription
                                                       : @"Lecture de ShaderTypes.h impossible.";
        NSLog(@"%@", _lastError);
        return;
    }

    source = [source stringByReplacingOccurrencesOfString:@"#include \"ShaderTypes.h\"\n" withString:@""];
    source = [NSString stringWithFormat:@"%@\n%@", shaderTypes, source];

    _library = [_device newLibraryWithSource:source options:nil error:&error];
    if (_library == nil) {
        _lastError = error.localizedDescription != nil ? error.localizedDescription
                                                       : @"Compilation du shader impossible.";
        NSLog(@"%@", _lastError);
        return;
    }

    id<MTLFunction> function = [_library newFunctionWithName:@"rayTraceKernel"];
    if (function == nil) {
        _lastError = @"La fonction rayTraceKernel est introuvable.";
        NSLog(@"%@", _lastError);
        return;
    }

    _pipelineState = [_device newComputePipelineStateWithFunction:function error:&error];
    if (_pipelineState == nil) {
        _lastError = error.localizedDescription != nil ? error.localizedDescription
                                                       : @"Creation du pipeline Metal impossible.";
        NSLog(@"%@", _lastError);
        return;
    }
}

void Renderer::uploadFrameData(const SceneState& scene, CGSize drawableSize, float timeSeconds) {
    const std::size_t primitiveCount = std::min(scene.primitives.size(), kMaxPrimitives);

    auto* gpuPrimitives = static_cast<GPUPrimitive*>(_primitiveBuffer.contents);
    for (std::size_t index = 0; index < primitiveCount; ++index) {
        gpuPrimitives[index] = makeGPUPrimitive(scene.primitives[index]);
    }

    const simd_float3 eye = cameraPosition(scene.camera);
    const simd_float3 forward = safeNormalize(scene.camera.target - eye, simd_make_float3(0.0f, 0.0f, -1.0f));
    const simd_float3 right = safeNormalize(
        simd_cross(forward, simd_make_float3(0.0f, 1.0f, 0.0f)),
        simd_make_float3(1.0f, 0.0f, 0.0f)
    );
    const simd_float3 up = safeNormalize(simd_cross(right, forward), simd_make_float3(0.0f, 1.0f, 0.0f));

    auto* uniforms = static_cast<GPUFrameUniforms*>(_uniformBuffer.contents);
    uniforms->counts = simd_make_uint4(
        static_cast<unsigned int>(drawableSize.width),
        static_cast<unsigned int>(drawableSize.height),
        static_cast<unsigned int>(primitiveCount),
        std::max(1u, scene.maxBounces)
    );
    uniforms->params = simd_make_float4(
        timeSeconds,
        drawableSize.height > 0.0 ? static_cast<float>(drawableSize.width / drawableSize.height) : 1.0f,
        radians(scene.camera.verticalFovDegrees),
        scene.exposure
    );
    uniforms->camera.position = simd_make_float4(eye.x, eye.y, eye.z, 1.0f);
    uniforms->camera.forward = simd_make_float4(forward.x, forward.y, forward.z, 0.0f);
    uniforms->camera.right = simd_make_float4(right.x, right.y, right.z, 0.0f);
    uniforms->camera.up = simd_make_float4(up.x, up.y, up.z, 0.0f);

    uniforms->light.position_intensity = simd_make_float4(
        scene.light.position.x,
        scene.light.position.y,
        scene.light.position.z,
        scene.light.intensity
    );
    uniforms->light.color_type = simd_make_float4(
        scene.light.color.x,
        scene.light.color.y,
        scene.light.color.z,
        scene.light.type == LightType::Point ? static_cast<float>(LIGHT_POINT)
                                             : static_cast<float>(LIGHT_DIRECTIONAL)
    );
    const simd_float3 direction = safeNormalize(scene.light.direction, simd_make_float3(0.0f, -1.0f, 0.0f));
    uniforms->light.direction_padding = simd_make_float4(direction.x, direction.y, direction.z, 0.0f);
    uniforms->sky_top = simd_make_float4(scene.skyTop.x, scene.skyTop.y, scene.skyTop.z, 1.0f);
    uniforms->sky_bottom = simd_make_float4(scene.skyBottom.x, scene.skyBottom.y, scene.skyBottom.z, 1.0f);
}

void Renderer::draw(MTKView* view, const SceneState& scene, float timeSeconds) {
    if (_pipelineState == nil || view.currentDrawable == nil) {
        return;
    }

    uploadFrameData(scene, view.drawableSize, timeSeconds);

    id<MTLCommandBuffer> commandBuffer = [_commandQueue commandBuffer];
    id<MTLComputeCommandEncoder> encoder = [commandBuffer computeCommandEncoder];

    [encoder setComputePipelineState:_pipelineState];
    [encoder setTexture:view.currentDrawable.texture atIndex:0];
    [encoder setBuffer:_uniformBuffer offset:0 atIndex:0];
    [encoder setBuffer:_primitiveBuffer offset:0 atIndex:1];

    const NSUInteger threadWidth = 8;
    const NSUInteger threadHeight = 8;
    MTLSize threadsPerGroup = MTLSizeMake(threadWidth, threadHeight, 1);
    MTLSize threadgroups = MTLSizeMake(
        (static_cast<NSUInteger>(view.drawableSize.width) + threadWidth - 1) / threadWidth,
        (static_cast<NSUInteger>(view.drawableSize.height) + threadHeight - 1) / threadHeight,
        1
    );

    [encoder dispatchThreadgroups:threadgroups threadsPerThreadgroup:threadsPerGroup];
    [encoder endEncoding];

    [commandBuffer presentDrawable:view.currentDrawable];
    [commandBuffer commit];
}

}  // namespace rt
