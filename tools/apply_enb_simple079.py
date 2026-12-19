#!/usr/bin/env python3
"""Apply the supported Simple 0.79 SweetFX effects to x86recomp's Metal renderer."""
from pathlib import Path

root = Path("vendor/x86recomp/src/runtime/gfx")

# The colour grade is applied in the final Metal output pass.
path = root / "output_curve.h"
source = path.read_text()

old_enum = "enum Kind { kNone, kBt709, kPower } kind = kNone;"
new_enum = "enum Kind { kNone, kBt709, kPower, kSimple079 } kind = kNone;"
if old_enum in source:
    source = source.replace(old_enum, new_enum, 1)
elif new_enum not in source:
    raise SystemExit("Simple 0.79: OutputCurve::Kind declaration changed; refusing an unsafe patch.")

old_parse = '  if (!std::strcmp(s, "bt709")) {\n    c.kind = OutputCurve::kBt709;\n    return c;\n  }'
new_parse = old_parse + '\n  if (!std::strcmp(s, "simple079")) {\n    c.kind = OutputCurve::kSimple079;\n    return c;\n  }'
if old_parse in source:
    source = source.replace(old_parse, new_parse, 1)
elif 'std::strcmp(s, "simple079")' not in source:
    raise SystemExit("Simple 0.79: output curve parser changed; refusing an unsafe patch.")

old_shader = """  if (mode == 2.0) return pow(c, exponent);
  return c;"""
new_shader = """  if (mode == 2.0) return pow(c, exponent);
  if (mode == 3.0) {
    // SweetFX settings from the supplied Simple 0.79 preset:
    // Defog 0.10, FogColor (0, 0.07, 0.15), Exposure 0.06,
    // LiftGammaGain gamma 1.143, Curves formula 7 at 0.30 blend.
    c = saturate(c - float3(0.0, 0.07, 0.15) * 0.10);
    c = saturate(c * exp2(0.06));
    c = pow(c, float3(1.0 / 1.143));
    const float luma = dot(c, float3(0.2126, 0.7152, 0.0722));
    const float curved = ((luma - 0.5) /
        ((0.5 / (4.0 / 3.0)) + abs((luma - 0.5) * 1.25))) + 0.5;
    return saturate(mix(c, c + (curved - luma), 0.30));
  }
  return c;"""
if old_shader in source:
    source = source.replace(old_shader, new_shader, 1)
elif "SweetFX settings from the supplied Simple 0.79 preset" not in source:
    raise SystemExit("Simple 0.79: output curve shader changed; refusing an unsafe patch.")
path.write_text(source)

# SweetFX LumaSharpen 1.3, Pattern 1, offset_bias=1.0, strength=1.30,
# clamp=0.080. The renderer runs SMAA before this final output pass.
metal = root / "metal_device.mm"
ms = metal.read_text()
old_pass = """fragment float4 quad_curve_fs(QuadOut in [[stage_in]], texture2d<float> tex [[texture(0)]],
                              sampler s [[sampler(0)]], constant float4* r [[buffer(0)]]) {
  const float4 c = tex.sample(s, in.uv, level(r[2].x));
  return float4(output_curve(c.rgb, r[2].y, r[2].z), c.a);
}"""
new_pass = """fragment float4 quad_curve_fs(QuadOut in [[stage_in]], texture2d<float> tex [[texture(0)]],
                              sampler s [[sampler(0)]], constant float4* r [[buffer(0)]]) {
  const float4 c = tex.sample(s, in.uv, level(r[2].x));
  if (r[2].y == 3.0) {
    // SweetFX LumaSharpen Pattern 1: average the NW and SE taps at 1/3 px.
    const float2 px = float2(1.0 / float(tex.get_width(uint(r[2].x))),
                             1.0 / float(tex.get_height(uint(r[2].x))));
    const float3 nw = tex.sample(s, in.uv + px / 3.0, level(r[2].x)).rgb;
    const float3 se = tex.sample(s, in.uv - px / 3.0, level(r[2].x)).rgb;
    const float3 blur = (nw + se) * 0.5;
    const float3 sharp = c.rgb - blur;
    const float delta = clamp(dot(sharp, float3(0.2126, 0.7152, 0.0722)) * (1.30 * 1.5),
                              -0.080, 0.080);
    return float4(output_curve(c.rgb + delta, r[2].y, r[2].z), c.a);
  }
  return float4(output_curve(c.rgb, r[2].y, r[2].z), c.a);
}"""
if old_pass in ms:
    ms = ms.replace(old_pass, new_pass, 1)
elif "SweetFX LumaSharpen Pattern 1" not in ms:
    raise SystemExit("Simple 0.79: Metal quad output shader changed; refusing an unsafe patch.")
metal.write_text(ms)
print("Applied Simple 0.79 colour grading and LumaSharpen to x86recomp Metal output.")
