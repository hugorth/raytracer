cmake_minimum_required(VERSION 3.24)

project(RayTracingAtelier LANGUAGES CXX OBJCXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_OBJCXX_STANDARD 20)
set(CMAKE_OBJCXX_STANDARD_REQUIRED ON)

add_executable(RayTracingAtelier
    MACOSX_BUNDLE
    src/main.mm
    src/Renderer.mm
    src/Scene.cpp
    src/ShaderTypes.h
    shaders/RayTracer.metal
)

target_include_directories(RayTracingAtelier PRIVATE src)

target_compile_options(RayTracingAtelier PRIVATE
    $<$<COMPILE_LANGUAGE:CXX>:-Wall -Wextra -Wpedantic>
    $<$<COMPILE_LANGUAGE:OBJCXX>:-Wall -Wextra -Wpedantic>
)

set_source_files_properties(
    src/main.mm
    src/Renderer.mm
    PROPERTIES COMPILE_FLAGS "-fobjc-arc"
)

set_source_files_properties(
    src/ShaderTypes.h
    shaders/RayTracer.metal
    PROPERTIES
    HEADER_FILE_ONLY TRUE
    MACOSX_PACKAGE_LOCATION Resources
)

target_link_libraries(RayTracingAtelier PRIVATE
    "-framework Cocoa"
    "-framework Metal"
    "-framework MetalKit"
    "-framework QuartzCore"
)
