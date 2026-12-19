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
if 'std::strcmp(s, "simple079")' not in source:
    if old_parse not in source:
        raise SystemExit("Simple 0.79: output curve parser changed; refusing an unsafe patch.")
    source = source.replace(old_parse, new_parse, 1)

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
if "SweetFX settings from the supplied Simple 0.79 preset" not in source:
    if old_shader not in source:
        raise SystemExit("Simple 0.79: output curve shader changed; refusing an unsafe patch.")
    source = source.replace(old_shader, new_shader, 1)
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
    // Apply the high-pass correction per channel. A scalar luma delta would
    // inject the same offset into R, G and B and shift neutral colours.
    const float3 delta = clamp(sharp * (1.30 * 1.5), float3(-0.080), float3(0.080));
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
legacy_taa = """  uint reversed;   // depth stored as 1 - d (m takes it so): the nearest is the largest
  float near_plane, far_plane, ao_strength, ao_radius;
};"""
new_taa = """  uint reversed;   // depth stored as 1 - d (m takes it so): the nearest is the largest
  uint pad;        // keep the CPU and Metal parameter layouts 16-byte aligned
  float near_plane, far_plane, ao_strength, ao_radius;
};"""
if old_taa in ms:
    ms = ms.replace(old_taa, new_taa, 1)
elif legacy_taa in ms:
    # Repair the first revision of this patch, which omitted the CPU-side pad.
    ms = ms.replace(legacy_taa, new_taa, 1)
elif new_taa not in ms:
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
new_cur = """  // The resolve operates in YCoCg: attenuate luminance only, preserving
  // Co/Cg chroma so AO does not desaturate the scene.
  // Keep temporal clipping statistics in the unoccluded colour space.
  half3 cur = half3(filtered / wsum);
  cur.x *= ao_half;
  half3 res = cur;"""
if old_cur in ms:
    ms = ms.replace(old_cur, new_cur, 1)
elif "The resolve operates in YCoCg: attenuate luminance only" not in ms:
    raise SystemExit("Simple 0.79 SSAO: TAA resolve point changed; refusing an unsafe patch.")

old_history_ao = """      h = mean + off / max(1.0h, max(ext.x, max(ext.y, ext.z)));
      // Apply this frame's AO to reprojected history too; otherwise the
      // unoccluded history progressively washes out the current-frame AO.
      h.x *= ao_half;
      const float moved = length(mv * float2(size));"""
new_history_ao = """      h = mean + off / max(1.0h, max(ext.x, max(ext.y, ext.z)));
      // History already contains the prior frame's AO. Do not multiply it
      // again: that would compound occlusion on every temporal accumulation.
      const float moved = length(mv * float2(size));"""
if old_history_ao in ms:
    ms = ms.replace(old_history_ao, new_history_ao, 1)
elif "History already contains the prior frame's AO" not in ms:
    # The pinned upstream revision has never multiplied AO into history.
    # Accept that pristine form as well as our already-patched form; only
    # reject an unexpected variant that could compound AO across frames.
    pristine_history = """      h = mean + off / max(1.0h, max(ext.x, max(ext.y, ext.z)));
      const float moved = length(mv * float2(size));"""
    if "h.x *= ao_half;" in ms or pristine_history not in ms:
        raise SystemExit("Simple 0.79 SSAO: temporal history insertion point changed; refusing an unsafe patch.")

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
if "tp.ao_strength = 1.8f;" not in ms:
    if old_setup not in ms:
        raise SystemExit("Simple 0.79 SSAO: TAA parameter setup changed; refusing an unsafe patch.")
    ms = ms.replace(old_setup, new_setup, 1)

old_log = """      else if (output_curve_.kind == OutputCurve::kPower)
        std::fprintf(stderr, "gfx: output curve: power %.2f\\n", output_curve_.exponent);"""
new_log = old_log + """
      else if (output_curve_.kind == OutputCurve::kSimple079)
        std::fprintf(stderr, "gfx: Simple 0.79 Metal colour grade and LumaSharpen active\\n");"""
if "Simple 0.79 Metal colour grade and LumaSharpen active" not in ms:
    if old_log not in ms:
        raise SystemExit("Simple 0.79: renderer diagnostics anchor changed; refusing an unsafe patch.")
    ms = ms.replace(old_log, new_log, 1)

# Add a separate depth-AO pass to the MetalFX temporal composite.
# TAA already applies AO inside taa_cs and is excluded to avoid double darkening.
shader_anchor = """
}
)";

constexpr uint32_t kClearVs"""
shader_add = """
}

// Simple 0.79 AO for composite paths which do not run taa_cs (notably MetalFX).
struct Simple079AO {
  float near_plane, far_plane;
  uint reversed, pad;
  float strength, radius;
};
fragment float4 simple079_ao_fs(TriOut in [[stage_in]], depth2d<float> depth [[texture(0)]],
                                constant Simple079AO& p [[buffer(0)]]) {
  constexpr sampler ns(filter::nearest, address::clamp_to_edge);
  const float raw = depth.sample(ns, in.uv);
  const float d = p.reversed != 0u ? 1.0 - raw : raw;
  if (d >= 0.99999) return float4(1.0);
  const float n = p.near_plane, f = p.far_plane;
  const float z = n * f / max(f - d * (f - n), 1.0e-5);
  const float2 texel = 1.0 / float2(float(depth.get_width()), float(depth.get_height()));
  const float2 dirs[8] = {
    float2(-1,-1), float2(0,-1), float2(1,-1), float2(1,0),
    float2(1,1), float2(0,1), float2(-1,1), float2(-1,0)
  };
  float occlusion = 0.0;
  for (uint i = 0; i < 8; ++i) {
    const float r = p.radius * ((i & 1u) != 0u ? 1.25 : 0.75);
    const float nd0 = depth.sample(ns, in.uv + dirs[i] * texel * r);
    const float nd = p.reversed != 0u ? 1.0 - nd0 : nd0;
    const float nz = n * f / max(f - nd * (f - n), 1.0e-5);
    const float delta = z - nz;
    const float bias = max(0.015, z * 0.002);
    const float horizon = saturate((delta - bias) / (z * 0.10 + 0.15));
    const float attenuation = saturate(1.0 - max(delta, 0.0) / (z * 0.45 + 0.5));
    occlusion += horizon * attenuation;
  }
  const float ao = 1.0 - saturate(occlusion * (0.045 * p.strength));
  return float4(ao, ao, ao, 1.0);
}
)";

constexpr uint32_t kClearVs"""
# The workflow intentionally runs this patcher twice. The anchor text is
# present more than once in some upstream shader bundles, so checking only the
# anchor would insert a second copy on the second pass. Treat the shader symbol
# as the idempotence guard and only insert when it is completely absent.
if "fragment float4 simple079_ao_fs" not in ms:
    if shader_anchor not in ms:
        raise SystemExit("Simple 0.79 AO shader anchor missing; refusing unsafe patch.")
    ms = ms.replace(shader_anchor, shader_add, 1)

member_anchor = "  id<MTLRenderPipelineState> fog_over_pipe_ = nil;  // FogOver"
member_add = member_anchor + """
  id<MTLRenderPipelineState> simple079_ao_pipe_ = nil;
  bool simple079_ao_failed_ = false;"""
if member_anchor in ms and "simple079_ao_pipe_ = nil" not in ms:
    ms = ms.replace(member_anchor, member_add, 1)
elif "simple079_ao_pipe_ = nil" not in ms:
    raise SystemExit("Simple 0.79 AO member anchor missing.")

call_anchor = "    FogOver();\n    BindTarget();  // the back buffer itself now"
if "Simple079AOOver();" not in ms:
    if call_anchor not in ms:
        raise SystemExit("Simple 0.79 AO composite anchor missing.")
    ms = ms.replace(call_anchor, "    Simple079AOOver();  // after MetalFX temporal composite, before fog and HUD\n" + call_anchor, 1)

method_anchor = "  // The volumetric fog (RtFog) over the finished scene in the back buffer,"
method_add = """  // Depth-based Simple 0.79 AO for MetalFX temporal composite.
  // Multiply the finished scene in place; no full-resolution colour copy is needed.
  void Simple079AOOver() {
    const char* enabled = std::getenv("GTAIV_ENB_SIMPLE079");
    if (!enabled || std::strcmp(enabled, "1") != 0 || upscaler_ != Upscaler::MetalFX ||
        simple079_ao_failed_ || !scene_depth_ || !backbuffer_ ||
        scene_depth_.textureType != MTLTextureType2D || scene_depth_.sampleCount != 1 ||
        scene_depth_.width == 0 || scene_depth_.height == 0 ||
        !(scene_depth_.usage & MTLTextureUsageShaderRead) || !HaveCamera())
      return;
    double near_plane = 0.0, far_plane = 0.0;
    if (!NearFar(vp_cur_, &near_plane, &far_plane) || !(near_plane > 0.0) || !(far_plane > near_plane))
      return;
    id<MTLTexture> back = backbuffer_;
    if (!simple079_ao_pipe_) {
      MTLRenderPipelineDescriptor* pd = [MTLRenderPipelineDescriptor new];
      pd.vertexFunction = [internal_lib_ newFunctionWithName:@"tri_vs"];
      pd.fragmentFunction = [internal_lib_ newFunctionWithName:@"simple079_ao_fs"];
      pd.colorAttachments[0].pixelFormat = back.pixelFormat;
      pd.colorAttachments[0].blendingEnabled = YES;
      pd.colorAttachments[0].rgbBlendOperation = MTLBlendOperationAdd;
      pd.colorAttachments[0].sourceRGBBlendFactor = MTLBlendFactorDestinationColor;
      pd.colorAttachments[0].destinationRGBBlendFactor = MTLBlendFactorZero;
      pd.colorAttachments[0].alphaBlendOperation = MTLBlendOperationAdd;
      pd.colorAttachments[0].sourceAlphaBlendFactor = MTLBlendFactorZero;
      pd.colorAttachments[0].destinationAlphaBlendFactor = MTLBlendFactorOne;
      NSError* err = nil;
      simple079_ao_pipe_ = [dev_ newRenderPipelineStateWithDescriptor:pd error:&err];
      if (!simple079_ao_pipe_) {
        simple079_ao_failed_ = true;
        WarnF("gfx: Simple 0.79 AO pass unavailable: %s\\n",
              err ? err.localizedDescription.UTF8String : "no pipeline");
        return;
      }
    }
    struct {
      float near_plane, far_plane;
      uint32_t reversed, pad;
      float strength, radius;
    } p = {float(near_plane), float(far_plane),
           ReversedDepth(scene_depth_.pixelFormat) ? 1u : 0u, 0u, 1.8f, 6.0f};
    static_assert(sizeof p == 24);
    // Rec stores the closure as raw bytes. Capture bridged raw pointers rather
    // than ARC-managed Objective-C references, which make its closure non-trivial.
    // Keep the Metal objects alive until the encoding batch has consumed
    // these unretained pointers.
    Keep(back);
    Keep(scene_depth_);
    Keep(simple079_ao_pipe_);
    void* back_raw = (__bridge void*)back;
    void* depth_raw = (__bridge void*)scene_depth_;
    void* pipe_raw = (__bridge void*)simple079_ao_pipe_;
    Rec([=, this] {
      id<MTLTexture> back_texture = (__bridge id<MTLTexture>)back_raw;
      id<MTLTexture> depth_texture = (__bridge id<MTLTexture>)depth_raw;
      id<MTLRenderPipelineState> pipeline = (__bridge id<MTLRenderPipelineState>)pipe_raw;
      MTLRenderPassDescriptor* rp = [MTLRenderPassDescriptor renderPassDescriptor];
      rp.colorAttachments[0].texture = back_texture;
      rp.colorAttachments[0].loadAction = MTLLoadActionLoad;
      rp.colorAttachments[0].storeAction = MTLStoreActionStore;
      id<MTLRenderCommandEncoder> e = TimedRender(cmd_, rp, "simple079 AO");
      [e setRenderPipelineState:pipeline];
      [e setFragmentTexture:depth_texture atIndex:0];
      [e setFragmentBytes:&p length:sizeof p atIndex:0];
      [e drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
      [e endEncoding];
    });
    static bool said = false;
    if (!said) {
      std::fprintf(stderr, "gfx: Simple 0.79 AO composite pass active (depth taps, strength 1.8)\\n");
      said = true;
    }
  }

""" + method_anchor;
if method_anchor in ms and "void Simple079AOOver()" not in ms:
    ms = ms.replace(method_anchor, method_add, 1)
elif "void Simple079AOOver()" not in ms:
    raise SystemExit("Simple 0.79 AO method anchor missing.")

metal.write_text(ms)
print("Applied Simple 0.79 colour grading, LumaSharpen, TAA SSAO and the MetalFX composite AO pass to x86recomp Metal output.")


# Keep the iOS frame cap responsive to thermal pressure without changing the player's saved choice.
present_path = Path("vendor/x86recomp/src/runtime/hle/present.cpp")
present_source = present_path.read_text()
include_anchor = '#include "runtime/watchdog.h"'
declaration = """#include <TargetConditionals.h>
#if defined(__APPLE__) && (TARGET_OS_IOS || TARGET_OS_TV)
extern "C" int GTAIVDynamicFpsLimit() __attribute__((weak_import));
#endif"""
if declaration not in present_source:
    if include_anchor not in present_source:
        raise SystemExit("Thermal FPS: present.cpp include anchor changed; refusing an unsafe patch.")
    present_source = present_source.replace(include_anchor, include_anchor + "\n\n" + declaration, 1)
old_limit = """  static const double limit_ns = [] {
    const char* e = Env("FPS_LIMIT");
    const double n = e ? std::atof(e) : 0.0;
    return n > 0 ? 1e9 / n : 0.0;
  }();
  if (limit_ns > 0) {"""
new_limit = """  static const double configured_limit_ns = [] {
    const char* e = Env("FPS_LIMIT");
    const double n = e ? std::atof(e) : 0.0;
    return n > 0 ? 1e9 / n : 0.0;
  }();
  double limit_ns = configured_limit_ns;
#if defined(__APPLE__) && (TARGET_OS_IOS || TARGET_OS_TV)
  // iOS thermal headroom is checked every presented frame, not just at launch.
  if (GTAIVDynamicFpsLimit) {
    const int dynamic_limit = GTAIVDynamicFpsLimit();
    limit_ns = dynamic_limit > 0 ? 1e9 / double(dynamic_limit) : 0.0;
  }
#endif
  if (limit_ns > 0) {"""
if old_limit in present_source:
    present_source = present_source.replace(old_limit, new_limit, 1)
elif "const int dynamic_limit = GTAIVDynamicFpsLimit();" not in present_source:
    raise SystemExit("Thermal FPS: present.cpp limiter changed; refusing an unsafe patch.")
present_path.write_text(present_source)
print("Applied live iOS thermal FPS pacing to x86recomp.")
