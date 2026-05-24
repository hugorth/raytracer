#pragma once

#ifdef __METAL_VERSION__
#include <metal_stdlib>
using namespace metal;
#define RT_FLOAT4 float4
#define RT_UINT4 uint4
#else
#include <cstdint>
#include <simd/simd.h>
#define RT_FLOAT4 simd_float4
#define RT_UINT4 simd_uint4
#endif

#define PRIMITIVE_SPHERE 0u
#define PRIMITIVE_PLANE 1u
#define PRIMITIVE_BOX 2u

#define LIGHT_POINT 0u
#define LIGHT_DIRECTIONAL 1u

struct GPUPrimitive {
    RT_FLOAT4 position_radius;
    RT_FLOAT4 size_type;
    RT_FLOAT4 albedo_reflectivity;
    RT_FLOAT4 emission_smoothness;
};

struct GPUCamera {
    RT_FLOAT4 position;
    RT_FLOAT4 forward;
    RT_FLOAT4 right;
    RT_FLOAT4 up;
};

struct GPULight {
    RT_FLOAT4 position_intensity;
    RT_FLOAT4 color_type;
    RT_FLOAT4 direction_padding;
};

struct GPUFrameUniforms {
    RT_UINT4 counts;
    RT_FLOAT4 params;
    GPUCamera camera;
    GPULight light;
    RT_FLOAT4 sky_top;
    RT_FLOAT4 sky_bottom;
};
