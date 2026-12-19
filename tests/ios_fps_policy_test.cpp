#include "ios_fps_policy.h"

#include <cstdio>

using recomp::ios::EffectiveFpsLimit;
using recomp::ios::ThermalPressure;

int main() {
  struct Case { int user; ThermalPressure thermal; int expected; };
  constexpr Case cases[] = {
      {0, ThermalPressure::Nominal, 0},
      {0, ThermalPressure::Fair, 0},
      {0, ThermalPressure::Serious, 30},
      {0, ThermalPressure::Critical, 24},
      {-1, ThermalPressure::Serious, 30},
      {60, ThermalPressure::Nominal, 60},
      {60, ThermalPressure::Fair, 60},
      {60, ThermalPressure::Serious, 30},
      {60, ThermalPressure::Critical, 24},
      {40, ThermalPressure::Serious, 30},
      {30, ThermalPressure::Serious, 30},
      {24, ThermalPressure::Critical, 24},
      {24, ThermalPressure::Nominal, 24},
  };
  for (const auto& c : cases) {
    const int actual = EffectiveFpsLimit(c.user, c.thermal);
    if (actual != c.expected) {
      std::fprintf(stderr, "limit=%d thermal=%d expected=%d got=%d\n",
                   c.user, int(c.thermal), c.expected, actual);
      return 1;
    }
  }
  return 0;
}
