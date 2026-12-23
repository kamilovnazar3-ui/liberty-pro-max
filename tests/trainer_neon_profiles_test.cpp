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
  for (const auto& zone : automatic.zones)
    for (const Point& p : zone) assert(std::fabs(p.z + 0.40f) < 0.0001f);
  const float rearWheelCenter = cometBounds.minY +
      (cometBounds.maxY - cometBounds.minY) * 0.22f;
  for (const Point& p : automatic.Points(Zone::Left)) {
    assert(std::fabs(p.y - wheelCenter) >
           (cometBounds.maxY - cometBounds.minY) * 0.10f);
    assert(std::fabs(p.y - rearWheelCenter) >
           (cometBounds.maxY - cometBounds.minY) * 0.10f);
  }
  const float wheelCenter = cometBounds.maxY -
      (cometBounds.maxY - cometBounds.minY) * 0.22f;
  for (const Point& p : automatic.Points(Zone::Left))
    assert(std::fabs(p.y - wheelCenter) >
           (cometBounds.maxY - cometBounds.minY) * 0.10f);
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
