#include <metal_stdlib>
#include <RealityKit/RealityKit.h>
using namespace metal;

// The surfaces of the 3D road. Each ends in the same haze, so that everything
// fades into the distance together.

// `VistaLook.Haze`, group for group.
struct VistaHaze {
    float4 colour;
    float4 reach;
    float4 wind;
};

static float vista_hash(float2 cell) {
    float3 p = fract(float3(cell.xyx) * 0.1031);
    p += dot(p, p.yzx + 33.33);
    return fract((p.x + p.y) * p.z);
}

// Smooth noise, 0 to 1, over a grid one unit across.
static float vista_noise(float2 at) {
    float2 cell = floor(at);
    float2 part = fract(at);
    part = part * part * (3.0 - 2.0 * part);
    return mix(mix(vista_hash(cell), vista_hash(cell + float2(1, 0)), part.x),
               mix(vista_hash(cell + float2(0, 1)), vista_hash(cell + float2(1, 1)), part.x), part.y);
}

static void vista_finish(realitykit::surface_parameters params, half3 base, half roughness, constant VistaHaze &air,
                         half3 glow = half3(0)) {
    float3 seen = (params.uniforms().world_to_view() * float4(params.geometry().world_position(), 1)).xyz;
    half thick = half(smoothstep(air.reach.x, air.reach.y, length(seen)) * air.colour.w);
    params.surface().set_base_color(base * (1 - thick));
    params.surface().set_specular(0.5h * (1 - thick));
    params.surface().set_emissive_color(half3(air.colour.rgb) * thick + glow * (1 - thick));
    params.surface().set_roughness(roughness);
    params.surface().set_metallic(0);
}

// Leaves and grass in the wind. The foot of a thing stays where it is and its top
// goes a hand's breadth at most, each a little after the one upwind of it.
[[stitchable]] void vista_sway(realitykit::geometry_parameters params, constant VistaHaze &air) {
    float3 foot = (params.uniforms().model_to_world() * float4(0, 0, 0, 1)).xyz;
    float height = max(params.geometry().world_position().y - foot.y, 0.0);
    float strength = saturate(air.wind.z / 9.0);
    float late = params.uniforms().time() * (1.1 + strength) - dot(foot.xz, air.wind.xy) * 0.6
        + vista_hash(floor(foot.xz * 4.0)) * 1.5;
    float lean = 0.35 + 0.5 * sin(late) + 0.15 * sin(late * 2.7 + 1.0);
    float reach = (0.02 + 0.12 * strength) * height / (height + 1.2) * lean;
    params.geometry().set_world_position_offset(float3(air.wind.x, 0, air.wind.y) * reach);
}

// The land and the road through it, coloured corner by corner. The fourth
// number of the colour is how much of the road shows.
[[stitchable]] void vista_land(realitykit::surface_parameters params, constant VistaHaze &air) {
    float4 colour = params.geometry().color();
    float2 at = params.geometry().world_position().xz;
    // Grain between the corners, finer on trodden earth than in growth.
    float grain = vista_noise(at * mix(3.0, 9.0, colour.w)) * 0.6 + vista_noise(at * 23.0) * 0.4;
    half3 base = half3(colour.rgb * mix(0.78, 1.18, grain));
    half wet = half(air.reach.z);
    vista_finish(params, base * (1 - 0.35h * wet), 0.95h - 0.4h * wet, air);
}

// A thing with no model yet: one flat colour.
[[stitchable]] void vista_block(realitykit::surface_parameters params, constant VistaHaze &air) {
    vista_finish(params, half3(params.geometry().color().rgb), 0.9h, air);
}

// A mark on the road. The fourth number of the colour is how much it glows.
[[stitchable]] void vista_mark(realitykit::surface_parameters params, constant VistaHaze &air) {
    half4 colour = half4(params.geometry().color());
    vista_finish(params, colour.rgb, 0.7h, air, colour.rgb * colour.a);
}

// An approved model, in its own colours. A flame or a lit window gives off light
// of its own, by day and by night (`VistaMaterials.glowing`).
[[stitchable]] void vista_model(realitykit::surface_parameters params, constant VistaHaze &air) {
    constexpr sampler textures(address::repeat, filter::linear, mip_filter::linear);
    float2 uv = params.geometry().uv0();
    // A USD's texture runs up from the bottom.
    uv.y = 1 - uv.y;
    half4 painted = params.textures().base_color().sample(textures, uv);
    half3 base = painted.rgb * half3(params.material_constants().base_color_tint());
    // How strong its glow is, and whether a picture says where.
    float4 own = params.uniforms().custom_parameter();
    half3 glow = half3(params.material_constants().emissive_color());
    if (own.y > 0.5) glow = params.textures().emissive_color().sample(textures, uv).rgb;
    vista_finish(params, base, half(params.material_constants().roughness_scale()), air, glow * half(own.x));
}

// Water, seen through at the shore. The fourth number is its depth, to a metre.
[[stitchable]] void vista_water(realitykit::surface_parameters params, constant VistaHaze &air) {
    float4 colour = params.geometry().color();
    float2 at = params.geometry().world_position().xz;
    float2 drift = air.wind.xy * params.uniforms().time() * (0.15 + 0.05 * air.wind.z);
    float2 lean = float2(vista_noise(at * 1.7 - drift) - vista_noise(at * 1.7 - drift + 0.31),
                         vista_noise(at * 2.3 - drift * 1.4) - vista_noise(at * 2.3 - drift * 1.4 + 0.31));
    params.surface().set_normal(normalize(float3(lean * 0.6, 1)));
    vista_finish(params, half3(colour.rgb), 0.12h, air);
    params.surface().set_opacity(half(mix(0.35, 0.92, smoothstep(0.0, 0.6, colour.w))));
}
