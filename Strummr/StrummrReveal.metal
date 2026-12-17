//
//  StrummrReveal.metal
//  Strummr
//
//  Reveals the logo artwork along the pen path. The timing image stores, in its
//  alpha channel, the moment (0…1) the pen reaches each pixel. A pixel appears once
//  `progress` passes its moment, with a short soft edge so the ink seems to flow.
//

#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

[[ stitchable ]] half4 strummrReveal(float2 position,
                                     half4 color,
                                     float progress,
                                     float2 size,
                                     float edge,
                                     texture2d<half> timing) {
    constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
    float2 uv = position / max(size, float2(1.0));
    float moment = float(timing.sample(s, uv).a);
    float reveal = smoothstep(moment, moment + edge, progress);
    return color * half(reveal);
}
