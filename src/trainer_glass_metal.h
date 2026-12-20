#pragma once

#import <UIKit/UIKit.h>
#import <Metal/Metal.h>

#include <vector>

// Geometry is expressed in the trainer view's point coordinates.
struct TrainerGlassShape {
  CGRect rect;
  CGFloat radius;
  float tint[4];
};

@interface GtaivTrainerGlassMetalView : UIView
- (void)setGlassShapes:(const std::vector<TrainerGlassShape>&)shapes;
- (void)setButtonPressed:(BOOL)pressed;
- (void)setButtonPressed:(BOOL)pressed;
- (void)publishFrame:(id<MTLTexture>)texture
              device:(id<MTLDevice>)device
               queue:(id<MTLCommandQueue>)queue
          sourceSize:(CGSize)sourceSize
        releaseToken:(void*)releaseToken;
@end

extern "C" bool GtaivTrainerGlassIsActive(void);
extern "C" void GtaivTrainerGlassPublishFrame(void* texture, void* device, void* queue,
                                               int width, int height, void* releaseToken);
