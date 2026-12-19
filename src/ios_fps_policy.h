#pragma once

#include <algorithm>

namespace recomp::ios {

enum class ThermalPressure : int {
  Nominal = 0,
  Fair = 1,
  Serious = 2,
  Critical = 3,
};

// A configured zero is explicitly Unlimited. Otherwise thermal pressure may
// lower, but never raise, the user's selected frame-rate ceiling.
constexpr int EffectiveFpsLimit(int user_limit, ThermalPressure pressure) {
  // Unlimited is not permission to ignore thermal pressure.
  // Keep it unlimited while cool, but apply a safety ceiling when iOS reports
  // serious or critical thermal state.
  if (pressure == ThermalPressure::Critical)
    return user_limit > 0 ? std::min(user_limit, 24) : 24;
  if (pressure == ThermalPressure::Serious)
    return user_limit > 0 ? std::min(user_limit, 30) : 30;
  return user_limit > 0 ? user_limit : 0;
}

}  // namespace recomp::ios
