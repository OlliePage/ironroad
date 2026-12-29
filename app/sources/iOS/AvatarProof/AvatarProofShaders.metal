#include <metal_stdlib>
#include <RealityKit/RealityKit.h>
using namespace metal;

// Technical treatment proof, not the final ink/texture art treatment.
[[visible]] void avatar_proof_bands(realitykit::surface_parameters params) {
    float3 normal = normalize(params.geometry().normal());
    float light = dot(normal, normalize(float3(-0.4, 0.8, 0.5)));
    float band = light > 0.65 ? 1.1 : light > 0.15 ? 0.85 : light > -0.35 ? 0.57 : 0.34;
    float rim = pow(1.0 - abs(dot(normal, normalize(params.geometry().view_direction()))), 4.0);
    float3 base = float3(params.material_constants().base_color_tint());
    // The unlit lighting model consumes emissive, not PBR base color.
    params.surface().set_emissive_color(half3(base * band + float3(0.31, 0.17, 0.06) * rim));
}
