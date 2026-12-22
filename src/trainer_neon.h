#pragma once

#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <iterator>

namespace recomp::gen::trainer::neon {

// Pairs from rear to front, left then right. Indices also identify the
// individual probes in the diagnostic masks.
inline constexpr float kRows[] = {0.20f, 0.35f, 0.50f, 0.65f, 0.80f};
inline constexpr unsigned kCount = 2 * std::size(kRows);
inline constexpr float kClearance = 0.10f;

struct Layout {
  float minX = -0.90f, minY = -2.40f, minZ = -0.50f;
  float maxX = 0.90f, maxY = 2.40f, maxZ = 0.50f;

  bool Valid() const {
    return std::isfinite(minX) && std::isfinite(minY) && std::isfinite(minZ) &&
           std::isfinite(maxX) && std::isfinite(maxY) && std::isfinite(maxZ) &&
           maxX - minX > 0.60f && maxY - minY > 1.0f && maxZ > minZ;
  }

  float X(unsigned i) const {
    const float rail = std::clamp((maxX - minX) * 0.47f, 0.45f, 1.00f);
    return (minX + maxX) * 0.5f + ((i & 1u) ? rail : -rail);
  }
  float Y(unsigned i) const { return minY + (maxY - minY) * kRows[i / 2]; }
  float Z() const { return std::clamp(minZ + 0.25f, -1.10f, 0.20f); }
};

inline bool GroundInRange(float modelZ, float groundZ) {
  return std::isfinite(groundZ) && groundZ <= modelZ + 0.35f && groundZ >= modelZ - 4.0f;
}

struct Probe {
  float surface = 0.0f;
  float modelOffset = 0.0f;
  bool valid = false;
  bool missed = false;

  float Update(float modelZ, bool hit, float groundZ) {
    constexpr float fallback = -0.20f;
    if (hit) {
      // On a ramp the road and mount can move together. On a flat road
      // suspension moves just the mount. Use the closer prediction so a
      // steady climb does not accumulate lag and periodically snap back.
      const float moving = modelZ + modelOffset;
      if (valid && !missed && std::fabs(groundZ - moving) < std::fabs(groundZ - surface))
        surface = moving;
      // Only smooth small fluctuations. Capping a real change in world Z
      // can bury the light on a climb, or lift it inside the car on descent.
      const float delta = groundZ - surface;
      if (valid && !missed && std::fabs(delta) < 0.06f)
        surface += delta * 0.25f;
      else
        surface = groundZ;
      modelOffset = surface - modelZ;
      valid = true;
    } else {
      // Follow this point of the moving vehicle, including pitch and roll.
      // Hold its relative height on the first miss, then ease to fallback.
      if (!valid)
        modelOffset = fallback;
      else if (missed)
        modelOffset += (fallback - modelOffset) * 0.12f;
      surface = modelZ + modelOffset;
    }
    missed = !hit;
    return surface + kClearance;
  }
};

struct State {
  uint32_t vehicle = 0, model = 0;
  Layout layout;
  bool hasBounds = false;
  std::array<Probe, kCount> probes{};
  unsigned missMask = 0, invalidMask = 0, frames = 0;

  void Select(uint32_t handle, uint32_t hash) {
    if (vehicle == handle && model == hash) return;
    *this = {};
    vehicle = handle;
    model = hash;
  }
};

}  // namespace recomp::gen::trainer::neon
