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

    // Broad, clearly lit drapery when extended; deeper, gathered valleys only
    // appear as the same material folds. Lighting never alters the alpha.
    float restingPhase = 4.0 * pi * u;
    float restingFace = 0.5 + 0.5 * cos(restingPhase);
    // A narrow off-centre shoulder catches the light next to each valley,
    // rather than reading as evenly painted vertical bands.
    float shoulder = pow(0.5 + 0.5 * cos(restingPhase - 0.72), 12.0);
    float valley = pow(1.0 - restingFace, 8.0);
    float broad = 0.40 + 0.70 * pow(restingFace, 0.9)
                + 0.65 * shoulder - 0.09 * valley;
    // Keep the light attached to the same crests throughout the pull.
    float gatheredLight = 0.24 + 1.16 * pow(restingFace, 0.65)
                       + 0.35 * shoulder;
    float light = mix(broad, gatheredLight, fold.gather);
    colour.rgb *= half(light);
    return colour * half(coverage);
}
