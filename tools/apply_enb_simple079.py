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

# A depth-based SSAO approximation for the TAA scene composite. This is
# deliberately gated by GTAIV_ENB_SIMPLE079 and runs before the HUD.
metal = root / "metal_device.mm"
ms = metal.read_text()

old_taa = """  uint reversed;   // depth stored as 1 - d (m takes it so): the nearest is the largest
};"""
new_taa = """  uint reversed;   // depth stored as 1 - d (m takes it so): the nearest is the largest
  float near_plane, far_plane, ao_strength, ao_radius;
};"""
if old_taa in ms:
    ms = ms.replace(old_taa, new_taa, 1)
elif "float near_plane, far_plane, ao_strength, ao_radius;" not in ms:
    raise SystemExit("Simple 0.79 SSAO: TaaParams declaration changed; refusing an unsafe patch.")

old_kernel = """  const int2 last = int2(size) - 1;
  half3 mean = 0.0h, sq = 0.0h;"""
new_kernel = """  const int2 last = int2(size) - 1;
  // Simple 0.79 SSAO: eight depth taps around the current scene pixel.
  // Linearise the stored D3D depth, accounting for the renderer's reversed Z.
  float ao = 1.0;
  if (p.ao_strength > 0.0 && p.near_plane > 0.0 && p.far_plane > p.near_plane) {
    const float raw = depth.read(gid);
    const float z01 = p.reversed != 0 ? 1.0 - raw : raw;
    const float denom = max(p.far_plane - z01 * (p.far_plane - p.near_plane), 1.0e-5);
    const float z = (p.near_plane * p.far_plane) / denom;
    if (z < p.far_plane * 0.999) {
      constexpr int2 dirs[8] = {
        int2(-1, -1), int2(0, -1), int2(1, -1), int2(1, 0),
        int2(1, 1), int2(0, 1), int2(-1, 1), int2(-1, 0)
      };
      float occlusion = 0.0;
      for (uint i = 0; i < 8; i++) {
        const int radius = int(max(1.0, p.ao_radius + ((i & 1u) != 0u ? 1.0 : -1.0)));
        const int2 q = clamp(int2(gid) + dirs[i] * radius, 0, last);
        const float nr = depth.read(uint2(q));
        const float nd = p.reversed != 0 ? 1.0 - nr : nr;
        const float nz = (p.near_plane * p.far_plane) /
          max(p.far_plane - nd * (p.far_plane - p.near_plane), 1.0e-5);
        const float delta = z - nz;
        const float bias = max(0.015, z * 0.002);
        const float horizon = saturate((delta - bias) / (z * 0.10 + 0.15));
        const float attenuation = saturate(1.0 - max(delta, 0.0) / (z * 0.45 + 0.5));
        occlusion += horizon * attenuation;
      }
      ao = 1.0 - saturate(occlusion * (0.045 * p.ao_strength));
    }
  }
  const half ao_half = half(ao);
  half3 mean = 0.0h, sq = 0.0h;"""
if old_kernel in ms:
    ms = ms.replace(old_kernel, new_kernel, 1)
elif "Simple 0.79 SSAO: eight depth taps" not in ms:
    raise SystemExit("Simple 0.79 SSAO: TAA kernel insertion point changed; refusing an unsafe patch.")

old_cur = """  const half3 cur = half3(filtered / wsum);
  half3 res = cur;"""
new_cur = """  // Keep the temporal clipping statistics in the unoccluded colour space.
  // Only the current-frame sample is darkened; the history then converges
  // toward the same AO result instead of being multiplied repeatedly.
  const half3 cur = half3(filtered / wsum) * ao_half;
  half3 res = cur;"""
if old_cur in ms:
    ms = ms.replace(old_cur, new_cur, 1)
elif "Only the current-frame sample is darkened" not in ms:
    raise SystemExit("Simple 0.79 SSAO: TAA resolve point changed; refusing an unsafe patch.")

old_tp = """        uint32_t reset, direct, reversed, pad;
      } tp = {};
      static_assert(sizeof tp == 112);"""
new_tp = """        uint32_t reset, direct, reversed, pad;
        float near_plane, far_plane, ao_strength, ao_radius;
      } tp = {};
      static_assert(sizeof tp == 128);"""
if old_tp in ms:
    ms = ms.replace(old_tp, new_tp, 1)
elif "static_assert(sizeof tp == 128);" not in ms:
    raise SystemExit("Simple 0.79 SSAO: CPU TaaParams layout changed; refusing an unsafe patch.")

old_setup = """      const bool reversed = ReversedDepth(scene_depth_.pixelFormat);
      tp.reversed = reversed ? 1 : 0;
      tp.reset = CameraMotion(tp.m, reversed) ? 1 : 0;"""
new_setup = """      const bool reversed = ReversedDepth(scene_depth_.pixelFormat);
      tp.reversed = reversed ? 1 : 0;
      tp.reset = CameraMotion(tp.m, reversed) ? 1 : 0;
      const char* simple079 = std::getenv("GTAIV_ENB_SIMPLE079");
      double ao_near = 0.0, ao_far = 0.0;
      static bool simple079_ao_active_logged = false;
      static bool simple079_ao_unavailable_logged = false;
      if (simple079 && std::strcmp(simple079, "1") == 0) {
        if (NearFar(vp_cur_, &ao_near, &ao_far)) {
          tp.near_plane = float(ao_near);
          tp.far_plane = float(ao_far);
          tp.ao_strength = 1.8f;
          tp.ao_radius = 6.0f;
          if (!simple079_ao_active_logged) {
            std::fprintf(stderr, "gfx: Simple 0.79 SSAO active near=%.3f far=%.1f strength=%.1f radius=%.1f\\n",
                         ao_near, ao_far, double(tp.ao_strength), double(tp.ao_radius));
            simple079_ao_active_logged = true;
          }
        } else if (!simple079_ao_unavailable_logged) {
          std::fprintf(stderr, "gfx: Simple 0.79 SSAO disabled: camera near/far planes unavailable\\n");
          simple079_ao_unavailable_logged = true;
        }
      }"""
if old_setup in ms:
    ms = ms.replace(old_setup, new_setup, 1)
elif "tp.ao_strength = 1.8f;" not in ms:
    raise SystemExit("Simple 0.79 SSAO: TAA parameter setup changed; refusing an unsafe patch.")

old_log = """      else if (output_curve_.kind == OutputCurve::kPower)
        std::fprintf(stderr, "gfx: output curve: power %.2f\\n", output_curve_.exponent);"""
new_log = old_log + """
      else if (output_curve_.kind == OutputCurve::kSimple079)
        std::fprintf(stderr, "gfx: Simple 0.79 Metal colour grade and LumaSharpen active\\n");"""
if old_log in ms:
    ms = ms.replace(old_log, new_log, 1)
elif "Simple 0.79 Metal colour grade and LumaSharpen active" not in ms:
    raise SystemExit("Simple 0.79: renderer diagnostics anchor changed; refusing an unsafe patch.")

metal.write_text(ms)

print("Applied Simple 0.79 colour grading, LumaSharpen and TAA depth-based SSAO to x86recomp Metal output.")
