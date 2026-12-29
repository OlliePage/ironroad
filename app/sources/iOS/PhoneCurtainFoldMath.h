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
    // SwiftUI eases progress once. Gathering and withdrawal happen together:
    // the inner edge follows 1 - 1.02p with no handoff or interior speed trough.
    return {1.0f - 0.78f * p, -0.24f * p, p, 0.25f + 0.59f * p};
}

inline float projected(float u, float amplitude) {
    const float frequency = 4.0f * 3.14159265358979323846f;
#if defined(__METAL_VERSION__)
    const float wave = metal::sin(frequency * u);
#else
    const float wave = std::sin(frequency * u);
#endif
    // The same two broad folds deepen as they gather, without splitting into
    // new waves. Amplitude stays below 1, so projection remains invertible.
    return u + amplitude * wave / frequency;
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
