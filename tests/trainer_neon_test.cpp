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
  static_assert(kCount == 10);
  assert(car.Valid());
  Near(car.Z(), -0.25f);
  for (unsigned i = 0; i < kCount; i += 2) {
    Near(car.X(i), -0.74f);
    Near(car.X(i + 1), 1.14f);
    Near(car.Y(i), -1.0f + (i / 2) * 0.75f);
    Near(car.Y(i), car.Y(i + 1));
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
  // A 35 cm per-frame cap previously left the light 5 cm underground.
  Near(p.Update(0.70f, true, 0.50f), 0.60f);
  Near(p.Update(0.20f, true, 0.0f), 0.10f);
  Near(p.Update(20.20f, true, 20.0f), 20.10f);
  Near(p.Update(-9.80f, true, -10.0f), -9.90f);

  // The missing sample follows the local mount, including on a moving ramp.
  Near(p.Update(5.30f, true, 5.0f), 5.10f);
  Near(p.Update(5.45f, false, invalid), 5.25f);
  for (int i = 0; i < 100; ++i) p.Update(5.45f, false, invalid);
  Near(p.Update(5.45f, false, invalid), 5.35f);
  Near(p.Update(5.45f, true, 5.24f), 5.34f);
  Near(p.Update(5.45f, true, 5.28f), 5.35f);  // filter small noise

  // A slow climb must not accumulate lag and periodically jump to the road.
  Probe ramp;
  for (int i = 0; i < 200; ++i) {
    const float z = 0.02f * i;
    Near(ramp.Update(z + 0.2f, true, z), z + 0.1f);
  }
  // Suspension movement alone must not move a light on level ground.
  Near(ramp.Update(4.21f, true, 3.98f), 4.08f);

  State state;
  state.Select(1, 123);
  for (int frame = 0; frame < 1000; ++frame) {
    state.Select(1, 123);
    for (unsigned i = 0; i < kCount; ++i) {
      const float road = 12.0f * std::sin(frame * 0.04f) + car.Y(i) * 0.2f + car.X(i) * 0.1f;
      const bool miss = i == 9 && frame % 7 == 1;
      const float z = state.probes[i].Update(road + 0.2f, !miss, miss ? invalid : road);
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
