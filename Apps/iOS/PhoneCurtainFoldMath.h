#ifndef PHONE_CURTAIN_FOLD_MATH_H
#define PHONE_CURTAIN_FOLD_MATH_H

#if defined(__METAL_VERSION__)
#include <metal_stdlib>
#else
#include <cmath>
#endif

// Shared by the native shader and portable numerical tests. Coordinates are
// normalized to one leaf; this is an illustrated projection, not a cloth solver.
namespace curtain_fold {

inline float clampUnit(float value) {
    return value < 0.0f ? 0.0f : (value > 1.0f ? 1.0f : value);
}

inline float smooth(float low, float high, float value) {
    const float t = clampUnit((value - low) / (high - low));
    return t * t * (3.0f - 2.0f * t);
}

struct State {
    float width;
    float offset;
    float gather;
    float amplitude;
};

inline State state(float progress) {
    const float p = clampUnit(progress);
    const float gather = smooth(0.0f, 0.88f, p);
    return {1.0f - 0.78f * gather, -0.24f * smooth(0.85f, 1.0f, p),
            gather, 0.84f * gather};
}

inline float projected(float u, float amplitude) {
    const float broadFrequency = 2.0f * 3.14159265358979323846f * 2.0f;
    const float gatheredFrequency = broadFrequency * 2.0f;
    const float broadAmplitude = 0.25f * (1.0f - clampUnit(amplitude / 0.84f));
#if defined(__METAL_VERSION__)
    const float broad = metal::sin(broadFrequency * u);
    const float gathered = metal::sin(gatheredFrequency * u);
#else
    const float broad = std::sin(broadFrequency * u);
    const float gathered = std::sin(gatheredFrequency * u);
#endif
    // Two broad resting waves become four deeper gathered folds. The summed
    // amplitudes stay below 1, so the material projection never folds backward.
    return u + broadAmplitude * broad / broadFrequency
             + amplitude * gathered / gatheredFrequency;
}

inline float inverse(float target, float amplitude) {
    target = clampUnit(target);
    float low = 0.0f;
    float high = 1.0f;
    for (int step = 0; step < 12; ++step) {
        const float middle = (low + high) * 0.5f;
        if (projected(middle, amplitude) < target) low = middle;
        else high = middle;
    }
    return (low + high) * 0.5f;
}

inline float sourceCoordinate(float normalizedX, State s) {
    return inverse((normalizedX - s.offset) / s.width, s.amplitude);
}

} // namespace curtain_fold

#endif
