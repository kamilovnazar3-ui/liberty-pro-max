#include "trainer_vehicles.h"

#include <cstdio>
#include <cstring>
#include <unordered_set>

using recomp::gen::trainer::kVehicleModelCount;
using recomp::gen::trainer::kVehicleModels;

static_assert(kVehicleModelCount == 124, "The in-game vehicle catalog changed; review it deliberately.");

int main() {
  std::unordered_set<unsigned> hashes;
  for (std::size_t i = 0; i < kVehicleModelCount; ++i) {
    const auto& vehicle = kVehicleModels[i];
    if (!vehicle.label || vehicle.label[0] == '\0') {
      std::fprintf(stderr, "vehicle %zu has an empty label\n", i);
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
  }
  return 0;
}
