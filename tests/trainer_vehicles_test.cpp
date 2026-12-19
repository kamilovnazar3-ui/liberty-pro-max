#include "trainer_vehicles.h"

#include <cstdio>
#include <limits>
#include <cstring>
#include <unordered_set>
#include <string>

using recomp::gen::trainer::kVehicleModelCount;
using recomp::gen::trainer::kVehicleModels;
using namespace recomp::gen::trainer;

static_assert(VehicleGroundProbeTimedOut(180));
static_assert(!VehicleGroundProbeTimedOut(179));
static_assert(IsValidVehicleGroundHeight(0.0f));
static_assert(IsValidVehicleGroundHeight(-499.0f));
static_assert(IsValidVehicleGroundHeight(1999.0f));
static_assert(!IsValidVehicleGroundHeight(-500.0f));
static_assert(!IsValidVehicleGroundHeight(2000.0f));
static_assert(IsValidVehicleHeading(0.0f));
static_assert(IsValidVehicleHeading(359.9f));
static_assert(!IsValidVehicleHeading(-0.1f));
static_assert(!IsValidVehicleHeading(360.0f));
static_assert(!IsValidVehicleHeading(std::numeric_limits<float>::quiet_NaN()));
static_assert(!IsValidVehicleHeading(std::numeric_limits<float>::infinity()));
static_assert(IsValidVehicleSpawnTransform(0.0f, 0.0f, 0.0f, 0.0f));
static_assert(IsValidVehicleSpawnTransform(-10000.0f, 10000.0f, 50.0f, 359.9f));
static_assert(!IsValidVehicleSpawnTransform(-10000.1f, 0.0f, 0.0f, 90.0f));
static_assert(!IsValidVehicleSpawnTransform(0.0f, 10000.1f, 0.0f, 90.0f));
static_assert(!IsValidVehicleSpawnTransform(0.0f, 0.0f, -500.0f, 90.0f));
static_assert(!IsValidVehicleSpawnTransform(0.0f, 0.0f, 2000.0f, 90.0f));
static_assert(!IsValidVehicleSpawnTransform(0.0f, 0.0f, 0.0f, 360.0f));
static_assert(!IsValidVehicleSpawnTransform(std::numeric_limits<float>::quiet_NaN(), 0.0f, 0.0f, 90.0f));
static_assert(!IsValidVehicleSpawnTransform(0.0f, std::numeric_limits<float>::infinity(), 0.0f, 90.0f));
static_assert(!IsPlausibleVehicleSurfaceHeight(std::numeric_limits<float>::quiet_NaN(), 50.0f));
static_assert(!IsPlausibleVehicleSurfaceHeight(0.0f, std::numeric_limits<float>::infinity()));
static_assert(IsPlausibleVehicleSurfaceHeight(0.0f, 50.0f));
static_assert(IsPlausibleVehicleSurfaceHeight(-49.0f, 50.0f));
static_assert(!IsPlausibleVehicleSurfaceHeight(-51.0f, 50.0f));
static_assert(!IsPlausibleVehicleSurfaceHeight(151.0f, 50.0f));
static_assert(!IsPlausibleVehicleSurfaceHeight(0.0f, 2000.0f));
static_assert(VehicleStreamingReady(true, true));
static_assert(!VehicleStreamingReady(true, false));
static_assert(!VehicleStreamingReady(false, true));
static_assert(!VehicleStreamingReady(false, false));
static_assert(!VehicleStreamingTimedOut(kVehicleStreamingTimeoutFrames));
static_assert(VehicleStreamingTimedOut(kVehicleStreamingTimeoutFrames + 1));

static_assert(kVehicleModelCount == 124, "The in-game vehicle catalog changed; review it deliberately.");
static_assert(EncodeVehicleSpawnCommand(0) == kVehicleSpawnCommandBase);
static_assert(EncodeVehicleSpawnCommand(kVehicleModelCount - 1) ==
              kVehicleSpawnCommandBase + 123);
static_assert(EncodeVehicleSpawnCommand(kVehicleModelCount) == 0);
static_assert(IsVehicleSpawnCommand(kVehicleSpawnCommandBase));
static_assert(IsVehicleSpawnCommand(kVehicleSpawnCommandBase + 123));
static_assert(!IsVehicleSpawnCommand(kVehicleSpawnCommandBase - 1));
static_assert(!IsVehicleSpawnCommand(kVehicleSpawnCommandBase + 124));
static_assert(DecodeVehicleSpawnCommand(kVehicleSpawnCommandBase) == 0);
static_assert(DecodeVehicleSpawnCommand(kVehicleSpawnCommandBase + 123) == 123);
static_assert(DecodeVehicleSpawnCommand(kVehicleSpawnCommandBase + 124) ==
              kVehicleModelCount);
static_assert(CanTakeVehicleSpawnCommand(0, false));
static_assert(!CanTakeVehicleSpawnCommand(1000, false));
static_assert(!CanTakeVehicleSpawnCommand(0, true));
static_assert(ShouldDispatchDeferredVehicleSpawn(0, kVehicleSpawnCommandBase));
static_assert(ShouldDispatchDeferredVehicleSpawn(15, kVehicleSpawnCommandBase + 123));
static_assert(!ShouldDispatchDeferredVehicleSpawn(1, kVehicleSpawnCommandBase));
static_assert(!ShouldDispatchDeferredVehicleSpawn(0, 0));
static_assert(!ShouldDispatchDeferredVehicleSpawn(0, kVehicleSpawnCommandBase + 124));
static_assert(ResolveVehicleSpawnIndex(15, 0, 17) == 17);
static_assert(ResolveVehicleSpawnIndex(0, kVehicleSpawnCommandBase + 123, 17) == 123);
static_assert(ResolveVehicleSpawnIndex(kVehicleSpawnCommandBase + 4,
                                       kVehicleSpawnCommandBase + 123, 17) == 4);
static_assert(ResolveVehicleSpawnIndex(15, 0, kVehicleModelCount) == kVehicleModelCount);
static_assert(ResolveVehicleSpawnIndex(1, 0, 17) == kVehicleModelCount);

int main() {
  if (IsValidVehicleGroundHeight(std::numeric_limits<float>::quiet_NaN())) {
    std::fprintf(stderr, "NaN ground height was accepted\n");
    return 1;
  }
  std::unordered_set<unsigned> hashes;
  std::unordered_set<std::string> labels;
  for (std::size_t i = 0; i < kVehicleModelCount; ++i) {
    const auto& vehicle = kVehicleModels[i];
    if (!vehicle.label || vehicle.label[0] == '\0') {
      std::fprintf(stderr, "vehicle %zu has an empty label\n", i);
      return 1;
    }
    if (!labels.insert(vehicle.label).second) {
      std::fprintf(stderr, "duplicate vehicle label: %s\n", vehicle.label);
      return 1;
    }
    if (vehicle.model_hash == 0) {
      std::fprintf(stderr, "vehicle %s has a zero model hash\n", vehicle.label);
      return 1;
    }
    if (!hashes.insert(vehicle.model_hash).second) {
      std::fprintf(stderr, "duplicate model hash: %08X (%s)\n",
                   vehicle.model_hash, vehicle.label);
      return 1;
    }
    const int command = EncodeVehicleSpawnCommand(i);
    if (!IsVehicleSpawnCommand(command) || DecodeVehicleSpawnCommand(command) != i) {
      std::fprintf(stderr, "vehicle command round-trip failed for %s (index %zu)\n",
                   vehicle.label, i);
      return 1;
    }
  }
  return 0;
}
