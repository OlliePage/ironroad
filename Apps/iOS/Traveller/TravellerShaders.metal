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
    // How much dust there is to lie on it, 0 to 1. Only the world has any.
    half dust;
};

static TravellerSurface traveller_surface(realitykit::surface_parameters params) {
    constexpr sampler pictures(address::repeat, filter::linear, mip_filter::linear);
    // As `TravellerMaterials` says it: the stuff, how wet, whether a picture is
    // laid over it, and how much dust, or in a fight how far round it is turned.
    float4 said = params.uniforms().custom_parameter();
    float2 uv = params.geometry().uv0();
    TravellerSurface surface;
    surface.colour = half3(params.material_constants().base_color_tint());
    surface.stuff = int(said.x + 0.5);
    surface.wet = half(said.y);
    surface.dust = half(said.w);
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

// Where iron has rusted, 0 to 1: the same places in any light.
static half traveller_rust(half grain) {
    return saturate((0.42h - grain) / 0.18h) * 0.75h;
}

constant half3 traveller_rust_colour = half3(0.105, 0.042, 0.018);
constant half3 traveller_dust_colour = half3(0.36, 0.29, 0.20);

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
            half rust = traveller_rust(at.grain);
            base = mix(base * mix(0.30h, 0.62h, at.grain), traveller_rust_colour, rust);
            metallic = 1 - rust;
            roughness = mix(mix(0.52h, 0.32h, at.grain), 0.85h, rust) * (1 - 0.3h * wet);
            break;
        }
        default:
            base *= mix(0.62h, 1.15h, at.grain) * (1 - 0.25h * wet);
            roughness = mix(0.75h, 0.45h, wet);
            break;
    }
    // Dust lies on what faces up, thickest where the stuff is worn hollow. It
    // dulls whatever shone, and rain takes it off.
    half up = half(normalize(params.geometry().normal()).y);
    half dust = at.dust * (1 - wet) * smoothstep(-0.2h, 0.7h, up) * mix(1.0h, 0.65h, at.grain);
    base = mix(base, traveller_dust_colour, 0.85h * dust);
    metallic *= 1 - dust;
    roughness = mix(roughness, 0.95h, dust);
    specular = mix(specular, 0.1h, dust);
    auto surface = params.surface();
    surface.set_base_color(base);
    surface.set_metallic(metallic);
    surface.set_roughness(roughness);
    surface.set_specular(specular);
}

// MARK: - A fight

// Towards the light, over their left shoulder from behind, and towards the
// enemy, ahead and to their right. Fixed, as the camera is.
constant float3 traveller_key = float3(0.62, 0.62, -0.48);
constant float3 traveller_enemy = float3(-0.80, 0.16, 0.58);

// Whoever stands opposite is turned about the upright axis to face the
// traveller, by so many radians (`TravellerTreatment.turn`).
static float3 traveller_turned(float3 way, float turn) {
    float c = cos(turn), s = sin(turn);
    return float3(c * way.x + s * way.z, way.y, c * way.z - s * way.x);
}

// What a face that is not there is hidden in: lighter than the ground of a
// fight, darker than any stuff on it.
constant float3 traveller_shadow = float3(0.047, 0.038, 0.025);

// A step, with an edge just soft enough not to crawl.
static float traveller_step(float edge, float value) {
    return saturate((value - edge) / 0.03 + 0.5);
}

// A fight: an illustrated card. One flat light in three bands, no shine but a
// single hard glint on iron, the enemy's colour along the edge that faces it,
// and the grain of paper over all of it.
[[visible]] void traveller_fight(realitykit::surface_parameters params) {
    TravellerSurface at = traveller_surface(params);
    float3 normal = normalize(params.geometry().normal());
    // For each stuff: its three bands, where the upper two begin, how far the
    // grain moves those edges, and the tint of its shade.
    float3 bands;
    float2 begins = float2(-0.10, 0.42);
    float unevenness;
    float3 shade = float3(1.00, 0.92, 0.84);
    switch (at.stuff) {
        case flesh: bands = float3(0.36, 0.72, 1.12); unevenness = 0.10; shade = float3(1.05, 0.86, 0.78); break;
        case linen: bands = float3(0.40, 0.74, 1.05); unevenness = 0.30; break;
        case leather: bands = float3(0.34, 0.70, 1.20); unevenness = 0.35; break;
        // Iron stays dark, as it is on the road, and shines in few places
        // (`design/style/character.png`, measured in `docs/art/fight-treatment.md`).
        case iron: bands = float3(0.06, 0.12, 0.28); begins = float2(0.20, 0.68); unevenness = 0.35; break;
        default: bands = float3(0.40, 0.70, 1.10); unevenness = 0.30; break;
    }
    float light = dot(normal, traveller_key) + (float(at.grain) - 0.5) * unevenness;
    float lit = traveller_step(begins.x, light);
    float high = traveller_step(begins.y, light);
    float band = mix(mix(bands.x, bands.y, lit), bands.z, high);
    if (at.stuff == iron) band += 2.0 * traveller_step(0.97, light);
    float3 colour = float3(at.colour) * band * mix(shade, float3(1), lit);
    if (at.stuff == iron) {
        // Rust is on the thing and not in the light, so it is here too, and never shines.
        float3 rusted = float3(traveller_rust_colour) * mix(mix(0.40, 0.70, lit), 1.10, high);
        colour = mix(colour, rusted, traveller_step(0.40, float(traveller_rust(at.grain))));
    }

    // As `TravellerMaterials` says it: whether they stand in shadow, and how far
    // round they are turned.
    float4 said = params.uniforms().custom_parameter();
    if (said.y > 0.5) colour = mix(traveller_shadow, colour, at.stuff == flesh ? 0.0 : 0.55);

    // Each of the two catches the light of the other.
    float3 other = said.w > 0 ? float3(-traveller_enemy.x, traveller_enemy.y, -traveller_enemy.z) : traveller_enemy;
    float edge = 1 - abs(dot(normal, normalize(params.geometry().view_direction())));
    float rim = traveller_step(0.34, edge * edge * saturate(dot(normal, other)));
    colour += params.material_constants().emissive_color() * rim * 0.55;

    // Paper lies still while the figure moves over it.
    float2 fibre = floor(params.geometry().screen_position().xy / 3);
    colour *= 0.95 + 0.10 * fract(sin(dot(fibre, float2(12.9898, 78.233))) * 43758.5453);
    params.surface().set_emissive_color(half3(colour));
}

// The ink line: the same shape a little larger, seen from inside, so that it
// shows only past an edge. It is heavier away from the light and never quite
// even, as a hand draws it.
[[visible]] void traveller_line(realitykit::geometry_parameters params) {
    float3 normal = normalize(params.geometry().normal());
    // The light as it falls on a figure that has been turned.
    float3 key = traveller_turned(traveller_key, -params.uniforms().custom_parameter().w);
    float away = 0.5 - 0.5 * dot(normal, key);
    float width = 0.011 * (0.75 + 0.45 * away + 0.35 * (saturate(params.geometry().uv0().x) - 0.5));
    params.geometry().set_model_position_offset(normal * width);
}

[[visible]] void traveller_ink(realitykit::surface_parameters params) {
    params.surface().set_emissive_color(half3(params.material_constants().emissive_color()));
}
