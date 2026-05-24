#include <metal_stdlib>

#include "ShaderTypes.h"

using namespace metal;

struct HitRecord {
    float distance;
    float3 position;
    float3 normal;
    float3 albedo;
    float3 emission;
    float reflectivity;
    float smoothness;
    bool hit;
};

float3 skyColor(float3 direction, constant GPUFrameUniforms& uniforms) {
    const float t = clamp(direction.y * 0.5f + 0.5f, 0.0f, 1.0f);
    return mix(uniforms.sky_bottom.xyz, uniforms.sky_top.xyz, t);
}

bool intersectSphere(float3 rayOrigin,
                     float3 rayDirection,
                     constant GPUPrimitive& primitive,
                     thread HitRecord& record) {
    const float3 center = primitive.position_radius.xyz;
    const float radius = primitive.position_radius.w;
    const float3 offset = rayOrigin - center;
    const float a = dot(rayDirection, rayDirection);
    const float b = 2.0f * dot(offset, rayDirection);
    const float c = dot(offset, offset) - radius * radius;
    const float discriminant = b * b - 4.0f * a * c;
    if (discriminant < 0.0f) {
        return false;
    }

    const float root = sqrt(discriminant);
    float t = (-b - root) / (2.0f * a);
    if (t < 0.001f) {
        t = (-b + root) / (2.0f * a);
    }
    if (t < 0.001f || t >= record.distance) {
        return false;
    }

    record.distance = t;
    record.position = rayOrigin + rayDirection * t;
    record.normal = normalize(record.position - center);
    return true;
}

bool intersectPlane(float3 rayOrigin,
                    float3 rayDirection,
                    constant GPUPrimitive& primitive,
                    thread HitRecord& record) {
    const float3 planePoint = primitive.position_radius.xyz;
    const float3 normal = normalize(primitive.size_type.xyz);
    const float denominator = dot(normal, rayDirection);
    if (fabs(denominator) < 1.0e-4f) {
        return false;
    }

    const float t = dot(planePoint - rayOrigin, normal) / denominator;
    if (t < 0.001f || t >= record.distance) {
        return false;
    }

    record.distance = t;
    record.position = rayOrigin + rayDirection * t;
    record.normal = denominator < 0.0f ? normal : -normal;
    return true;
}

bool intersectBox(float3 rayOrigin,
                  float3 rayDirection,
                  constant GPUPrimitive& primitive,
                  thread HitRecord& record) {
    const float3 center = primitive.position_radius.xyz;
    const float3 extents = primitive.size_type.xyz;
    const float3 minBound = center - extents;
    const float3 maxBound = center + extents;

    const float3 inverseDirection = 1.0f / rayDirection;
    const float3 t0 = (minBound - rayOrigin) * inverseDirection;
    const float3 t1 = (maxBound - rayOrigin) * inverseDirection;
    const float3 nearT = min(t0, t1);
    const float3 farT = max(t0, t1);

    const float tNear = max(max(nearT.x, nearT.y), nearT.z);
    const float tFar = min(min(farT.x, farT.y), farT.z);

    if (tNear > tFar || tFar < 0.001f) {
        return false;
    }

    const float t = tNear > 0.001f ? tNear : tFar;
    if (t >= record.distance) {
        return false;
    }

    const float3 position = rayOrigin + rayDirection * t;
    const float3 local = position - center;
    float3 normal = float3(0.0f);
    const float3 absLocal = abs(local);
    if (absLocal.x > absLocal.y && absLocal.x > absLocal.z) {
        normal = float3(sign(local.x), 0.0f, 0.0f);
    } else if (absLocal.y > absLocal.z) {
        normal = float3(0.0f, sign(local.y), 0.0f);
    } else {
        normal = float3(0.0f, 0.0f, sign(local.z));
    }

    record.distance = t;
    record.position = position;
    record.normal = normal;
    return true;
}

HitRecord traceScene(float3 rayOrigin,
                     float3 rayDirection,
                     constant GPUPrimitive* primitives,
                     constant GPUFrameUniforms& uniforms) {
    HitRecord record;
    record.distance = 1.0e6f;
    record.position = float3(0.0f);
    record.normal = float3(0.0f, 1.0f, 0.0f);
    record.albedo = float3(0.0f);
    record.emission = float3(0.0f);
    record.reflectivity = 0.0f;
    record.smoothness = 0.0f;
    record.hit = false;

    for (uint index = 0; index < uniforms.counts.z; ++index) {
        constant GPUPrimitive& primitive = primitives[index];
        bool didHit = false;
        const uint type = static_cast<uint>(primitive.size_type.w + 0.5f);
        if (type == PRIMITIVE_SPHERE) {
            didHit = intersectSphere(rayOrigin, rayDirection, primitive, record);
        } else if (type == PRIMITIVE_PLANE) {
            didHit = intersectPlane(rayOrigin, rayDirection, primitive, record);
        } else if (type == PRIMITIVE_BOX) {
            didHit = intersectBox(rayOrigin, rayDirection, primitive, record);
        }

        if (didHit) {
            record.albedo = primitive.albedo_reflectivity.xyz;
            record.reflectivity = primitive.albedo_reflectivity.w;
            record.emission = primitive.emission_smoothness.xyz;
            record.smoothness = primitive.emission_smoothness.w;
            record.hit = true;
        }
    }

    return record;
}

float shadowVisibility(float3 point,
                       float3 normal,
                       float3 lightDirection,
                       float maxDistance,
                       constant GPUPrimitive* primitives,
                       constant GPUFrameUniforms& uniforms) {
    const float3 origin = point + normal * 0.01f;
    HitRecord shadowHit = traceScene(origin, lightDirection, primitives, uniforms);
    if (!shadowHit.hit) {
        return 1.0f;
    }
    return shadowHit.distance >= maxDistance ? 1.0f : 0.0f;
}

float3 evaluateLighting(thread const HitRecord& hit,
                        float3 viewDirection,
                        constant GPUPrimitive* primitives,
                        constant GPUFrameUniforms& uniforms) {
    float3 lightVector = uniforms.light.position_intensity.xyz - hit.position;
    float lightDistance = length(lightVector);
    float attenuation = 1.0f;
    float3 lightDirection = float3(0.0f, -1.0f, 0.0f);

    const uint lightType = static_cast<uint>(uniforms.light.color_type.w + 0.5f);
    if (lightType == LIGHT_POINT) {
        lightDirection = normalize(lightVector);
        attenuation = uniforms.light.position_intensity.w / (1.0f + lightDistance * lightDistance * 0.12f);
    } else {
        lightDirection = normalize(-uniforms.light.direction_padding.xyz);
        lightDistance = 1.0e5f;
        attenuation = uniforms.light.position_intensity.w * 0.12f;
    }

    const float visibility = shadowVisibility(hit.position, hit.normal, lightDirection, lightDistance, primitives, uniforms);
    const float diffuseFactor = max(dot(hit.normal, lightDirection), 0.0f);
    const float3 halfVector = normalize(lightDirection + viewDirection);
    const float specularFactor = pow(max(dot(hit.normal, halfVector), 0.0f), mix(8.0f, 120.0f, hit.smoothness));

    const float3 lightColor = uniforms.light.color_type.xyz;
    const float3 diffuse = hit.albedo * diffuseFactor;
    const float3 specular = mix(hit.albedo * 0.06f, float3(1.0f), hit.reflectivity) * specularFactor;
    const float3 ambient = hit.albedo * 0.05f;
    return ambient + (diffuse + specular) * attenuation * visibility * lightColor;
}

kernel void rayTraceKernel(texture2d<float, access::write> outputTexture [[texture(0)]],
                           constant GPUFrameUniforms& uniforms [[buffer(0)]],
                           constant GPUPrimitive* primitives [[buffer(1)]],
                           uint2 gid [[thread_position_in_grid]]) {
    if (gid.x >= uniforms.counts.x || gid.y >= uniforms.counts.y) {
        return;
    }

    const float2 resolution = float2(uniforms.counts.x, uniforms.counts.y);
    const float2 uv = ((float2(gid) + 0.5f) / resolution) * 2.0f - 1.0f;
    const float aspect = uniforms.params.y;
    const float focalLength = 1.0f / tan(uniforms.params.z * 0.5f);

    float3 rayDirection = normalize(
        uniforms.camera.forward.xyz * focalLength +
        uniforms.camera.right.xyz * uv.x * aspect +
        uniforms.camera.up.xyz * -uv.y
    );
    float3 rayOrigin = uniforms.camera.position.xyz;

    float3 accumulated = float3(0.0f);
    float3 throughput = float3(1.0f);

    for (uint bounce = 0; bounce < uniforms.counts.w; ++bounce) {
        HitRecord hit = traceScene(rayOrigin, rayDirection, primitives, uniforms);
        if (!hit.hit) {
            accumulated += throughput * skyColor(rayDirection, uniforms);
            break;
        }

        const float3 viewDirection = normalize(-rayDirection);
        const float3 localLighting = evaluateLighting(hit, viewDirection, primitives, uniforms) + hit.emission;
        const float fresnel = hit.reflectivity + (1.0f - hit.reflectivity) * pow(1.0f - max(dot(viewDirection, hit.normal), 0.0f), 5.0f);
        const float reflectionWeight = clamp(fresnel, 0.0f, 1.0f);

        accumulated += throughput * localLighting * (1.0f - reflectionWeight);
        throughput *= mix(hit.albedo, float3(1.0f), 0.75f) * reflectionWeight;

        rayOrigin = hit.position + hit.normal * 0.01f;
        rayDirection = reflect(rayDirection, hit.normal);
    }

    const float3 color = 1.0f - exp(-accumulated * uniforms.params.w);
    outputTexture.write(float4(color, 1.0f), gid);
}
