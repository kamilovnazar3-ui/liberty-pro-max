#!/usr/bin/env python3
"""Apply the Simple 0.79 SweetFX colour-grade profile to x86recomp's Metal output curve."""
from pathlib import Path

path = Path("vendor/x86recomp/src/runtime/gfx/output_curve.h")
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
print("Applied Simple 0.79 Metal colour grading to x86recomp.")
