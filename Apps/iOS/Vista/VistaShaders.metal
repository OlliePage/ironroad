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

// At most one small stone to a cell: how much of it covers a point, how much of
// the bed it is pressed into, and how light it is.
static float3 vista_stones(float2 at, float chance) {
    float2 cell = floor(at);
    float lies = step(vista_hash(cell + 41), chance);
    float size = mix(0.13, 0.30, vista_hash(cell + 83));
    float2 middle = float2(mix(0.32, 0.68, vista_hash(cell + 11)), mix(0.32, 0.68, vista_hash(cell + 59)));
    float2 off = fract(at) - middle;
    off.x *= mix(0.75, 1.3, vista_hash(cell + 29));
    // Not quite round: broken to a few flat sides.
    float way = atan2(off.y, off.x);
    float far = length(off) / size * (1 + 0.10 * cos(way * 3 + vista_hash(cell + 5) * 6) + 0.06 * cos(way * 5));
    return float3(lies * (1 - smoothstep(0.82, 1.0, far)), lies * (1 - smoothstep(0.9, 1.75, far)),
                  mix(0.42, 1.30, vista_hash(cell + 97)) * (1.16 - 0.42 * far * far));
}

// The land and the road through it. The colour is the growth's own, and its
// fourth number how much of the road shows; the two texture places carry the
// earth's colour, then how many metres the road's middle is to one side.
// `tools/world/ironroad_props/land.py` does the same sums for the pictures that
// are held beside the approved one: change one and change the other.
[[stitchable]] void vista_land(realitykit::surface_parameters params, constant VistaHaze &air) {
    float4 colour = params.geometry().color();
    float3 earth = float3(params.geometry().uv0(), params.geometry().uv1().x);
    float across = params.geometry().uv1().y;
    float road = colour.w;
    float2 at = params.geometry().world_position().xz;
    float broad = vista_noise(at * 0.8 + 17), middle = vista_noise(at * 2.7);
    float fine = vista_noise(at * 9.0), grit = vista_noise(at * 31.0);
    // The edge: broken by what grows in from the side, most where it is least decided.
    float loose = 4 * road * (1 - road);
    float on = smoothstep(0.42, 0.58, road + loose * ((middle - 0.5) * 0.80 + (fine - 0.5) * 0.55));

    // Two ruts where carts have gone, coming and going, and the earth they threw up.
    float side = abs(across + (broad - 0.5) * 0.22 + (middle - 0.5) * 0.10);
    float worn = smoothstep(0.08, 0.42, broad) * mix(0.60, 1.0, fine);
    float2 fromEach = (side - float2(0.34, 0.50)) / float2(0.08, 0.07);
    float2 track = exp(-fromEach * fromEach) * worn;
    float rut = track.x, lip = track.y;
    float3 soil = earth * mix(0.66, 1.28, 0.40 * middle + 0.35 * fine + 0.25 * grit) * (1 - 0.44 * rut + 0.20 * lip)
        * mix(0.70, 1.0, smoothstep(0.45, 0.95, road));
    float3 stone = mix(earth, float3((earth.r + earth.g + earth.b) / 3), 0.62);
    float often = mix(1.25, 0.55, smoothstep(0.5, 1.0, road)) * (1 - 0.6 * rut);
    float3 large = vista_stones(at * 5.5 + 3, 0.26 * often);
    soil = mix(soil * (1 - 0.55 * large.y), stone * large.z, large.x);
    float3 small = vista_stones(at * 13.0 + 3, 0.42 * often);
    soil = mix(soil * (1 - 0.55 * small.y), stone * small.z, small.x);

    // What grows: dark between the tufts and lit on them, never one flat green.
    float tuft = vista_noise(at * 4.6 + 7);
    float blade = vista_noise(float2(at.x * 41 + 9 * tuft, at.y * 15));
    float value = 0.50 * tuft + 0.32 * blade + 0.18 * fine;
    float3 growth = colour.rgb * mix(0.26, 1.30, smoothstep(0.22, 0.92, value));
    growth += earth * 0.20 * smoothstep(0.62, 0.92, value) * (0.4 + 0.6 * broad);
    growth = mix(growth, soil * 0.60, smoothstep(0.50, 0.70, vista_noise(at * 1.9 + 31)) * 0.70);
    // It hangs over the road's edge, and shades it.
    soil *= 1 - 0.42 * (1 - smoothstep(0.50, 0.80, road + loose * (middle - 0.5) * 0.8));

    half wet = half(air.reach.z);
    vista_finish(params, half3(mix(growth, soil, on)) * (1 - 0.35h * wet), 0.95h - 0.4h * wet, air);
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

// A plant on see-through cards. The material's threshold throws away every
// pixel the mask leaves out, so nothing is blended and nothing need be sorted.
[[stitchable]] void vista_leaf(realitykit::surface_parameters params, constant VistaHaze &air) {
    constexpr sampler textures(address::clamp_to_edge, filter::linear, mip_filter::linear);
    float2 uv = params.geometry().uv0();
    uv.y = 1 - uv.y;
    params.surface().set_opacity(params.textures().opacity().sample(textures, uv).r);
    half4 painted = params.textures().base_color().sample(textures, uv);
    vista_finish(params, painted.rgb * half3(params.material_constants().base_color_tint()), 0.95h, air);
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
