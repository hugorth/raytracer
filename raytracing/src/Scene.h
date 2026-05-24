#pragma once

#include <simd/simd.h>

#include <cstddef>
#include <string>
#include <vector>

namespace rt {

enum class PrimitiveType {
    Sphere = 0,
    Plane = 1,
    Box = 2,
};

enum class LightType {
    Point = 0,
    Directional = 1,
};

struct Material {
    simd_float3 color {0.8f, 0.8f, 0.8f};
    float reflectivity = 0.3f;
    float smoothness = 0.8f;
    simd_float3 emission {0.0f, 0.0f, 0.0f};
};

struct Primitive {
    PrimitiveType type = PrimitiveType::Sphere;
    std::string name;
    simd_float3 position {0.0f, 0.0f, 0.0f};
    float radius = 1.0f;
    simd_float3 size {1.0f, 1.0f, 1.0f};
    simd_float3 planeNormal {0.0f, 1.0f, 0.0f};
    Material material;
};

struct Light {
    LightType type = LightType::Point;
    simd_float3 position {4.0f, 6.5f, 4.5f};
    float intensity = 26.0f;
    simd_float3 color {1.0f, 0.95f, 0.88f};
    simd_float3 direction {-0.45f, -0.8f, -0.3f};
};

struct Camera {
    float yaw = 2.45f;
    float pitch = -0.18f;
    float distance = 9.2f;
    simd_float3 target {0.0f, 0.4f, 0.0f};
    float verticalFovDegrees = 42.0f;
};

struct SceneState {
    std::vector<Primitive> primitives;
    Light light;
    Camera camera;
    simd_float3 skyTop {0.89f, 0.91f, 0.96f};
    simd_float3 skyBottom {0.30f, 0.34f, 0.42f};
    std::size_t selectedIndex = 0;
    std::uint32_t maxBounces = 2;
    float exposure = 1.0f;
};

SceneState makeDefaultScene();
Primitive makePrimitive(PrimitiveType type, std::size_t sequenceIndex);
void addPrimitive(SceneState& scene, PrimitiveType type);
void removeSelectedPrimitive(SceneState& scene);
Primitive* selectedPrimitive(SceneState& scene);
const Primitive* selectedPrimitive(const SceneState& scene);
void convertPrimitive(Primitive& primitive, PrimitiveType type);
void renamePrimitives(SceneState& scene);
void moveSelectedPrimitive(SceneState& scene, simd_float3 delta);
void normalizePrimitive(Primitive& primitive);

}  // namespace rt
