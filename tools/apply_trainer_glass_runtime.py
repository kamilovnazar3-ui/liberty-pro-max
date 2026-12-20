#!/usr/bin/env python3
"""Patch the pinned x86recomp Metal presenter to publish safe, shader-readable game frames."""

from pathlib import Path

path = Path("vendor/x86recomp/src/runtime/gfx/metal_device.mm")
source = path.read_text()

old_layer = "      layer_.framebufferOnly = YES;"
new_layer = """#if TARGET_OS_IOS && !TARGET_OS_TV
      // The trainer's separate Metal overlay samples a private copy of the
      // completed drawable. Keep this disabled on other Apple platforms.
      layer_.framebufferOnly = NO;
#else
      layer_.framebufferOnly = YES;
#endif"""
if old_layer not in source:
    raise SystemExit("Expected CAMetalLayer framebufferOnly assignment was not found.")
source = source.replace(old_layer, new_layer, 1)

old_include = "#include <unistd.h>"
new_include = "#include <unistd.h>\n#include <dlfcn.h>"
if old_include not in source:
    raise SystemExit("Expected unistd include was not found.")
source = source.replace(old_include, new_include, 1)

old_member = "  CAMetalLayer* layer_ = nil;"
new_member = """  CAMetalLayer* layer_ = nil;
#if TARGET_OS_IOS && !TARGET_OS_TV
  // Bounded hand-off slots: if the overlay falls behind, capture is skipped
  // rather than blocking the game's render/present path.
  std::atomic<bool> trainer_glass_busy_[3]{};
  __strong id<MTLTexture> trainer_glass_capture_[3] = {nil, nil, nil};
  NSUInteger trainer_glass_capture_width_[3]{};
  NSUInteger trainer_glass_capture_height_[3]{};
#endif"""
if old_member not in source:
    raise SystemExit("Expected Metal layer member was not found.")
source = source.replace(old_member, new_member, 1)

old_present = """    [e endEncoding];
    // When the display really showed it (what Metal's HUD graphs)."""
new_present = """    [e endEncoding];

#if TARGET_OS_IOS && !TARGET_OS_TV
    // The UIKit trainer is a separate overlay window. Give its Liquid Glass
    // shader the final composited game image, not an earlier scene buffer.
    using IsGlassActive = bool (*)(void);
    auto is_glass_active =
        reinterpret_cast<IsGlassActive>(dlsym(RTLD_DEFAULT, "GtaivTrainerGlassIsActive"));
    if (is_glass_active && is_glass_active()) {
      int glass_slot = -1;
      for (int i = 0; i < 3; ++i) {
        bool expected = false;
        if (trainer_glass_busy_[i].compare_exchange_strong(
                expected, true, std::memory_order_acq_rel)) {
          glass_slot = i;
          break;
        }
      }
      if (glass_slot >= 0) {
        const NSUInteger sw = NSUInteger(pw), sh = NSUInteger(ph);
        if (!trainer_glass_capture_[glass_slot] ||
            trainer_glass_capture_width_[glass_slot] != sw ||
            trainer_glass_capture_height_[glass_slot] != sh) {
          MTLTextureDescriptor* capture_desc =
              [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:drawable.texture.pixelFormat
                                                                 width:sw
                                                                height:sh
                                                             mipmapped:NO];
          capture_desc.storageMode = MTLStorageModePrivate;
          capture_desc.usage = MTLTextureUsageShaderRead | MTLTextureUsageBlitDestination;
          trainer_glass_capture_[glass_slot] = [dev_ newTextureWithDescriptor:capture_desc];
          trainer_glass_capture_width_[glass_slot] = sw;
          trainer_glass_capture_height_[glass_slot] = sh;
        }

        id<MTLTexture> capture = trainer_glass_capture_[glass_slot];
        id<MTLBlitCommandEncoder> glass_copy = capture ? [cmd_ blitCommandEncoder] : nil;
        if (glass_copy) {
          [glass_copy copyFromTexture:drawable.texture
                          sourceSlice:0
                          sourceLevel:0
                         sourceOrigin:MTLOriginMake(0, 0, 0)
                           sourceSize:MTLSizeMake(sw, sh, 1)
                            toTexture:capture
                     destinationSlice:0
                     destinationLevel:0
                    destinationOrigin:MTLOriginMake(0, 0, 0)];
          [glass_copy endEncoding];

          std::atomic<bool>* slot_token = &trainer_glass_busy_[glass_slot];
          id<MTLDevice> capture_device = dev_;
          id<MTLCommandQueue> capture_queue = queue_;
          [cmd_ addCompletedHandler:^(id<MTLCommandBuffer> completed) {
            (void)completed;
            using PublishGlassFrame = void (*)(void*, void*, void*, int, int, void*);
            auto publish = reinterpret_cast<PublishGlassFrame>(
                dlsym(RTLD_DEFAULT, "GtaivTrainerGlassPublishFrame"));
            if (publish) {
              publish((__bridge void*)capture, (__bridge void*)capture_device,
                      (__bridge void*)capture_queue, int(sw), int(sh), slot_token);
            } else {
              slot_token->store(false, std::memory_order_release);
            }
          }];
        } else {
          trainer_glass_busy_[glass_slot].store(false, std::memory_order_release);
        }
      }
    }
#endif

    // When the display really showed it (what Metal's HUD graphs)."""
if old_present not in source:
    raise SystemExit("Expected Show() end-encoding marker was not found.")
source = source.replace(old_present, new_present, 1)

old_namespace_end = """}  // namespace

std::unique_ptr<Device> CreateMetalDevice(SDL_Window* window) {"""
new_namespace_end = """}  // namespace

#if TARGET_OS_IOS && !TARGET_OS_TV
// Called by the UIKit overlay after its Metal command buffer has sampled a
// captured frame. The slot is released only after that draw is queued.
extern "C" void GtaivTrainerGlassReleaseSource(void* token) {
  if (token)
    static_cast<std::atomic<bool>*>(token)->store(false, std::memory_order_release);
}
#endif

std::unique_ptr<Device> CreateMetalDevice(SDL_Window* window) {"""
if old_namespace_end not in source:
    raise SystemExit("Expected MetalDevice namespace terminator was not found.")
source = source.replace(old_namespace_end, new_namespace_end, 1)

path.write_text(source)
print("Patched Metal final-frame capture and bounded Liquid Glass frame hand-off.")
