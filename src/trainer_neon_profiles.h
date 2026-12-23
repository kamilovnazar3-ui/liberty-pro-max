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
           maxX - minX > 0.1f && maxY - minY > 0.1f;
  }
};

// Exact port of NeonLights.net.dll ApplyInitialGroundCorrection.
// Returns a positive world-space Z shift, or zero when no correction applies.
inline float InitialGroundCorrection(float vehicleZ, float groundZ,
                                     float firstPointWorldZ) {
  if (!std::isfinite(vehicleZ) || !std::isfinite(groundZ) ||
      !std::isfinite(firstPointWorldZ)) return 0.0f;
  const float vehicleGroundDelta = vehicleZ - groundZ;
  if (vehicleGroundDelta < -1.0f || vehicleGroundDelta > 2.5f)
    return 0.0f;
  const float correction = groundZ + 0.25f - firstPointWorldZ;
  if (!(correction > 0.0f)) return 0.0f;
  return std::min(correction, 0.35f);
}

// Bounds-only automatic layout using the geometry constants recovered from
// NeonLights.net.dll. The original DLL uses estimated axle positions and
// removes two wheel-arch intervals from each side line.
inline ModelLayout GenerateAutomaticLayout(std::uint32_t modelHash,
                                           const Bounds& bounds) {
  ModelLayout result;
  result.modelHash = modelHash;
  if (!modelHash || !bounds.Valid()) return result;

  constexpr float kZOffset = -0.40f;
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
  const float xMin = bounds.minX + width * kMarginX;
  const float xMax = bounds.maxX - width * kMarginX;
  const float yMin = bounds.minY + length * kMarginY;
  const float yMax = bounds.maxY - length * kMarginY;

  // AddLine in NeonLights.net.dll receives a point count, not a segment
  // count. It uses i/(count-1), with at least two points on every line.
  const auto linePointCount = [](float distance, float spacing) {
    const double intervals = std::ceil(
        static_cast<double>(distance / spacing));
    return static_cast<unsigned>(std::max(2.0, intervals + 1.0));
  };
  auto addLine = [&](std::vector<Point>& out, float x0, float y0,
                     float x1, float y1, unsigned pointCount) {
    if (pointCount < 2) pointCount = 2;
    for (unsigned i = 0; i < pointCount; ++i) {
      const float t = static_cast<float>(i) /
                      static_cast<float>(pointCount - 1);
      out.push_back({x0 + (x1 - x0) * t,
                     y0 + (y1 - y0) * t, kZOffset});
    }
  };

  const unsigned bumperPoints =
      linePointCount(xMax - xMin, kBumperTargetSpacing);
  const unsigned sidePoints =
      linePointCount(yMax - yMin, kTargetSpacing);

  // DLL generation order is Front, Left, Right, Rear.
  addLine(result.Points(Zone::Front), xMin, yMax, xMax, yMax,
          bumperPoints);
  // The DLL starts both side rails at the front axle end (maxY) and
  // walks toward the rear (minY); preserve that point order exactly.
  addLine(result.Points(Zone::Left), xMin, yMax, xMin, yMin, sidePoints);
  addLine(result.Points(Zone::Right), xMax, yMax, xMax, yMin, sidePoints);
  addLine(result.Points(Zone::Rear), xMin, yMin, xMax, yMin,
          bumperPoints);

  // The original RoundCorners projects points outside each quarter-ellipse
  // onto its arc; it does not merely trim the ends of the straight lines.
  const float radiusX = std::min(
      width * kCornerRadiusWidthRatio,
      (xMax - xMin) * 0.45f);
  const float radiusY = std::min(
      length * kCornerRadiusLengthRatio,
      (yMax - yMin) * 0.45f);
  auto roundCorners = [&](std::vector<Point>& points) {
    if (radiusX <= 0.0f || radiusY <= 0.0f) return;
    for (Point& point : points) {
      const bool left = point.x < xMin + radiusX;
      const bool right = point.x > xMax - radiusX;
      const bool lower = point.y < yMin + radiusY;
      const bool upper = point.y > yMax - radiusY;
      if (!(left || right) || !(lower || upper)) continue;

      const float centerX = left ? xMin + radiusX : xMax - radiusX;
      const float centerY = lower ? yMin + radiusY : yMax - radiusY;
      const float nx = (point.x - centerX) / radiusX;
      const float ny = (point.y - centerY) / radiusY;
      const float distance = static_cast<float>(
          std::sqrt(static_cast<double>(nx * nx + ny * ny)));
      if (distance > 1.0f) {
        point.x = centerX + radiusX * nx / distance;
        point.y = centerY + radiusY * ny / distance;
      }
    }
  };
  for (auto& zone : result.zones) roundCorners(zone);

  const float frontAxleY = bounds.maxY - length * kEstimatedAxleInset;
  const float rearAxleY = bounds.minY + length * kEstimatedAxleInset;
  const float gapHalfLength = std::clamp(
      length * kWheelGapLengthRatio,
      kMinimumWheelGapHalfLength, kMaximumWheelGapHalfLength);

  const auto excludeWheelAreas = [&](std::vector<Point>& points) {
    points.erase(std::remove_if(points.begin(), points.end(),
        [&](const Point& point) {
          return std::fabs(point.y - frontAxleY) <= gapHalfLength ||
                 std::fabs(point.y - rearAxleY) <= gapHalfLength;
        }), points.end());
  };
  excludeWheelAreas(result.Points(Zone::Left));
  excludeWheelAreas(result.Points(Zone::Right));

  // The DLL removes only side-rail points that coincide with one of the
  // four bumper endpoints. SamePosition uses a strict 0.001 tolerance.
  const auto samePosition = [](const Point& a, const Point& b) {
    return std::fabs(a.x - b.x) < 0.001f &&
           std::fabs(a.y - b.y) < 0.001f &&
           std::fabs(a.z - b.z) < 0.001f;
  };
  const auto removeSharedCorners = [&](std::vector<Point>& side) {
    const auto& front = result.Points(Zone::Front);
    const auto& rear = result.Points(Zone::Rear);
    if (front.empty() || rear.empty()) return;
    side.erase(std::remove_if(side.begin(), side.end(),
        [&](const Point& point) {
          return samePosition(point, front.front()) ||
                 samePosition(point, front.back()) ||
                 samePosition(point, rear.front()) ||
                 samePosition(point, rear.back());
        }), side.end());
  };
  removeSharedCorners(result.Points(Zone::Left));
  removeSharedCorners(result.Points(Zone::Right));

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
