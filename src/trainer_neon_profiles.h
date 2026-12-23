#pragma once

#include <algorithm>
#include <array>
#include <cmath>
#include <cstddef>
#include <cstdint>
#include <vector>

namespace recomp::gen::trainer::neon {

// The PC mod stores four independent chassis zones per model. Keep this
// representation independent of the current automatic fallback geometry.
enum class Zone : std::uint8_t { Front = 0, Left = 1, Right = 2, Rear = 3, Count = 4 };
inline constexpr std::size_t kZoneCount = static_cast<std::size_t>(Zone::Count);
inline constexpr std::size_t kMaxProfilePointsPerZone = 256;

struct Point {
  float x = 0.0f;
  float y = 0.0f;
  float z = 0.0f;

  bool Valid() const {
    return std::isfinite(x) && std::isfinite(y) && std::isfinite(z);
  }
};

struct ModelLayout {
  std::uint32_t modelHash = 0;
  std::array<std::vector<Point>, kZoneCount> zones{};

  const std::vector<Point>& Points(Zone zone) const {
    return zones[static_cast<std::size_t>(zone)];
  }

  std::vector<Point>& Points(Zone zone) {
    return zones[static_cast<std::size_t>(zone)];
  }

  std::size_t PointCount() const {
    std::size_t count = 0;
    for (const auto& zone : zones) count += zone.size();
    return count;
  }

  bool Empty() const { return PointCount() == 0; }

  bool Valid() const {
    if (modelHash == 0) return false;
    for (const auto& zone : zones) {
      if (zone.size() > kMaxProfilePointsPerZone) return false;
      for (const Point& point : zone) {
        if (!point.Valid()) return false;
      }
    }
    return true;
  }
};


struct Bounds {
  float minX, minY, minZ, maxX, maxY, maxZ;
  bool Valid() const {
    return std::isfinite(minX) && std::isfinite(minY) &&
           std::isfinite(minZ) && std::isfinite(maxX) &&
           std::isfinite(maxY) && std::isfinite(maxZ) &&
           maxX - minX > 0.5f && maxY - minY > 1.0f &&
           maxZ - minZ > 0.1f && maxX - minX < 20.0f &&
           maxY - minY < 40.0f && maxZ - minZ < 10.0f;
  }
};

// Bounds-only automatic fallback. The PC DLL has wheel-aware geometry
// routines; this port does not yet have wheel-bone data, so wheel exclusion
// is deliberately conservative and uses estimated axle positions.
inline ModelLayout GenerateAutomaticLayout(std::uint32_t modelHash,
                                           const Bounds& bounds) {
  ModelLayout result;
  result.modelHash = modelHash;
  if (!modelHash || !bounds.Valid()) return result;

  const float width = bounds.maxX - bounds.minX;
  const float length = bounds.maxY - bounds.minY;
  const float centerX = (bounds.minX + bounds.maxX) * 0.5f;
  const float z = std::clamp(bounds.minZ + 0.25f, -1.10f, 0.20f);
  const float leftX = bounds.minX + width * 0.12f;
  const float rightX = bounds.maxX - width * 0.12f;
  const float frontY = bounds.maxY - length * 0.08f;
  const float rearY = bounds.minY + length * 0.08f;

  // Separate front and rear strips; do not share their corner points with
  // the side strips.
  constexpr unsigned kEndPoints = 7;
  for (unsigned i = 0; i < kEndPoints; ++i) {
    const float t = float(i) / float(kEndPoints - 1);
    const float x = leftX + (rightX - leftX) * t;
    result.Points(Zone::Front).push_back({x, frontY, z});
    result.Points(Zone::Rear).push_back({x, rearY, z});
  }

  // Side skirts are placed between estimated wheel-arch centers. Keeping
  // both sides independent allows per-model editing without mirroring.
  const float wheelInset = length * 0.22f;
  const float rearAxleY = bounds.minY + wheelInset;
  const float frontAxleY = bounds.maxY - wheelInset;
  const float archClearance = std::clamp(length * 0.12f, 0.30f, 0.65f);
  const float sideStart = rearAxleY + archClearance;
  const float sideEnd = frontAxleY - archClearance;
  if (sideEnd > sideStart + 0.35f) {
    constexpr unsigned kSidePoints = 5;
    for (unsigned i = 0; i < kSidePoints; ++i) {
      const float t = float(i) / float(kSidePoints - 1);
      const float y = sideStart + (sideEnd - sideStart) * t;
      result.Points(Zone::Left).push_back({leftX, y, z});
      result.Points(Zone::Right).push_back({rightX, y, z});
    }
  }

  // Remove coincident points caused by unusually narrow bounds.
  for (auto& zone : result.zones) {
    std::vector<Point> unique;
    unique.reserve(zone.size());
    for (const Point& p : zone) {
      const bool duplicate = std::any_of(unique.begin(), unique.end(),
          [&](const Point& q) {
            return std::fabs(p.x-q.x) < 0.001f &&
                   std::fabs(p.y-q.y) < 0.001f &&
                   std::fabs(p.z-q.z) < 0.001f;
          });
      if (!duplicate) unique.push_back(p);
    }
    zone.swap(unique);
  }
  return result;
}

// A small value-type catalog. Model hashes, not vehicle handles or display
// names, are the stable identity so profiles survive vehicle respawns.
struct ProfileCatalog {
  std::vector<ModelLayout> models{};

  const ModelLayout* Find(std::uint32_t modelHash) const {
    for (const auto& model : models)
      if (model.modelHash == modelHash) return &model;
    return nullptr;
  }

  ModelLayout* Find(std::uint32_t modelHash) {
    for (auto& model : models)
      if (model.modelHash == modelHash) return &model;
    return nullptr;
  }

  bool Upsert(const ModelLayout& layout) {
    if (!layout.Valid()) return false;
    if (ModelLayout* existing = Find(layout.modelHash)) {
      *existing = layout;
      return true;
    }
    models.push_back(layout);
    return true;
  }

  bool Erase(std::uint32_t modelHash) {
    for (auto it = models.begin(); it != models.end(); ++it) {
      if (it->modelHash == modelHash) {
        models.erase(it);
        return true;
      }
    }
    return false;
  }
};

}  // namespace recomp::gen::trainer::neon
