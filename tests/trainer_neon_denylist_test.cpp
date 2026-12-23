#include "trainer_neon_denylist.h"

#ifdef NDEBUG
#undef NDEBUG
#endif
#include <cassert>
#include <cstdint>

using namespace recomp::gen::trainer::neon;

int main() {
  static_assert(kDenylistCount == 95);
  std::size_t categoryCounts[7]{};
  for (std::size_t i = 0; i < kDenylistCount; ++i) {
    switch (kDenylist[i].category) {
      case DenyCategory::Bike: ++categoryCounts[0]; break;
      case DenyCategory::Boat: ++categoryCounts[1]; break;
      case DenyCategory::Helicopter: ++categoryCounts[2]; break;
      case DenyCategory::Commercial: ++categoryCounts[3]; break;
      case DenyCategory::Industrial: ++categoryCounts[4]; break;
      case DenyCategory::PublicService: ++categoryCounts[5]; break;
      case DenyCategory::Emergency: ++categoryCounts[6]; break;
    }
    for (std::size_t j = i + 1; j < kDenylistCount; ++j)
      assert(kDenylist[i].modelHash != kDenylist[j].modelHash);
  }
  assert(categoryCounts[0] == 26);
  assert(categoryCounts[1] == 11);
  assert(categoryCounts[2] == 7);
  assert(categoryCounts[3] == 15);
  assert(categoryCounts[4] == 6);
  assert(categoryCounts[5] == 15);
  assert(categoryCounts[6] == 15);
  assert(IsDeniedModel(0x5D0AAC8Fu));  // AIRTUG
  assert(FindDenyEntry(0x5D0AAC8Fu)->category == DenyCategory::PublicService);
  assert(IsDeniedModel(0x47B9138Au));  // NRG900
  assert(FindDenyEntry(0x47B9138Au)->category == DenyCategory::Bike);
  assert(IsDeniedModel(0x45D56ADAu));  // AMBULANCE
  assert(FindDenyEntry(0x45D56ADAu)->category == DenyCategory::Emergency);
  assert(IsDeniedModel(0x31F0B376u));  // ANNIHILATOR
  assert(FindDenyEntry(0x31F0B376u)->category == DenyCategory::Helicopter);
  assert(IsDeniedModel(0xB820ED5Eu));  // BLADE
  assert(FindDenyEntry(0xB820ED5Eu)->category == DenyCategory::Boat);
  assert(IsDeniedModel(0x7A61B330u));  // BENSON
  assert(FindDenyEntry(0x7A61B330u)->category == DenyCategory::Commercial);
  assert(IsDeniedModel(0x32B91AE8u));  // BIFF
  assert(FindDenyEntry(0x32B91AE8u)->category == DenyCategory::Industrial);
  assert(!IsDeniedModel(0x3F637729u)); // COMET remains supported
  assert(DenyReasonForModel(0x3F637729u) == nullptr);
  assert(DenyReasonForModel(0x47B9138Au) != nullptr);
  assert(!IsDeniedModel(0u));
}
