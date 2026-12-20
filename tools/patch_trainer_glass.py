#!/usr/bin/env python3
"""Patch the pinned x86recomp Metal presenter to publish safe GTA IV frame snapshots."""
from pathlib import Path

TARGET = Path("vendor/x86recomp/src/runtime/gfx/metal_device.mm")
source = TARGET.read_text()

def replace_once(old: str, new: str, label: str) -> None:
    global source
    count = source.count(old)
    if count != 1:
        raise SystemExit(f"{label}: expected exactly one matching source block, found {count}")
    source = source.replace(old, new, 1)

release_hook = r'''
// Trainer Liquid Glass frame hand-off. A slot remains occupied until the
// overlay Metal command buffer has finished sampling its snapshot.
struct TrainerGlassCaptureReleaseToken {
  dispatch_semaphore_t available_slots;
};

extern "C" __attribute__((visibility("default")))
void GtaivTrainerGlassReleaseSource(void* opaque) {
  auto* token = static_cast<TrainerGlassCaptureReleaseToken*>(opaque);
  if (!token) return;
  if (token->available_slots) dispatch_semaphore_signal(token->available_slots);
  delete token;
}
'''

replace_once(
    '#include "runtime/log.h"\n',
    '#include "runtime/log.h"\n' + release_hook,
    "add Liquid Glass capture release hook",
)

capture_method = r'''  // Capture the presentable game image into a private, shader-readable texture.
  // Three slots bound memory use and prevent the overlay from sampling a texture
  // while a later game frame is copying into it.
  void CaptureTrainerGlassFrame(__unsafe_unretained id<MTLTexture> frame) {
    using ActiveFunction = bool (*)(void);
    using PublishFunction = void (*)(void*, void*, void*, int, int, void*);
    static ActiveFunction active = reinterpret_cast<ActiveFunction>(
        dlsym(RTLD_DEFAULT, "GtaivTrainerGlassIsActive"));
    static PublishFunction publish = reinterpret_cast<PublishFunction>(
        dlsym(RTLD_DEFAULT, "GtaivTrainerGlassPublishFrame"));
    if (!active || !publish || !frame || !active()) return;

    constexpr size_t kSlots = 3;
    if (!glass_capture_available_) glass_capture_available_ = dispatch_semaphore_create(kSlots);
    if (dispatch_semaphore_wait(glass_capture_available_, DISPATCH_TIME_NOW) != 0) return;

    const size_t slot = glass_capture_next_.fetch_add(1, std::memory_order_relaxed) % kSlots;
    id<MTLTexture> snapshot = glass_capture_textures_[slot];
    if (!snapshot || snapshot.width != frame.width || snapshot.height != frame.height ||
        snapshot.pixelFormat != frame.pixelFormat) {
      MTLTextureDescriptor* descriptor = [MTLTextureDescriptor
          texture2DDescriptorWithPixelFormat:frame.pixelFormat
                                       width:frame.width
                                      height:frame.height
                                   mipmapped:NO];
      descriptor.storageMode = MTLStorageModePrivate;
      descriptor.usage = MTLTextureUsageShaderRead;
      snapshot = [dev_ newTextureWithDescriptor:descriptor];
      glass_capture_textures_[slot] = snapshot;
    }
    if (!snapshot) {
      dispatch_semaphore_signal(glass_capture_available_);
      return;
    }

    id<MTLBlitCommandEncoder> blit = [cmd_ blitCommandEncoder];
    if (!blit) {
      dispatch_semaphore_signal(glass_capture_available_);
      return;
    }
    [blit copyFromTexture:frame
             sourceSlice:0
             sourceLevel:0
            sourceOrigin:MTLOriginMake(0, 0, 0)
              sourceSize:MTLSizeMake(frame.width, frame.height, 1)
               toTexture:snapshot
        destinationSlice:0
        destinationLevel:0
       destinationOrigin:MTLOriginMake(0, 0, 0)];
    [blit endEncoding];

    auto* token = new (std::nothrow) TrainerGlassCaptureReleaseToken{glass_capture_available_};
    if (!token) {
      dispatch_semaphore_signal(glass_capture_available_);
      return;
    }
    id<MTLDevice> device = dev_;
    id<MTLCommandQueue> queue = queue_;
    const int width = int(frame.width);
    const int height = int(frame.height);
    [cmd_ addCompletedHandler:^(id<MTLCommandBuffer> completed) {
      if (completed.status == MTLCommandBufferStatusCompleted) {
        publish((__bridge void*)snapshot, (__bridge void*)device,
                (__bridge void*)queue, width, height, token);
      } else {
        GtaivTrainerGlassReleaseSource(token);
      }
    }];
  }

'''
replace_once(
    '  // On the encoding thread: the front buffer (bw x bh) to the window,\n',
    capture_method + '  // On the encoding thread: the front buffer (bw x bh) to the window,\n',
    "add frame capture method",
)
replace_once(
    '    [e endEncoding];\n    // When the display really showed it (what Metal\'s HUD graphs).\n',
    '    [e endEncoding];\n    CaptureTrainerGlassFrame(front);\n    // When the display really showed it (what Metal\'s HUD graphs).\n',
    "capture final game frame before present",
)
replace_once(
    '  CAMetalLayer* layer_ = nil;\n',
    '''  CAMetalLayer* layer_ = nil;
  std::array<id<MTLTexture>, 3> glass_capture_textures_{};
  dispatch_semaphore_t glass_capture_available_ = nil;
  std::atomic<uint32_t> glass_capture_next_{0};
''',
    "add bounded capture ring members",
)
if "#include <new>" not in source:
    replace_once("#include <mutex>\n", "#include <mutex>\n#include <new>\n", "include nothrow allocation")
TARGET.write_text(source)
print(f"Patched {TARGET}: bounded Metal frame capture and release hand-off enabled.")
