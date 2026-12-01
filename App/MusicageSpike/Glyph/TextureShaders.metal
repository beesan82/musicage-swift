#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// Port of the Expo app's texture shader: the shared prelude of
// src/textures/textureShader.ts and the `paper` body of src/textures/paper.ts
// (MUSICAGE Expo repo, commit 63e4e68), study item (d) — one texture in Metal.
//
// Faithfulness notes, mirroring the original:
// - Colours are plain sRGB 0..1 numbers end to end (the SkSL never
//   linearises), passed in as floats rather than Colors for the same reason.
// - All math is float: hash21's fract(p * p) breaks in half precision.
// - `position` is the view's local point coordinates (top-left origin, y
//   down), the same basis as the original's fragCoord / iResolution in pt.
//   Whether the grain scale reads identically on device is a real-device
//   check (see SPIKE.md §7.3): if it ever looks 3x off, multiply position
//   by the display scale.
// - iInk / iAccent are not parameters: the prelude declares them but no
//   texture reads them (they belong to the lyrics on top).
// - iMid / iHigh are parameters of the textures that read them (scan reads
//   iMid, grain reads iHigh); paper reads only iLow.
// - iTime is a parameter of grain / void / scan (their faces move); paper's
//   faces are still, so time enters paper only through iDrop and the
//   followers on the Swift side.

constant float LAMP_RADIUS = 1.0;
constant float LAMP_GAIN = 0.0375;
constant float LAMP_BASE = 0.08;
constant float FRAME_DARK = 0.45;
constant float PULSE_LIFT = 0.02;

// The recognition drop: the frame sinks towards black by `drop` and comes
// back (0 at every other time; the stage's drop driver computes it).
static float3 dropDip(float3 col, float drop) {
    return col * (1.0 - clamp(drop, 0.0, 1.0));
}

static float hash21(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

static float vnoise(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    float2 u = f * f * (3.0 - 2.0 * f);
    float a = hash21(i);
    float b = hash21(i + float2(1.0, 0.0));
    float c = hash21(i + float2(0.0, 1.0));
    float d = hash21(i + float2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

static float fbm3(float2 p) {
    float v = 0.0;
    float a = 0.5;
    for (int i = 0; i < 3; i++) {
        v += a * vnoise(p);
        p = p * 2.03 + float2(17.1, 9.2);
        a *= 0.5;
    }
    return v;
}

// The lamp's pool: 1 at the focus, falling to 0 at LAMP_RADIUS screen
// widths. Isotropic: y is scaled by the aspect so the pool is round.
static float lampPool(float2 uv, float2 resolution, float2 focus) {
    float2 d = (uv - focus) * float2(1.0, resolution.y / resolution.x);
    return 1.0 - smoothstep(0.0, LAMP_RADIUS, length(d));
}

// The lamp's strength at the pool's centre: base with the lamp shut, plus
// LAMP_GAIN fully open.
static float lampStrength(float base, float lamp) {
    return base + LAMP_GAIN * clamp(lamp, 0.0, 1.0);
}

// The surface: the ground plus the lamp's colour in its pool.
static float3 surface(float2 uv, float2 resolution, float3 background, float3 light, float2 focus, float lamp) {
    return background + light * (lampPool(uv, resolution, focus) * lampStrength(LAMP_BASE, lamp));
}

// The frame: the corners sink by FRAME_DARK so the sheet has an edge.
static float frame(float2 uv) {
    float d = length(uv - 0.5);
    return 1.0 - smoothstep(0.35, 0.8, d) * FRAME_DARK;
}

// The beat: a lift in the lamp's colour, inside the pool only, gated by
// the beat confidence, at most PULSE_LIFT at the pool's centre.
static float3 beatLift(float2 uv, float2 resolution, float3 light, float2 focus, float pulse, float confidence) {
    float gate = clamp(pulse * confidence, 0.0, 1.0);
    return light * (lampPool(uv, resolution, focus) * gate * PULSE_LIFT);
}

// The crossfade weight between the calm face (0) and the lively face (1).
static float energyBlend(float energy) {
    return smoothstep(0.35, 0.85, clamp(energy, 0.0, 1.0));
}

// Calm face: soft fibres, stretched horizontally, plus the broad mottle.
static float3 paperCalm(float2 fragCoord, float low) {
    float fibre = fbm3(fragCoord * float2(0.006, mix(0.045, 0.03, low)));
    float mottle = vnoise(fragCoord * 0.004 + float2(31.0, 7.0));
    return float3((1.0 + (fibre - 0.4375) * 0.45) * (1.0 + (mottle - 0.5) * 0.08));
}

// Lively face: the fibres tense and the mottle sits at its mean.
static float3 paperLively(float2 fragCoord, float low) {
    float fibre = fbm3(fragCoord * float2(0.006, mix(0.07, 0.055, low)));
    float tense = 0.4375 + (fibre - 0.4375) * 1.6;
    return float3(1.0 + (tense - 0.4375) * 0.45);
}

// Outside the crossfade only the face that shows is computed; the blend
// weight is a uniform, so the branch is the same for every pixel.
static float3 paperFaces(float2 fragCoord, float t, float low) {
    if (t <= 0.0) return paperCalm(fragCoord, low);
    if (t >= 1.0) return paperLively(fragCoord, low);
    return mix(paperCalm(fragCoord, low), paperLively(fragCoord, low), clamp(t, 0.0, 1.0));
}

// Laid lines: a 6 px period, the lower half 3% darker. Both faces share them.
static float paperLaid(float2 fragCoord) {
    return 1.0 - 0.03 * step(0.5, fract(fragCoord.y / 6.0));
}

// The void's lamp (void.ts VOID_LAMP): the pool gathered to its centre by
// the power, a stronger shut-lamp base; the gain is the shared LAMP_GAIN.
constant float VOID_LAMP_BASE = 0.09;
constant float VOID_LAMP_POWER = 1.6;

static float3 voidSurface(float2 uv, float2 resolution, float3 background, float3 light, float2 focus, float lamp) {
    float pool = pow(lampPool(uv, resolution, focus), VOID_LAMP_POWER);
    return background + light * (pool * lampStrength(VOID_LAMP_BASE, lamp));
}

// GLSL mod (floor-based), for the scan pattern's phase.
static float modFloor(float x, float y) {
    return x - y * floor(x / y);
}

[[ stitchable ]] half4 paperTexture(
    float2 position,
    half4 color,
    float2 size,
    float pulse,
    float energy,
    float low,
    float confidence,
    float drop,
    float bgR, float bgG, float bgB,
    float lightR, float lightG, float lightB,
    float2 focus,
    float lamp
) {
    float2 uv = position / size;
    float3 background = float3(bgR, bgG, bgB);
    float3 light = float3(lightR, lightG, lightB);

    float3 col = surface(uv, size, background, light, focus, lamp)
        * paperFaces(position, energyBlend(energy), low)
        * paperLaid(position);
    col += beatLift(uv, size, light, focus, pulse, confidence);
    col *= frame(uv);
    return half4(half3(clamp(dropDip(col, drop), 0.0, 1.0)), 1.0);
}

// MARK: - grain (src/textures/grain.ts)

// Calm face: per-pixel film grain, refreshed every frame.
static float3 grainCalm(float2 fragCoord, float time, float high) {
    float g = hash21(fragCoord + fract(time) * 13.0) - 0.5;
    return float3(1.0 + g * (0.14 + 0.10 * high));
}

// Lively face: the grain gathers into 24 x 1 px streaks.
static float3 grainLively(float2 fragCoord, float time, float high) {
    float g = hash21(fragCoord + fract(time) * 13.0) - 0.5;
    float2 cell = float2(floor(fragCoord.x / 24.0), fragCoord.y);
    float streak = hash21(cell + fract(time) * 13.0) - 0.5;
    return float3(1.0 + mix(g, streak, 0.65) * (0.14 + 0.10 * high));
}

[[ stitchable ]] half4 grainTexture(
    float2 position,
    half4 color,
    float2 size,
    float time,
    float pulse,
    float energy,
    float high,
    float confidence,
    float drop,
    float bgR, float bgG, float bgB,
    float lightR, float lightG, float lightB,
    float2 focus,
    float lamp
) {
    float2 uv = position / size;
    float3 background = float3(bgR, bgG, bgB);
    float3 light = float3(lightR, lightG, lightB);

    float3 material = mix(grainCalm(position, time, high), grainLively(position, time, high), energyBlend(energy));
    float3 col = surface(uv, size, background, light, focus, lamp) * material;
    col += beatLift(uv, size, light, focus, pulse, confidence);
    col *= frame(uv);
    return half4(half3(clamp(dropDip(col, drop), 0.0, 1.0)), 1.0);
}

// MARK: - void (src/textures/void.ts)

// Lively face: a slow, zero-mean lean of the field. Calm is bare lacquer (1).
static float3 voidLively(float2 uv, float time) {
    float2 d = uv - 0.5;
    float a = time * 0.08;
    float tilt = dot(d, float2(cos(a), sin(a))) * 0.06;
    return float3(1.0 + tilt);
}

[[ stitchable ]] half4 voidTexture(
    float2 position,
    half4 color,
    float2 size,
    float time,
    float pulse,
    float energy,
    float confidence,
    float drop,
    float bgR, float bgG, float bgB,
    float lightR, float lightG, float lightB,
    float2 focus,
    float lamp
) {
    float2 uv = position / size;
    float3 background = float3(bgR, bgG, bgB);
    float3 light = float3(lightR, lightG, lightB);

    float3 material = mix(float3(1.0), voidLively(uv, time), energyBlend(energy));
    float3 col = voidSurface(uv, size, background, light, focus, lamp) * material;
    col += beatLift(uv, size, light, focus, pulse, confidence);
    col *= frame(uv);
    return half4(half3(clamp(dropDip(col, drop), 0.0, 1.0)), 1.0);
}

// MARK: - scan (src/textures/scan.ts)

// 1 px dark, 1 px light; a full pulse shifts the pattern by one line.
static float scanDark(float2 fragCoord, float pulse, float confidence) {
    return step(1.0, modFloor(fragCoord.y + clamp(pulse, 0.0, 1.0) * confidence, 2.0));
}

// Calm face: even lines.
static float3 scanCalm(float2 fragCoord, float pulse, float confidence, float mid) {
    return float3(1.0 - scanDark(fragCoord, pulse, confidence) * (0.18 + 0.12 * mid));
}

// Lively face: the lines are dashes of uneven depth that crawl sideways.
static float3 scanLively(float2 fragCoord, float time, float pulse, float confidence, float mid) {
    float2 cell = float2(floor((fragCoord.x + time * 8.0) / 12.0), floor(fragCoord.y / 2.0));
    float weight = 0.5 + hash21(cell);
    return float3(1.0 - scanDark(fragCoord, pulse, confidence) * weight * (0.18 + 0.12 * mid));
}

[[ stitchable ]] half4 scanTexture(
    float2 position,
    half4 color,
    float2 size,
    float time,
    float pulse,
    float energy,
    float mid,
    float confidence,
    float drop,
    float bgR, float bgG, float bgB,
    float lightR, float lightG, float lightB,
    float2 focus,
    float lamp
) {
    float2 uv = position / size;
    float3 background = float3(bgR, bgG, bgB);
    float3 light = float3(lightR, lightG, lightB);

    float3 material = mix(
        scanCalm(position, pulse, confidence, mid),
        scanLively(position, time, pulse, confidence, mid),
        energyBlend(energy)
    );
    float3 col = surface(uv, size, background, light, focus, lamp) * material;
    col += beatLift(uv, size, light, focus, pulse, confidence);
    col *= frame(uv);
    return half4(half3(clamp(dropDip(col, drop), 0.0, 1.0)), 1.0);
}
