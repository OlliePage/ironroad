#include <metal_stdlib>
using namespace metal;

// Bounded inverse sampling avoids pasted limb seams. All weights are zero at
// the face, right-hand staff and feet. One source supplies every moving pixel.
[[ stitchable ]] float2 roadwardenCloth(float2 position, float2 size, float time, float farewell) {
    float2 uv = position / max(size, float2(1.0));
    float cycle = sin(time * 1.6);
    float cloth;
    if (farewell > 0.5) {
        cloth = smoothstep(0.28, 0.46, uv.y) * (1.0 - smoothstep(0.64, 0.73, uv.y));
        cloth *= smoothstep(0.16, 0.27, uv.x) * (1.0 - smoothstep(0.70, 0.81, uv.x));
        // Left forearm and open hand only; rotation relaxes smoothly at elbow.
        float wave = (1.0 - smoothstep(0.17, 0.30, uv.y))
                   * smoothstep(0.14, 0.20, uv.x) * (1.0 - smoothstep(0.30, 0.40, uv.x));
        position.x += sin(time * 2.0) * wave * min(size.x * 0.011, 4.0);
    } else {
        cloth = smoothstep(0.40, 0.57, uv.y) * (1.0 - smoothstep(0.76, 0.82, uv.y));
        cloth *= smoothstep(0.62, 0.78, uv.x);
    }
    position.x += cycle * cloth * min(size.x * 0.008, 3.0);
    return position;
}
