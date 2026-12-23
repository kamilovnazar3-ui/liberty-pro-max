#pragma once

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
