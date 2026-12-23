#include "trainer_neon_profiles.h"

#ifdef NDEBUG
#undef NDEBUG
#endif
#include <cassert>
#include <limits>

using namespace recomp::gen::trainer::neon;

int main() {
  ModelLayout comet;
  comet.modelHash = 0x3F637729;
  comet.Points(Zone::Front).push_back({-0.5f, 1.8f, -0.4f});
  comet.Points(Zone::Front).push_back({0.5f, 1.8f, -0.4f});
  comet.Points(Zone::Left).push_back({-0.8f, 0.5f, -0.4f});
  comet.Points(Zone::Right).push_back({0.8f, 0.5f, -0.4f});
  comet.Points(Zone::Rear).push_back({0.0f, -1.8f, -0.4f});

  assert(comet.Valid());
  assert(comet.PointCount() == 5);
  assert(comet.Points(Zone::Front).size() == 2);
  assert(comet.Points(Zone::Left).size() == 1);
  assert(comet.Points(Zone::Right).size() == 1);
  assert(comet.Points(Zone::Rear).size() == 1);


  // Original DLL ground correction: positive lift only, capped at 0.35 m.
  assert(std::fabs(InitialGroundCorrection(0.0f, 0.0f, -0.40f) - 0.35f) < 0.0001f);
  assert(std::fabs(InitialGroundCorrection(0.0f, 0.0f, -0.10f) - 0.35f) < 0.0001f);
  assert(std::fabs(InitialGroundCorrection(0.0f, 0.0f, 0.20f) - 0.05f) < 0.0001f);
  assert(std::fabs(InitialGroundCorrection(0.0f, 0.0f, 0.30f)) < 0.0001f);
  assert(std::fabs(InitialGroundCorrection(-1.01f, 0.0f, -0.40f)) < 0.0001f);
  assert(std::fabs(InitialGroundCorrection(2.51f, 0.0f, -0.40f)) < 0.0001f);
  assert(std::fabs(InitialGroundCorrection(-1.0f, 0.0f, -0.40f) - 0.35f) < 0.0001f);
  assert(std::fabs(InitialGroundCorrection(2.5f, 0.0f, -0.40f) - 0.35f) < 0.0001f);
  assert(std::fabs(InitialGroundCorrection(
      0.0f, 0.0f, std::numeric_limits<float>::quiet_NaN())) < 0.0001f);

  const Bounds cometBounds{-1.0f, -2.2f, -0.8f, 1.0f, 2.2f, 0.6f};
  const ModelLayout automatic = GenerateAutomaticLayout(0x3F637729, cometBounds);
  assert(automatic.Valid());
  assert(automatic.Points(Zone::Front).size() >= 4);
  assert(automatic.Points(Zone::Rear).size() >= 4);
  assert(automatic.Points(Zone::Left).size() >= 6);
  assert(automatic.Points(Zone::Right).size() >= 6);
  assert(automatic.PointCount() ==
         automatic.Points(Zone::Front).size() +
         automatic.Points(Zone::Left).size() +
         automatic.Points(Zone::Right).size() +
         automatic.Points(Zone::Rear).size());
  assert(automatic.Points(Zone::Left).front().x !=
         automatic.Points(Zone::Right).front().x);
  // The original DLL creates each side rail from maxY toward minY.
  // Wheel-gap and shared-corner removal may remove endpoints, but not order.
  assert(automatic.Points(Zone::Left).front().y >
         automatic.Points(Zone::Left).back().y);
  assert(automatic.Points(Zone::Right).front().y >
         automatic.Points(Zone::Right).back().y);
  for (const auto& zone : automatic.zones)
    for (const Point& p : zone) assert(std::fabs(p.z + 0.40f) < 0.0001f);
  const float wheelCenter = cometBounds.maxY -
      (cometBounds.maxY - cometBounds.minY) * 0.22f;
  const float rearWheelCenter = cometBounds.minY +
      (cometBounds.maxY - cometBounds.minY) * 0.22f;
  const float wheelGap = std::clamp(
      (cometBounds.maxY - cometBounds.minY) * 0.10f, 0.30f, 0.65f);
  for (const Point& p : automatic.Points(Zone::Left)) {
    assert(std::fabs(p.y - wheelCenter) > wheelGap);
    assert(std::fabs(p.y - rearWheelCenter) > wheelGap);
  }
  for (const Point& p : automatic.Points(Zone::Right)) {
    assert(std::fabs(p.y - wheelCenter) > wheelGap);
    assert(std::fabs(p.y - rearWheelCenter) > wheelGap);
  }

  const float xMin = cometBounds.minX +
      (cometBounds.maxX - cometBounds.minX) * 0.12f;
  const float xMax = cometBounds.maxX -
      (cometBounds.maxX - cometBounds.minX) * 0.12f;
  const float yMin = cometBounds.minY +
      (cometBounds.maxY - cometBounds.minY) * 0.08f;
  const float yMax = cometBounds.maxY -
      (cometBounds.maxY - cometBounds.minY) * 0.08f;
  const float radiusX = std::min(
      (cometBounds.maxX - cometBounds.minX) * 0.12f,
      (xMax - xMin) * 0.45f);
  const float radiusY = std::min(
      (cometBounds.maxY - cometBounds.minY) * 0.08f,
      (yMax - yMin) * 0.45f);
  const float inverseRootTwo = 1.0f / std::sqrt(2.0f);
  assert(std::fabs(automatic.Points(Zone::Front).front().x -
      (xMin + radiusX - radiusX * inverseRootTwo)) < 0.0001f);
  assert(std::fabs(automatic.Points(Zone::Front).front().y -
      (yMax - radiusY + radiusY * inverseRootTwo)) < 0.0001f);

  const auto samePosition = [](const Point& a, const Point& b) {
    return std::fabs(a.x - b.x) < 0.001f &&
           std::fabs(a.y - b.y) < 0.001f &&
           std::fabs(a.z - b.z) < 0.001f;
  };
  for (Zone side : {Zone::Left, Zone::Right}) {
    for (const Point& p : automatic.Points(side)) {
      assert(!samePosition(p, automatic.Points(Zone::Front).front()));
      assert(!samePosition(p, automatic.Points(Zone::Front).back()));
      assert(!samePosition(p, automatic.Points(Zone::Rear).front()));
      assert(!samePosition(p, automatic.Points(Zone::Rear).back()));
    }
  }
  assert(GenerateAutomaticLayout(0, cometBounds).Empty());
  assert(GenerateAutomaticLayout(0x3F637729, Bounds{}).Empty());

  ProfileCatalog catalog;
  assert(catalog.Upsert(comet));
  assert(catalog.Find(0x3F637729) != nullptr);
  assert(catalog.Find(0x3F637729)->PointCount() == 5);

  ModelLayout second;
  second.modelHash = 0x18F25AC7;
  second.Points(Zone::Front).push_back({0.0f, 2.0f, -0.3f});
  assert(catalog.Upsert(second));
  assert(catalog.models.size() == 2);
  assert(catalog.Find(0x18F25AC7) != nullptr);

  // Updating one model must not mutate another model's layout.
  comet.Points(Zone::Front)[0].x = -0.6f;
  assert(catalog.Upsert(comet));
  assert(catalog.Find(0x3F637729)->Points(Zone::Front)[0].x == -0.6f);
  assert(catalog.Find(0x18F25AC7)->Points(Zone::Front)[0].x == 0.0f);

  ModelLayout invalid = second;
  invalid.modelHash = 0;
  assert(!catalog.Upsert(invalid));
  invalid = second;
  invalid.Points(Zone::Rear).push_back(
      {std::numeric_limits<float>::quiet_NaN(), 0.0f, 0.0f});
  assert(!invalid.Valid());
  invalid = second;
  invalid.Points(Zone::Front).resize(kMaxProfilePointsPerZone + 1);
  assert(!invalid.Valid());

  assert(catalog.Erase(0x18F25AC7));
  assert(catalog.Find(0x18F25AC7) == nullptr);
  assert(!catalog.Erase(0x18F25AC7));
  assert(catalog.Find(0x3F637729) != nullptr);
}
