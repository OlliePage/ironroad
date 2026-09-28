#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
#include "PhoneCurtainFoldMath.h"
using namespace metal;

// One continuous material projection per leaf. Progress controls gathering,
// projected fold widths and lighting together; there is no idle clock.
[[ stitchable ]] half4 pauseCurtainFold(float2 position, SwiftUI::Layer layer,
                                       float2 size, float progress, float variation) {
    if (size.x <= 0.0 || size.y <= 0.0) return half4(0.0);
    const float pi = 3.14159265358979323846;
    auto fold = curtain_fold::state(progress);
    float y = clamp(position.y / size.y, 0.0, 1.0);
    // The resting selvedges leave a narrow, unequal real gap. Their modest bow
    // increases during the pull, then settles into the bundle at the outer edge.
    float restInset = (1.0 - fold.gather) * variation
        * (0.75 + 1.25 * pow(sin(pi * y), 2.0) + 0.45 * sin(3.0 * pi * y));
    float pullInset = sin(clamp(progress, 0.0, 1.0) * pi)
        * size.x * 0.035 * sin(pi * y);
    float edge = (fold.offset + fold.width) * size.x - restInset - pullInset;
    float coverage = 1.0 - smoothstep(edge - 0.6, edge + 0.2, position.x);
    if (coverage <= 0.0 || position.x < fold.offset * size.x) return half4(0.0);

    float u = curtain_fold::sourceCoordinate(position.x / size.x, fold);
    half4 colour = layer.sample(float2(u * size.x, position.y));

    // Broad, faint waves when extended; deeper, closely packed valleys only
    // appear as the same material folds. Lighting never alters the alpha.
    float broad = 0.97 + 0.075 * cos(4.0 * pi * u + 0.18 * sin(y * pi));
    float phase = 14.0 * pi * u;
    float face = 0.5 + 0.5 * cos(phase);
    float gatheredLight = 0.35 + 0.94 * pow(face, 0.65);
    float light = mix(broad, gatheredLight, fold.gather);
    colour.rgb *= half(light);
    return colour * half(coverage);
}
