#include <Foundation/Foundation.h>

#include <atomic>

#include "ios_fps_policy.h"

namespace {
std::atomic<int> g_ios_user_fps_limit{0};
}

// The runtime dylib owns this callback because it is linked before the app
// executable. Keep the user's selected limit and iOS thermal policy live.
extern "C" int GTAIVDynamicFpsLimit() {
  const int limit = g_ios_user_fps_limit.load(std::memory_order_relaxed);
  const NSProcessInfoThermalState thermal = NSProcessInfo.processInfo.thermalState;
  return recomp::ios::EffectiveFpsLimit(
      limit, static_cast<recomp::ios::ThermalPressure>(static_cast<int>(thermal)));
}

extern "C" void GTAIVSetUserFpsLimit(int limit) {
  g_ios_user_fps_limit.store(limit, std::memory_order_relaxed);
}
