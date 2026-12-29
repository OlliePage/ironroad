#include <metal_stdlib>
#include <RealityKit/RealityKit.h>
using namespace metal;

// The traveller's surfaces. One mesh, two treatments (decision 37).

// `TravellerStuff`, in order.
enum TravellerStuff { flesh, linen, leather, iron, wood };

struct TravellerSurface {
    half3 colour;
    // How dark or light the stuff is just here, 0 to 1.
    half grain;
    int stuff;
    // How wet it is, 0 to 1.
    half wet;
};

static TravellerSurface traveller_surface(realitykit::surface_parameters params) {
    constexpr sampler pictures(address::repeat, filter::linear, mip_filter::linear);
    // As `TravellerMaterials` says it: the stuff, how wet, and whether a picture is laid over it.
    float4 said = params.uniforms().custom_parameter();
    float2 uv = params.geometry().uv0();
    TravellerSurface surface;
    surface.colour = half3(params.material_constants().base_color_tint());
    surface.stuff = int(said.x + 0.5);
    surface.wet = half(said.y);
    // With no picture, the first number is the grain.
    surface.grain = half(uv.x);
    if (said.z > 0.5) {
        uv.y = 1 - uv.y;
        half3 picture = params.textures().base_color().sample(pictures, uv).rgb;
        surface.colour *= picture;
        surface.grain = saturate(dot(picture, half3(0.3, 0.6, 0.1)));
    }
    return surface;
}

// The world: whatever light there is falls on it, and each stuff answers in
// its own way. Skin is soft, linen drinks the light, leather is worn to a
// shine in places, and iron throws the sky back except where it has rusted.
[[visible]] void traveller_world(realitykit::surface_parameters params) {
    TravellerSurface at = traveller_surface(params);
    half3 base = at.colour;
    half wet = at.wet;
    half roughness = half(params.material_constants().roughness_scale());
    half metallic = 0;
    half specular = 0.5;
    switch (at.stuff) {
        case flesh:
            base *= mix(0.88h, 1.10h, at.grain) * (1 - 0.12h * wet);
            roughness = mix(roughness - 0.22h + 0.10h * at.grain, 0.34h, wet);
            specular = 0.45;
            break;
        case linen: {
            // The nap catches the light where the cloth turns away.
            float3 normal = normalize(params.geometry().normal());
            half edge = half(1 - abs(dot(normal, normalize(params.geometry().view_direction()))));
            base *= mix(0.72h, 1.12h, at.grain) * (1 + 0.5h * edge * edge * edge) * (1 - 0.42h * wet);
            roughness = mix(0.96h, 0.66h, wet);
            specular = mix(0.15h, 0.40h, wet);
            break;
        }
        case leather:
            base *= mix(0.55h, 1.25h, at.grain) * (1 - 0.22h * wet);
            roughness = mix(mix(0.46h, 0.76h, at.grain), 0.36h, 0.8h * wet);
            break;
        case iron: {
            half rust = saturate((0.42h - at.grain) / 0.18h) * 0.75h;
            base = mix(base * mix(0.30h, 0.62h, at.grain), half3(0.105, 0.042, 0.018), rust);
            metallic = 1 - rust;
            roughness = mix(mix(0.52h, 0.32h, at.grain), 0.85h, rust) * (1 - 0.3h * wet);
            break;
        }
        default:
            base *= mix(0.62h, 1.15h, at.grain) * (1 - 0.25h * wet);
            roughness = mix(0.75h, 0.45h, wet);
            break;
    }
    auto surface = params.surface();
    surface.set_base_color(base);
    surface.set_metallic(metallic);
    surface.set_roughness(roughness);
    surface.set_specular(specular);
}
