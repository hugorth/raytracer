#include "Scene.h"

#include <algorithm>
#include <array>
#include <cmath>

namespace rt {

namespace {

simd_float3 safeNormalize(simd_float3 value, simd_float3 fallback) {
    const float length = simd_length(value);
    if (length < 1.0e-4f) {
        return fallback;
    }
    return value / length;
}

simd_float3 objectColorForType(PrimitiveType type) {
    switch (type) {
        case PrimitiveType::Sphere:
            return {0.82f, 0.48f, 0.30f};
        case PrimitiveType::Plane:
            return {0.56f, 0.56f, 0.58f};
        case PrimitiveType::Box:
            return {0.25f, 0.58f, 0.63f};
    }
    return {0.8f, 0.8f, 0.8f};
}

}  // namespace

Primitive makePrimitive(PrimitiveType type, std::size_t sequenceIndex) {
    Primitive primitive;
    primitive.type = type;
    primitive.position = {
        static_cast<float>((sequenceIndex % 3) * 2) - 2.0f,
        0.0f,
        static_cast<float>((sequenceIndex / 3) * 2) - 1.0f,
    };
    primitive.material.color = objectColorForType(type);

    switch (type) {
        case PrimitiveType::Sphere:
            primitive.radius = 0.9f;
            primitive.material.reflectivity = 0.78f;
            primitive.material.smoothness = 0.96f;
            break;
        case PrimitiveType::Plane:
            primitive.position = {0.0f, -1.25f, 0.0f};
            primitive.planeNormal = {0.0f, 1.0f, 0.0f};
            primitive.material.reflectivity = 0.14f;
            primitive.material.smoothness = 0.38f;
            break;
        case PrimitiveType::Box:
            primitive.size = {0.9f, 0.9f, 0.9f};
            primitive.material.reflectivity = 0.32f;
            primitive.material.smoothness = 0.72f;
            break;
    }

    normalizePrimitive(primitive);
    return primitive;
}

SceneState makeDefaultScene() {
    SceneState scene;

    Primitive floor = makePrimitive(PrimitiveType::Plane, 0);
    floor.position = {0.0f, -1.35f, 0.0f};
    floor.material.color = {0.50f, 0.50f, 0.52f};
    floor.material.reflectivity = 0.12f;
    floor.material.smoothness = 0.42f;

    Primitive sphere = makePrimitive(PrimitiveType::Sphere, 1);
    sphere.position = {-1.45f, -0.22f, -0.75f};
    sphere.radius = 1.12f;
    sphere.material.color = {0.79f, 0.45f, 0.28f};
    sphere.material.reflectivity = 0.84f;
    sphere.material.smoothness = 0.98f;

    Primitive box = makePrimitive(PrimitiveType::Box, 2);
    box.position = {1.75f, -0.10f, 0.95f};
    box.size = {0.92f, 0.92f, 0.92f};
    box.material.color = {0.22f, 0.57f, 0.63f};
    box.material.reflectivity = 0.28f;
    box.material.smoothness = 0.70f;

    scene.primitives = {floor, sphere, box};
    scene.light.type = LightType::Point;
    scene.light.position = {3.8f, 5.6f, 4.6f};
    scene.light.intensity = 28.0f;
    scene.light.color = {1.0f, 0.94f, 0.88f};
    scene.light.direction = safeNormalize(
        simd_make_float3(-0.55f, -0.85f, -0.25f),
        simd_make_float3(0.0f, -1.0f, 0.0f)
    );
    scene.camera.yaw = 2.42f;
    scene.camera.pitch = -0.22f;
    scene.camera.distance = 9.3f;
    scene.camera.target = {0.0f, 0.35f, 0.0f};
    scene.selectedIndex = 1;
    scene.maxBounces = 2;
    scene.exposure = 1.0f;

    renamePrimitives(scene);
    return scene;
}

void addPrimitive(SceneState& scene, PrimitiveType type) {
    scene.primitives.push_back(makePrimitive(type, scene.primitives.size()));
    renamePrimitives(scene);
    scene.selectedIndex = scene.primitives.empty() ? 0 : scene.primitives.size() - 1;
}

void removeSelectedPrimitive(SceneState& scene) {
    if (scene.primitives.empty() || scene.selectedIndex >= scene.primitives.size()) {
        return;
    }

    scene.primitives.erase(scene.primitives.begin() + static_cast<std::ptrdiff_t>(scene.selectedIndex));
    if (scene.selectedIndex >= scene.primitives.size() && !scene.primitives.empty()) {
        scene.selectedIndex = scene.primitives.size() - 1;
    }
    if (scene.primitives.empty()) {
        scene.selectedIndex = 0;
    }
    renamePrimitives(scene);
}

Primitive* selectedPrimitive(SceneState& scene) {
    if (scene.selectedIndex >= scene.primitives.size()) {
        return nullptr;
    }
    return &scene.primitives[scene.selectedIndex];
}

const Primitive* selectedPrimitive(const SceneState& scene) {
    if (scene.selectedIndex >= scene.primitives.size()) {
        return nullptr;
    }
    return &scene.primitives[scene.selectedIndex];
}

void convertPrimitive(Primitive& primitive, PrimitiveType type) {
    const Material material = primitive.material;
    const simd_float3 position = primitive.position;

    primitive = makePrimitive(type, 0);
    primitive.position = position;
    primitive.material = material;
    primitive.type = type;

    switch (type) {
        case PrimitiveType::Sphere:
            primitive.radius = std::max(0.35f, primitive.radius);
            break;
        case PrimitiveType::Plane:
            primitive.planeNormal = {0.0f, 1.0f, 0.0f};
            break;
        case PrimitiveType::Box:
            primitive.size = {0.9f, 0.9f, 0.9f};
            break;
    }

    normalizePrimitive(primitive);
}

void renamePrimitives(SceneState& scene) {
    std::array<int, 3> counts {0, 0, 0};
    for (Primitive& primitive : scene.primitives) {
        const int slot = static_cast<int>(primitive.type);
        counts[slot] += 1;
        switch (primitive.type) {
            case PrimitiveType::Sphere:
                primitive.name = "Sphere " + std::to_string(counts[slot]);
                break;
            case PrimitiveType::Plane:
                primitive.name = "Plane " + std::to_string(counts[slot]);
                break;
            case PrimitiveType::Box:
                primitive.name = "Box " + std::to_string(counts[slot]);
                break;
        }
    }
}

void moveSelectedPrimitive(SceneState& scene, simd_float3 delta) {
    if (Primitive* primitive = selectedPrimitive(scene)) {
        primitive->position += delta;
    }
}

void normalizePrimitive(Primitive& primitive) {
    primitive.radius = std::max(0.15f, primitive.radius);
    primitive.size.x = std::max(0.15f, primitive.size.x);
    primitive.size.y = std::max(0.15f, primitive.size.y);
    primitive.size.z = std::max(0.15f, primitive.size.z);
    primitive.planeNormal = safeNormalize(
        primitive.planeNormal,
        simd_make_float3(0.0f, 1.0f, 0.0f)
    );
    primitive.material.reflectivity = std::clamp(primitive.material.reflectivity, 0.0f, 1.0f);
    primitive.material.smoothness = std::clamp(primitive.material.smoothness, 0.02f, 1.0f);
    primitive.material.color = simd_clamp(primitive.material.color, simd_make_float3(0.0f), simd_make_float3(1.0f));
    primitive.material.emission = simd_clamp(primitive.material.emission, simd_make_float3(0.0f), simd_make_float3(8.0f));
}

}  // namespace rt
