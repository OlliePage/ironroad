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
    float4 sun;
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

// The bright edge a low sun gives whatever stands between it and the eye: on the
// side towards it, where the surface turns away.
static half3 vista_edge(realitykit::surface_parameters params, half3 base, constant VistaHaze &air) {
    float3 out = normalize(params.geometry().normal());
    float turned = 1 - saturate(dot(out, normalize(params.geometry().view_direction())));
    float edge = turned * turned * turned * saturate(0.25 + dot(out, air.sun.xyz)) * air.sun.w;
    return base * half3(1.0h, 0.78h, 0.46h) * half(edge);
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
// the shade on the side away from the sun, and how light it is. The earth has
// closed over its edge, so it lies in the road and not on it.
static float3 vista_stones(float2 at, float chance, float2 sun) {
    float2 cell = floor(at);
    float lies = step(vista_hash(cell + 41), chance);
    float size = mix(0.13, 0.30, vista_hash(cell + 83));
    float2 middle = float2(mix(0.32, 0.68, vista_hash(cell + 11)), mix(0.32, 0.68, vista_hash(cell + 59)));
    float2 off = fract(at) - middle;
    off.x *= mix(0.75, 1.3, vista_hash(cell + 29));
    // Not quite round: broken to a few flat sides.
    float way = atan2(off.y, off.x);
    float far = length(off) / size * (1 + 0.10 * cos(way * 3 + vista_hash(cell + 5) * 6) + 0.06 * cos(way * 5));
    float shade = length(off + sun * size * 0.55) / size;
    return float3(lies * (1 - smoothstep(0.66, 1.0, far)), lies * (1 - smoothstep(0.75, 1.55, shade)),
                  mix(0.46, 1.22, vista_hash(cell + 97)) * max(1.06 - 0.24 * far * far + 0.62 * dot(off, sun) / size, 0.25));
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
    // The way to the sun along the ground, and what a slope towards it gains; both nought with no sun to speak of.
    float2 sun = air.sun.w > 0 ? normalize(air.sun.xz) : float2(0);
    float slant = air.sun.w > 0 ? length(air.sun.xz) / max(air.sun.y, 0.3) : 0;
    // The edge: broken by what grows in from the side, most where it is least decided.
    float loose = 4 * road * (1 - road);
    float on = smoothstep(0.44, 0.56, road + loose * ((middle - 0.5) * 1.05 + (fine - 0.5) * 0.80 + (grit - 0.5) * 0.25));

    // Two ruts where carts have gone, coming and going, and the earth they threw up.
    float from = across + (broad - 0.5) * 0.22 + (middle - 0.5) * 0.10;
    float side = abs(from);
    float worn = smoothstep(0.08, 0.42, broad) * mix(0.60, 1.0, fine);
    float2 fromEach = (side - float2(0.34, 0.50)) / float2(0.08, 0.07);
    float2 track = exp(-fromEach * fromEach) * worn;
    float rut = track.x, lip = track.y;
    // One wall of a rut faces the sun and the other is in its own shade.
    float2 right = dfdx(at), down = dfdy(at);
    float2 change = float2(dfdx(across), dfdy(across));
    float whole = right.x * down.y - right.y * down.x;
    float2 left = abs(whole) < 1e-9 ? float2(0)
        : clamp(float2(down.y * change.x - right.y * change.y, right.x * change.y - down.x * change.x) / whole, -1.0, 1.0);
    float wall = (0.62 * fromEach.x * rut - 0.30 * fromEach.y * lip) * mix(0.55, 1.45, grit) * sign(from) * dot(left, sun);
    float bump = fine - vista_noise(at * 9.0 + sun * 0.5);
    float3 soil = earth * mix(0.66, 1.28, 0.40 * middle + 0.35 * fine + 0.25 * grit) * (1 - 0.34 * rut + 0.12 * lip)
        * mix(0.70, 1.0, smoothstep(0.45, 0.95, road)) * clamp(1 + slant * (0.45 * bump - wall), 0.40, 1.60);
    float3 stone = mix(earth, float3((earth.r + earth.g + earth.b) / 3), 0.62);
    float often = mix(1.25, 0.55, smoothstep(0.5, 1.0, road)) * (1 - 0.6 * rut);
    float3 large = vista_stones(at * 5.5 + 3, 0.26 * often, sun);
    soil = mix(soil * (1 - 0.62 * large.y), stone * large.z, large.x);
    float3 small = vista_stones(at * 13.0 + 3, 0.42 * often, sun);
    soil = mix(soil * (1 - 0.62 * small.y), stone * small.z, small.x);

    // What grows: dark between the tufts and lit on them, never one flat green.
    float tuft = vista_noise(at * 4.6 + 7);
    float blade = vista_noise(float2(at.x * 41 + 9 * tuft, at.y * 15));
    float value = 0.36 * tuft + 0.28 * blade + 0.18 * fine + 0.18 * grit;
    float lean = tuft - vista_noise(at * 4.6 + 7 + sun * 0.55);
    float3 growth = colour.rgb * mix(0.34, 1.60, smoothstep(0.22, 0.92, value)) * clamp(1 + 0.9 * slant * lean, 0.40, 1.60);
    growth += earth * 0.20 * smoothstep(0.62, 0.92, value) * (0.4 + 0.6 * broad);
    growth = mix(growth, soil * 0.60, smoothstep(0.55, 0.75, vista_noise(at * 1.9 + 31)) * 0.40);
    // It hangs over the road's edge, and shades it.
    soil *= 1 - 0.50 * (1 - smoothstep(0.50, 0.80, road + loose * (middle - 0.5) * 0.8));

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
// of its own, by day and by night (`VistaMaterials.glowing`), and is seen by that
// alone: with the sun's light on top of it a flame is white all through.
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
    if (own.y > 0.5) {
        glow = params.textures().emissive_color().sample(textures, uv).rgb;
        base = half3(0);
    }
    vista_finish(params, base, half(params.material_constants().roughness_scale()), air,
                 glow * half(own.x) + vista_edge(params, base, air));
}

// A plant on see-through cards. Every pixel the mask leaves out is
// thrown away, so nothing is blended and nothing need be sorted.
[[stitchable]] void vista_leaf(realitykit::surface_parameters params, constant VistaHaze &air) {
    constexpr sampler textures(address::clamp_to_edge, filter::linear, mip_filter::linear);
    float2 uv = params.geometry().uv0();
    uv.y = 1 - uv.y;
    // A shader of one's own has to do this itself (Apple's "Metal RealityKit APIs", `opacity_threshold`).
    if (params.textures().opacity().sample(textures, uv).r < half(params.material_constants().opacity_threshold())) discard_fragment();
    params.surface().set_opacity(1);
    half3 base = params.textures().base_color().sample(textures, uv).rgb * half3(params.material_constants().base_color_tint());
    float4 own = params.uniforms().custom_parameter();
    half3 glow = own.y > 0.5 ? params.textures().emissive_color().sample(textures, uv).rgb * half(own.x) : half3(0);
    vista_finish(params, base, 0.95h, air, glow + vista_edge(params, base, air));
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
