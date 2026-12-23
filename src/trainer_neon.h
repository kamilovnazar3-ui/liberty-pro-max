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
  unsigned missFrames = 0;

  float Update(float modelZ, bool hit, float groundZ) {
    constexpr float fallback = -0.20f;
    if (hit) {
      if (!valid) {
        surface = groundZ;
      } else {
        // When collision sampling resumes after a miss, reconcile it with
        // the vehicle-relative prediction instead of snapping to a possibly
        // noisy single-frame ground result.
        const float moving = modelZ + modelOffset;
        float target = groundZ;
        if (missed && std::fabs(groundZ - moving) < 0.45f)
          target = moving + (groundZ - moving) * 0.35f;

        // A bounded correction prevents a single front-corner collision
        // sample from visibly popping the light. Small jitter is filtered
        // more strongly; genuine ramps are followed at a controlled rate.
        const float delta = target - surface;
        if (std::fabs(delta) < 0.06f)
          surface += delta * 0.25f;
        else
          surface += std::clamp(delta, -0.25f, 0.25f);
      }
      modelOffset = surface - modelZ;
      valid = true;
      missFrames = 0;
    } else {
      // Follow the moving vehicle during brief collision-query misses.
      // Only fade to the model-relative fallback after a sustained miss;
      // this hysteresis prevents alternating hit/miss results from flashing.
      if (!valid) {
        modelOffset = fallback;
      } else if (missFrames >= 8) {
        modelOffset += (fallback - modelOffset) * 0.12f;
      }
      surface = modelZ + modelOffset;
      if (missFrames < 1000000) ++missFrames;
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
