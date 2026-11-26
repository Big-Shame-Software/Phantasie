#include <metal_stdlib>
using namespace metal;
struct Parameters { float4 clock; float4 bands; float4 activity; float4 composition; float4 palette; float4 staging; };
kernel void livingLight(texture2d<float, access::write> output [[texture(0)]], texture2d<float, access::read> titles [[texture(1)]], constant Parameters &p [[buffer(0)]], uint2 gid [[thread_position_in_grid]]) {
    if (gid.x >= output.get_width() || gid.y >= output.get_height()) return;
    float2 uv = (float2(gid) + .5) / float2(output.get_width(), output.get_height());
    float2 q = (uv - .5) * float2(float(output.get_width()) / output.get_height(), 1.0);
    // Compose natively for tall frames: rotate the field so its main flow follows the long axis.
    if (output.get_height() > output.get_width()) q = float2(q.y, -q.x) * float(output.get_height()) / float(output.get_width());
    float energy = p.clock.y, seed = p.clock.z, t = p.clock.w;
    float closure = p.palette.w;
    q -= p.palette.yz;
    float bass = p.bands.x, mids = p.bands.y, highs = p.bands.z;
    // Quiet music keeps a readable light source; musical energy still controls geometry and accents.
    float presence = smoothstep(.001, .025, energy);
    float illumination = presence * (.28 + .72 * sqrt(max(0.0, energy))) * p.staging.x * (1. - .25 * closure);
    float pulse = max(p.bands.w, p.activity.y * .65);
    float3 color = float3(.004, .007, .016);
    // Bass expands and twists the entire field. Musical motion, rather than wall time, advances the shape.
    q /= (.78 + bass * .45) * p.composition.x * (1. - .18 * closure);
    float angle = p.composition.y + .12 * sin(t * .4 + seed) + bass * .18;
    q = float2(cos(angle)*q.x - sin(angle)*q.y, sin(angle)*q.x + cos(angle)*q.y);
    // A soft energy-supported halo gives sparse recordings depth without requiring bass or drums.
    color += float3(.06, .12, .18) * illumination * exp(-q.y * q.y * 10. - q.x * q.x * 1.2);
    color += float3(.025, .10, .16) * bass * energy * exp(-dot(q, q) * 4.);
    for (int i = 0; i < 7; ++i) {
        float fi = float(i);
        float center = (.07 + .22 * bass) * sin(q.x * (3.0 + fi * .29 + mids * 3.) * p.composition.w + t + fi * .53)
            + (.025 + .11 * mids) * cos(q.x * 7.0 - t * .7 + fi);
        float spread = (fi - 3.) * (.018 + .025 * p.activity.x + .012 * energy) * p.composition.z * (1. - .65 * closure);
        float distance = abs(q.y - center - spread);
        float glow = (.0015 + .0025 * mids) / (distance + .007 + .004 * bass);
        float3 tint = .22 + .78 * (.5 + .5 * cos(float3(.1, 2., 4.) + fi * .31 + seed + highs * .7 + p.palette.x));
        color += tint * glow * illumination;
    }
    // Percussive accents travel outward instead of flashing the whole image.
    float ring = abs(length(q * float2(.7, 1.)) - (.15 + .32 * (1. - pulse)));
    color += float3(.12, .45, .6) * exp(-ring * 95.) * pulse * energy * p.staging.y;
    // High-frequency detail forms a separate field of small, smoothly varying lights.
    float2 cell = floor((q + 2.) * float2(45., 30.));
    float random = fract(sin(dot(cell, float2(127.1, 311.7)) + seed) * 43758.5453);
    float2 local = fract((q + 2.) * float2(45., 30.)) - .5;
    float spark = exp(-dot(local, local) * 130.) * smoothstep(.91, 1., random);
    color += float3(.4, .75, 1.) * spark * highs * p.staging.y * (1. + pulse) * (.6 + .4 * sin(t + random * 30.));
    // Native vocal activity controls a distinct central filament; no vocal claims from frequency bands.
    float vocalLine = abs(q.y - .12 * sin(q.x * 5. + t * .8));
    color += float3(.55, .7, .85) * exp(-vocalLine * 150.) * p.activity.z * energy * .5;
    color *= 1.0 - .5 * smoothstep(.2, 1.1, length(q));
    float3 linear = 1.0 - exp(-color);
    // The unorm target does not apply a transfer function. Encode linear light for Rec.709 video.
    float3 encoded = select(1.099 * pow(linear, float3(.45)) - .099, 4.5 * linear, linear < .018);
    if (p.activity.w > 0 && gid.x < titles.get_width() && gid.y < titles.get_height()) {
        float4 label = titles.read(gid);
        encoded = encoded * (1. - label.a * p.activity.w) + label.rgb * p.activity.w;
    }
    output.write(float4(encoded, 1), gid);
}
