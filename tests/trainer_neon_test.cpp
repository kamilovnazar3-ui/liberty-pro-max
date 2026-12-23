#include "trainer_neon.h"

#ifdef NDEBUG
#undef NDEBUG
#endif
#include <cassert>
#include <limits>

using namespace recomp::gen::trainer::neon;

static void Near(float actual, float expected) {
  assert(std::fabs(actual - expected) < 0.0001f);
}

int main() {
  constexpr float invalid = std::numeric_limits<float>::quiet_NaN();
  const Layout car{-0.8f, -2.0f, -0.5f, 1.2f, 3.0f, 1.0f};
  static_assert(kCount == 26);
  assert(car.Valid());
  assert(car.Count() == 15);
  Near(car.Z(0), -0.25f);
  Near(car.Z(kSideCount), -0.40f);
  for (unsigned i = 0; i < kSideCount; i += 2) {
    Near(car.X(i), -0.74f);
    Near(car.X(i + 1), 1.14f);
    Near(car.Y(i), -1.0f + (i / 2) * 0.75f);
    Near(car.Y(i), car.Y(i + 1));
  }
  for (unsigned i = kSideCount; i < car.Count(); ++i) {
    assert(car.X(i) >= car.minX && car.X(i) <= car.maxX);
    Near(car.Y(i), 2.6f);
  }
  Layout partial = car;
  partial.maxZ = invalid;
  assert(!partial.Valid());
  partial.maxZ = car.minZ;
  assert(!partial.Valid());
  assert(!GroundInRange(1.0f, invalid));
  assert(!GroundInRange(1.0f, 1.5f));
  assert(!GroundInRange(1.0f, -3.1f));
  assert(GroundInRange(1.0f, 0.0f));

  Probe p;
  Near(p.Update(1.0f, false, invalid), 0.90f);
  Near(p.Update(0.20f, true, 0.0f), 0.10f);
  Near(p.Update(0.70f, true, 0.50f), 0.60f);
  Near(p.Update(0.20f, true, 0.0f), 0.10f);
  Near(p.Update(20.20f, true, 20.0f), 20.10f);
  Near(p.Update(-9.80f, true, -10.0f), -9.90f);

  Near(p.Update(5.30f, true, 5.0f), 5.10f);
  Near(p.Update(5.45f, false, invalid), 5.25f);
  for (int i = 0; i < 100; ++i) p.Update(5.45f, false, invalid);
  Near(p.Update(5.45f, false, invalid), 5.35f);
  Near(p.Update(5.45f, true, 5.24f), 5.34f);
  Near(p.Update(5.45f, true, 5.28f), 5.35f);

  // Front probes retain their last valid road height through long query gaps.
  Probe front;
  Near(front.Update(5.30f, true, 5.0f, true), 5.10f);
  Near(front.Update(5.45f, false, invalid, true), 5.25f);
  for (int i = 0; i < 100; ++i) front.Update(5.45f, false, invalid, true);
  Near(front.Update(5.45f, false, invalid, true), 5.25f);

  Probe ramp;
  for (int i = 0; i < 200; ++i) {
    const float z = 0.02f * i;
    Near(ramp.Update(z + 0.2f, true, z), z + 0.1f);
  }
  Near(ramp.Update(4.21f, true, 3.98f), 4.08f);

  State state;
  state.Select(1, 123);
  for (int frame = 0; frame < 1000; ++frame) {
    state.Select(1, 123);
    for (unsigned i = 0; i < car.Count(); ++i) {
      const float road = 12.0f * std::sin(frame * 0.04f) + car.Y(i) * 0.2f + car.X(i) * 0.1f;
      const bool miss = i == 9 && frame % 7 == 1;
      const float z = state.probes[i].Update(road + 0.2f, !miss, miss ? invalid : road,
                                             i >= kSideCount);
      assert(z > road && z < road + 0.15f);
    }
  }
  state.Select(1, 124);
  for (const Probe& probe : state.probes) assert(!probe.valid);
  state.probes[0].Update(5.0f, true, 4.0f);
  state.Select(2, 124);
  assert(!state.probes[0].valid);
  state.hasBounds = true;
  state.Select(0, 0);
  assert(!state.hasBounds);
}
