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

// Bounds-only automatic layout using the geometry constants recovered from
// NeonLights.net.dll. The original DLL uses estimated axle positions and
// removes two wheel-arch intervals from each side line.
inline ModelLayout GenerateAutomaticLayout(std::uint32_t modelHash,
                                           const Bounds& bounds) {
  ModelLayout result;
  result.modelHash = modelHash;
  if (!modelHash || !bounds.Valid()) return result;

  constexpr float kMinimumGroundClearance = 0.25f;
  constexpr float kMaximumAutomaticZCorrection = 0.35f;
  constexpr float kTargetSpacing = 0.30f;
  constexpr float kBumperTargetSpacing = 0.40f;
  constexpr float kMarginX = 0.12f;
  constexpr float kMarginY = 0.08f;
  constexpr float kCornerRadiusWidthRatio = 0.12f;
  constexpr float kCornerRadiusLengthRatio = 0.08f;
  constexpr float kEstimatedAxleInset = 0.22f;
  constexpr float kWheelGapLengthRatio = 0.10f;
  constexpr float kMinimumWheelGapHalfLength = 0.30f;
  constexpr float kMaximumWheelGapHalfLength = 0.65f;

  const float width = bounds.maxX - bounds.minX;
  const float length = bounds.maxY - bounds.minY;
  const float z = std::clamp(bounds.minZ + kMinimumGroundClearance,
                             -1.10f, 0.20f);
  (void)kMaximumAutomaticZCorrection;
  const float xMin = bounds.minX + width * kMarginX;
  const float xMax = bounds.maxX - width * kMarginX;
  const float yMin = bounds.minY + length * kMarginY;
  const float yMax = bounds.maxY - length * kMarginY;

  auto addLine = [&](std::vector<Point>& out, float x0, float y0,
                     float x1, float y1, float spacing) {
    const float dx = x1 - x0;
    const float dy = y1 - y0;
    const float distance = std::sqrt(dx * dx + dy * dy);
    if (!std::isfinite(distance) || distance < 0.001f) return;
    const unsigned segments = static_cast<unsigned>(
        std::max(1.0f, std::ceil(distance / spacing)));
    for (unsigned i = 0; i <= segments; ++i) {
      const float t = static_cast<float>(i) / segments;
      out.push_back({x0 + dx * t, y0 + dy * t, z});
    }
  };

  // Bumper strips use their own wider spacing, matching the DLL's
  // BumperTargetSpacing rather than reusing the side-skirt spacing.
  addLine(result.Points(Zone::Front), xMin, yMax, xMax, yMax,
          kBumperTargetSpacing);
  addLine(result.Points(Zone::Rear), xMin, yMin, xMax, yMin,
          kBumperTargetSpacing);

  // The DLL estimates axle centers from the model's longitudinal bounds.
  // It creates each full side rail first, then removes the wheel-arch spans.
  const float frontAxleY = bounds.maxY - length * kEstimatedAxleInset;
  const float rearAxleY = bounds.minY + length * kEstimatedAxleInset;
  const float gapHalfLength = std::clamp(
      length * kWheelGapLengthRatio,
      kMinimumWheelGapHalfLength, kMaximumWheelGapHalfLength);

  auto addSideWithWheelGaps = [&](Zone zone, float x) {
    std::vector<Point> rail;
    addLine(rail, x, yMin, x, yMax, kTargetSpacing);
    auto& out = result.Points(zone);
    for (const Point& p : rail) {
      const bool inFrontWheelGap =
          std::fabs(p.y - frontAxleY) <= gapHalfLength;
      const bool inRearWheelGap =
          std::fabs(p.y - rearAxleY) <= gapHalfLength;
      if (!inFrontWheelGap && !inRearWheelGap) out.push_back(p);
    }
  };
  addSideWithWheelGaps(Zone::Left, xMin);
  addSideWithWheelGaps(Zone::Right, xMax);

  // Round-corner radii are retained as explicit DLL-derived geometry
  // parameters. End points are trimmed so adjacent zones do not share
  // the same corner coordinate.
  const float cornerX = width * kCornerRadiusWidthRatio;
  const float cornerY = length * kCornerRadiusLengthRatio;
  for (Zone zone : {Zone::Front, Zone::Rear}) {
    auto& points = result.Points(zone);
    if (points.size() > 2) {
      points.front().x += cornerX * 0.5f;
      points.back().x -= cornerX * 0.5f;
    }
  }
  for (Zone zone : {Zone::Left, Zone::Right}) {
    auto& points = result.Points(zone);
    if (points.size() > 2) {
      points.front().y += cornerY * 0.5f;
      points.back().y -= cornerY * 0.5f;
    }
  }

  // Remove coincident points within each zone and shared bumper/side
  // corner coordinates, mirroring the DLL's RemoveSharedCorners pass.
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
