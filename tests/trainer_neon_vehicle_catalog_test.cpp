#include "trainer_neon_vehicle_catalog.h"
#include "trainer_neon_denylist.h"

#ifdef NDEBUG
#undef NDEBUG
#endif
#include <cassert>
#include <cstring>

using namespace recomp::gen::trainer::neon;

int main() {
  static_assert(kVehicleModelCount == 179);
  for (std::size_t i = 0; i < kVehicleModelCount; ++i) {
    assert(kVehicleModels[i].modelHash != 0);
    assert(kVehicleModels[i].model != nullptr);
    for (std::size_t j = i + 1; j < kVehicleModelCount; ++j) {
      assert(kVehicleModels[i].modelHash != kVehicleModels[j].modelHash);
      assert(std::strcmp(kVehicleModels[i].model, kVehicleModels[j].model) != 0);
    }
    const auto* found = FindVehicleModel(kVehicleModels[i].modelHash);
    assert(found == &kVehicleModels[i]);
    assert(std::strcmp(VehicleModelName(kVehicleModels[i].modelHash),
                       kVehicleModels[i].model) == 0);
  }
  assert(std::strcmp(VehicleModelName(0x3F637729u), "COMET") == 0);
  assert(std::strcmp(VehicleModelName(0x5D0AAC8Fu), "AIRTUG") == 0);
  assert(std::strcmp(VehicleModelName(0x47B9138Au), "NRG900") == 0);
  assert(VehicleModelName(0xFFFFFFFFu) == nullptr);
  assert(!IsCataloguedVehicleModel(0));
  for (std::size_t i = 0; i < kDenylistCount; ++i) {
    const auto* catalog = FindVehicleModel(kDenylist[i].modelHash);
    assert(catalog != nullptr);
    assert(std::strcmp(catalog->model, kDenylist[i].model) == 0);
  }
}
