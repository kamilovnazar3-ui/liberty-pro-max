#import "trainer_glass_metal.h"

#import <QuartzCore/CAMetalLayer.h>
#import <QuartzCore/QuartzCore.h>
#import <Metal/Metal.h>

#include <algorithm>
#include <atomic>
#include <array>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <dlfcn.h>
#include <vector>

namespace {

constexpr NSUInteger kMaxGlassShapes = 12;

struct GlassUniforms {
  float size[2];
  float dpr;
  uint32_t count;
  float rects[kMaxGlassShapes][4];
  float tints[kMaxGlassShapes][4];
  float radii[kMaxGlassShapes];
  float params[8];
  float press[4];
};

static const char kGlassShader[] = R"METAL(
#include <metal_stdlib>
using namespace metal;

struct GlassUniforms {
  float2 size;
  float dpr;
  uint count;
  float4 rects[12];
  float4 tints[12];
  float radii[12];
  float params[8];
  float4 press;
};

struct GlassVertexOut {
  float4 position [[position]];
  float2 uv;
};

vertex GlassVertexOut trainer_glass_vs(uint vertexId [[vertex_id]]) {
  constexpr float2 positions[4] = {
    float2(-1.0,  1.0), float2( 1.0,  1.0),
    float2(-1.0, -1.0), float2( 1.0, -1.0)
  };
  constexpr float2 uvs[4] = {
    float2(0.0, 0.0), float2(1.0, 0.0),
    float2(0.0, 1.0), float2(1.0, 1.0)
  };
  GlassVertexOut out;
  out.position = float4(positions[vertexId], 0.0, 1.0);
  out.uv = uvs[vertexId];
  return out;
}

float roundedRectSdf(float2 p, float4 rect, float radius) {
  float2 halfSize = rect.zw * 0.5;
  float2 q = abs(p - (rect.xy + halfSize)) - (halfSize - float2(radius));
  return length(max(q, float2(0.0))) + min(max(q.x, q.y), 0.0) - radius;
}

float smoothMin(float a, float b, float k) {
  float h = max(k - abs(a - b), 0.0) / max(k, 0.001);
  return min(a, b) - h * h * k * 0.25;
}

float4 shapeRect(uint i, constant GlassUniforms& u) {
  float4 rect = u.rects[i];
  if (i == uint(max(u.press.x, 0.0)) && u.press.y > 1.0001) {
    float2 center = rect.xy + rect.zw * 0.5;
    rect.zw *= u.press.y;
    rect.xy = center - rect.zw * 0.5;
  }
  return rect;
}

float shapeField(float2 p, constant GlassUniforms& u) {
  float d = 100000.0;
  for (uint i = 0; i < 12; ++i) {
    if (i >= u.count) break;
    d = smoothMin(d, roundedRectSdf(p, shapeRect(i, u), u.radii[i]), u.params[4]);
  }
  return d;
}

float3 blurAt(texture2d<float> image, sampler smp, float2 uv,
              float2 pointSize, float radius) {
  float3 sum = float3(0.0);
  for (uint i = 0; i < 8; ++i) {
    float angle = float(i) * 2.39996;
    float r = sqrt((float(i) + 0.5) / 8.0) * radius;
    float2 delta = float2(cos(angle), sin(angle)) * r / pointSize;
    sum += image.sample(smp, clamp(uv + delta, float2(0.0), float2(1.0))).rgb;
  }
  return sum * 0.125;
}

fragment float4 trainer_glass_fs(GlassVertexOut in [[stage_in]],
                                 texture2d<float> gameFrame [[texture(0)]],
                                 sampler linearSampler [[sampler(0)]],
                                 constant GlassUniforms& u [[buffer(0)]]) {
  float2 p = in.position.xy / max(u.dpr, 1.0);
  float d = shapeField(p, u);
  if (d >= 0.7) return float4(0.0);

  float nearestDistance = 100000.0;
  uint nearest = 0;
  for (uint i = 0; i < 12; ++i) {
    if (i >= u.count) break;
    float candidate = roundedRectSdf(p, shapeRect(i, u), u.radii[i]);
    if (candidate < nearestDistance) {
      nearestDistance = candidate;
      nearest = i;
    }
  }

  float insideDepth = max(-d, 0.0);
  float2 gx = float2(
    shapeField(p + float2(1.0, 0.0), u) - shapeField(p - float2(1.0, 0.0), u),
    shapeField(p + float2(0.0, 1.0), u) - shapeField(p - float2(0.0, 1.0), u)
  );
  float2 normal = gx / max(length(gx), 0.00001);
  float4 nearestRect = shapeRect(nearest, u);
  float2 center = nearestRect.xy + nearestRect.zw * 0.5;

  float t = clamp(insideDepth / max(u.params[1], 0.001), 0.0, 1.0);
  float2 offset = normal * u.params[0] * pow(1.0 - t, 2.5);
  float2 magnify = (center - p) * u.params[5];
  float magnifyLength = length(magnify);
  if (magnifyLength > 26.0) magnify *= 26.0 / magnifyLength;
  offset += magnify;

  float2 uv = p / u.size;
  float blur = u.params[2];
  float dispersion = u.params[3] * 0.45;
  float3 red = blurAt(gameFrame, linearSampler,
                      uv + offset * (1.0 + dispersion) / u.size, u.size, blur);
  float3 green = blurAt(gameFrame, linearSampler,
                        uv + offset / u.size, u.size, blur);
  float3 blue = blurAt(gameFrame, linearSampler,
                       uv + offset * (1.0 - dispersion) / u.size, u.size, blur);
  float3 color = float3(red.r, green.g, blue.b);

  float luminance = dot(color, float3(0.299, 0.587, 0.114));
  color = mix(float3(luminance), color, 1.45);

  float4 tint = u.tints[nearest];
  color = mix(color, tint.rgb, clamp(tint.a, 0.0, 1.0));
  color *= 1.0 - 0.06 * exp(-insideDepth / 14.0);

  float ndl = dot(normal, normalize(float2(-1.0, -1.0)));
  float rim = exp(-insideDepth / 1.6) *
      (0.2 + 0.9 * pow(max(ndl, 0.0), 2.0) +
       0.45 * pow(max(-ndl, 0.0), 2.0));
  rim += exp(-insideDepth / 9.0) * 0.07 * (0.5 + 0.5 * ndl);
  color += rim;

  float coverage = 1.0 - smoothstep(-0.7, 0.7, d);
  return float4(color * coverage, coverage);
}
)METAL";

static GtaivTrainerGlassMetalView* g_activeGlassView = nil;
static std::atomic<bool> g_glass_has_shapes{false};

static void ReleaseCaptureToken(void* token) {
  if (!token) return;
  using ReleaseFunction = void (*)(void*);
  auto release = reinterpret_cast<ReleaseFunction>(
      dlsym(RTLD_DEFAULT, "GtaivTrainerGlassReleaseSource"));
  if (release) release(token);
}

}  // namespace

@interface GtaivTrainerGlassMetalView () {
  id<MTLDevice> _device;
  id<MTLCommandQueue> _queue;
  id<MTLRenderPipelineState> _pipeline;
  id<MTLSamplerState> _sampler;
  id<MTLTexture> _sourceTexture;
  CGSize _sourceSize;
  std::vector<TrainerGlassShape> _shapes;
  CGFloat _buttonScale;
  CGFloat _buttonScaleVelocity;
  CGFloat _buttonScaleTarget;
  CFTimeInterval _lastSpringTime;
  CGFloat _buttonScale = 1.0;
  CGFloat _buttonVelocity = 0.0;
  CFTimeInterval _lastButtonTick = 0.0;
  BOOL _buttonPressed = NO;
}
@end

@implementation GtaivTrainerGlassMetalView

+ (Class)layerClass {
  return CAMetalLayer.class;
}

- (instancetype)initWithFrame:(CGRect)frame {
  if ((self = [super initWithFrame:frame])) {
    self.backgroundColor = UIColor.clearColor;
    self.opaque = NO;
    self.userInteractionEnabled = NO;
    self.contentScaleFactor = UIScreen.mainScreen.scale;
    CAMetalLayer* metalLayer = (CAMetalLayer*)self.layer;
    metalLayer.opaque = NO;
    metalLayer.pixelFormat = MTLPixelFormatBGRA8Unorm;
    metalLayer.framebufferOnly = YES;
    metalLayer.maximumDrawableCount = 2;
    metalLayer.contentsScale = self.contentScaleFactor;
    metalLayer.backgroundColor = UIColor.clearColor.CGColor;
    _buttonScale = 1.0;
    _buttonScaleVelocity = 0.0;
    _buttonScaleTarget = 1.0;
    _lastSpringTime = CACurrentMediaTime();
    g_activeGlassView = self;
  }
  return self;
}

- (void)dealloc {
  if (g_activeGlassView == self) g_activeGlassView = nil;
}

- (void)layoutSubviews {
  [super layoutSubviews];
  CGFloat scale = self.window.screen.scale ?: UIScreen.mainScreen.scale;
  if (scale < 1.0) scale = 1.0;
  self.contentScaleFactor = scale;
  CAMetalLayer* metalLayer = (CAMetalLayer*)self.layer;
  metalLayer.contentsScale = scale;
  metalLayer.drawableSize = CGSizeMake(CGRectGetWidth(self.bounds) * scale,
                                       CGRectGetHeight(self.bounds) * scale);
}

- (BOOL)prepareMetalForDevice:(id<MTLDevice>)device queue:(id<MTLCommandQueue>)queue {
  if (!device || !queue) return NO;
  if (_device == device && _queue == queue && _pipeline && _sampler) return YES;

  _device = device;
  _queue = queue;
  _pipeline = nil;
  _sampler = nil;

  NSError* error = nil;
  id<MTLLibrary> library = [_device newLibraryWithSource:
      [NSString stringWithUTF8String:kGlassShader] options:nil error:&error];
  if (!library) {
    NSLog(@"gtaiv: Liquid Glass Metal shader compile failed: %@", error);
    return NO;
  }

  MTLRenderPipelineDescriptor* descriptor = [MTLRenderPipelineDescriptor new];
  descriptor.vertexFunction = [library newFunctionWithName:@"trainer_glass_vs"];
  descriptor.fragmentFunction = [library newFunctionWithName:@"trainer_glass_fs"];
  descriptor.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
  MTLRenderPipelineColorAttachmentDescriptor* color = descriptor.colorAttachments[0];
  color.blendingEnabled = YES;
  color.rgbBlendOperation = MTLBlendOperationAdd;
  color.alphaBlendOperation = MTLBlendOperationAdd;
  color.sourceRGBBlendFactor = MTLBlendFactorOne;
  color.destinationRGBBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
  color.sourceAlphaBlendFactor = MTLBlendFactorOne;
  color.destinationAlphaBlendFactor = MTLBlendFactorOneMinusSourceAlpha;

  error = nil;
  _pipeline = [_device newRenderPipelineStateWithDescriptor:descriptor error:&error];
  if (!_pipeline) {
    NSLog(@"gtaiv: Liquid Glass Metal pipeline creation failed: %@", error);
    return NO;
  }

  MTLSamplerDescriptor* samplerDescriptor = [MTLSamplerDescriptor new];
  samplerDescriptor.minFilter = MTLSamplerMinMagFilterLinear;
  samplerDescriptor.magFilter = MTLSamplerMinMagFilterLinear;
  samplerDescriptor.sAddressMode = MTLSamplerAddressModeClampToEdge;
  samplerDescriptor.tAddressMode = MTLSamplerAddressModeClampToEdge;
  _sampler = [_device newSamplerStateWithDescriptor:samplerDescriptor];
  return _sampler != nil;
}

- (void)setButtonPressed:(BOOL)pressed {
  _buttonScaleTarget = pressed ? 1.14 : 1.0;
  [self renderLatestFrame];
}

- (void)updateButtonSpring {
  CFTimeInterval now = CACurrentMediaTime();
  CGFloat remaining = (CGFloat)std::clamp<CFTimeInterval>(now - _lastSpringTime, 0.0, 0.05);
  _lastSpringTime = now;
  // Substeps preserve the reference k=170 / c=11 spring at 24 FPS.
  while (remaining > 0.0) {
    CGFloat dt = std::min<CGFloat>(remaining, 1.0 / 120.0);
    CGFloat acceleration = (_buttonScaleTarget - _buttonScale) * 170.0
        - _buttonScaleVelocity * 11.0;
    _buttonScaleVelocity += acceleration * dt;
    _buttonScale += _buttonScaleVelocity * dt;
    remaining -= dt;
  }
  if (std::abs(_buttonScale - _buttonScaleTarget) < 0.0005 &&
      std::abs(_buttonScaleVelocity) < 0.01) {
    _buttonScale = _buttonScaleTarget;
    _buttonScaleVelocity = 0.0;
  }
}

- (void)setGlassShapes:(const std::vector<TrainerGlassShape>&)shapes {
  _shapes = shapes;
  if (_shapes.size() > kMaxGlassShapes) _shapes.resize(kMaxGlassShapes);
  g_glass_has_shapes.store(!_shapes.empty(), std::memory_order_release);
}

- (void)setButtonPressed:(BOOL)pressed {
  _buttonPressed = pressed;
}

- (CGFloat)advanceButtonSpring {
  const CFTimeInterval now = CACurrentMediaTime();
  const CGFloat dt = _lastButtonTick > 0.0
      ? std::clamp<CGFloat>(now - _lastButtonTick, 1.0 / 240.0, 0.05)
      : 1.0 / 60.0;
  _lastButtonTick = now;
  const CGFloat target = _buttonPressed ? 1.14 : 1.0;
  const CGFloat acceleration = (target - _buttonScale) * 170.0 - _buttonVelocity * 11.0;
  _buttonVelocity += acceleration * dt;
  _buttonScale += _buttonVelocity * dt;
  if (std::fabs(_buttonScale - target) < 0.0005 &&
      std::fabs(_buttonVelocity) < 0.01) {
    _buttonScale = target;
    _buttonVelocity = 0.0;
  }
  return _buttonScale;
}

- (void)publishFrame:(id<MTLTexture>)texture
              device:(id<MTLDevice>)device
               queue:(id<MTLCommandQueue>)queue
          sourceSize:(CGSize)sourceSize
        releaseToken:(void*)releaseToken {
  if (!texture || ![self prepareMetalForDevice:device queue:queue]) {
    ReleaseCaptureToken(releaseToken);
    return;
  }
  _sourceTexture = texture;
  _sourceSize = sourceSize;
  [self renderLatestFrameWithReleaseToken:releaseToken];
}

- (void)renderLatestFrame {
  [self renderLatestFrameWithReleaseToken:nullptr];
}

- (void)renderLatestFrameWithReleaseToken:(void*)releaseToken {
  if (!_sourceTexture || !_pipeline || !_queue || _shapes.empty() ||
      CGRectGetWidth(self.bounds) < 1.0 || CGRectGetHeight(self.bounds) < 1.0) {
    ReleaseCaptureToken(releaseToken);
    return;
  }

  CAMetalLayer* metalLayer = (CAMetalLayer*)self.layer;
  CGFloat scale = metalLayer.contentsScale ?: UIScreen.mainScreen.scale;
  metalLayer.drawableSize = CGSizeMake(CGRectGetWidth(self.bounds) * scale,
                                       CGRectGetHeight(self.bounds) * scale);
  id<CAMetalDrawable> drawable = [metalLayer nextDrawable];
  if (!drawable) {
    ReleaseCaptureToken(releaseToken);
    return;
  }

  id<MTLCommandBuffer> commandBuffer = [_queue commandBuffer];
  if (!commandBuffer) {
    ReleaseCaptureToken(releaseToken);
    return;
  }

  MTLRenderPassDescriptor* pass = [MTLRenderPassDescriptor renderPassDescriptor];
  pass.colorAttachments[0].texture = drawable.texture;
  pass.colorAttachments[0].loadAction = MTLLoadActionClear;
  pass.colorAttachments[0].storeAction = MTLStoreActionStore;
  pass.colorAttachments[0].clearColor = MTLClearColorMake(0.0, 0.0, 0.0, 0.0);

  id<MTLRenderCommandEncoder> encoder = [commandBuffer renderCommandEncoderWithDescriptor:pass];
  if (!encoder) {
    ReleaseCaptureToken(releaseToken);
    return;
  }

  [self updateButtonSpring];
  GlassUniforms uniforms{};
  uniforms.size[0] = (float)CGRectGetWidth(self.bounds);
  uniforms.size[1] = (float)CGRectGetHeight(self.bounds);
  uniforms.dpr = (float)scale;
  uniforms.count = (uint32_t)std::min(_shapes.size(), kMaxGlassShapes);

  for (uint32_t i = 0; i < uniforms.count; ++i) {
    const TrainerGlassShape& shape = _shapes[i];
    CGRect rect = shape.rect;
    CGFloat radius = shape.radius;
    // The button is inserted first in the shape list; its glass expands with
    // the same spring as the visible IV capsule.
    if (i == 0) {
      CGFloat w = rect.size.width * _buttonScale;
      CGFloat h = rect.size.height * _buttonScale;
      rect = CGRectMake(rect.midX - w * 0.5, rect.midY - h * 0.5, w, h);
      radius *= _buttonScale;
    }
    uniforms.rects[i][0] = (float)rect.origin.x;
    uniforms.rects[i][1] = (float)rect.origin.y;
    uniforms.rects[i][2] = (float)rect.size.width;
    uniforms.rects[i][3] = (float)rect.size.height;
    std::memcpy(uniforms.tints[i], shape.tint, sizeof(shape.tint));
    uniforms.radii[i] = (float)radius;
  }

  // Reference values from Liquid Glass_ жидкое стекло.html:
  // 32 px refraction, 28 px bezel, 8 px blur, 0.35 dispersion,
  // 24 px smooth-min merge, and 0.09 magnification.
  uniforms.params[0] = 32.0f;
  uniforms.params[1] = 28.0f;
  uniforms.params[2] = 8.0f;
  uniforms.params[3] = 0.35f;
  uniforms.params[4] = 24.0f;
  uniforms.params[5] = 0.09f;
  uniforms.press[0] = 0.0f;  // the IV shortcut is shape zero when visible
  uniforms.press[1] = (float)[self advanceButtonSpring];

  [encoder setRenderPipelineState:_pipeline];
  [encoder setFragmentTexture:_sourceTexture atIndex:0];
  [encoder setFragmentSamplerState:_sampler atIndex:0];
  [encoder setFragmentBytes:&uniforms length:sizeof(uniforms) atIndex:0];
  [encoder drawPrimitives:MTLPrimitiveTypeTriangleStrip vertexStart:0 vertexCount:4];
  [encoder endEncoding];

  // The source is captured by the command buffer until its sampling has finished.
  id<MTLTexture> sourceForCommand = _sourceTexture;
  _sourceTexture = nil;
  [commandBuffer addCompletedHandler:^(id<MTLCommandBuffer> completed) {
    (void)completed;
    (void)sourceForCommand;
    // The game renderer owns a bounded capture ring. Return this slot only
    // after the glass fragment shader has stopped sampling it.
    ReleaseCaptureToken(releaseToken);
  }];
  [commandBuffer presentDrawable:drawable];
  [commandBuffer commit];
}

@end

extern "C" bool GtaivTrainerGlassIsActive(void) {
  return g_glass_has_shapes.load(std::memory_order_acquire);
}

extern "C" void GtaivTrainerGlassPublishFrame(void* texture, void* device, void* queue,
                                               int width, int height, void* releaseToken) {
  id<MTLTexture> source = (__bridge id<MTLTexture>)texture;
  id<MTLDevice> metalDevice = (__bridge id<MTLDevice>)device;
  id<MTLCommandQueue> commandQueue = (__bridge id<MTLCommandQueue>)queue;
  CGSize sourceSize = CGSizeMake(MAX(0, width), MAX(0, height));

  dispatch_async(dispatch_get_main_queue(), ^{
    GtaivTrainerGlassMetalView* view = g_activeGlassView;
    if (view) {
      [view publishFrame:source device:metalDevice queue:commandQueue
              sourceSize:sourceSize releaseToken:releaseToken];
    } else {
      ReleaseCaptureToken(releaseToken);
    }
  });
}
