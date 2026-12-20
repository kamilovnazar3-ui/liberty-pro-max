// Generated from the GTA IV 1.0.8.0 vehicles.img WFT audit.
// A bit is set only when the exported model has vertices weighted to extra_N.
// This proves a model-local Extra node exists; it does not assign a semantic part name.
#pragma once

#include <cstddef>
#include <cstdint>

namespace recomp::gen::trainer {

struct VehicleExtraMask { uint32_t model_hash; uint16_t mask; };
inline constexpr VehicleExtraMask kVehicleExtraMasks[] = {
    {0x04F48FC4u, 0x0F1u}, // rebla
    {0x08DE2A8Bu, 0x001u}, // noose
    {0x09B56631u, 0x003u}, // df8
    {0x1149422Fu, 0x01Fu}, // tropic
    {0x17DF5EC2u, 0x001u}, // squalo
    {0x18F25AC7u, 0x001u}, // infernus
    {0x1D06D681u, 0x021u}, // huntley
    {0x1F52A43Fu, 0x0EFu}, // moonbeam
    {0x21EEE87Du, 0x015u}, // packer
    {0x28420460u, 0x007u}, // fxt
    {0x2B26F456u, 0x03Fu}, // dukes
    {0x31F0B376u, 0x015u}, // annihilator
    {0x32B91AE8u, 0x006u}, // biff
    {0x34DD8AA1u, 0x0F0u}, // intruder
    {0x35ED670Bu, 0x07Fu}, // mule
    {0x39DA2754u, 0x073u}, // sultan
    {0x3A196CEAu, 0x0F1u}, // feroci
    {0x3D961290u, 0x003u}, // dinghy
    {0x4020325Cu, 0x0EFu}, // bobcat
    {0x45D56ADAu, 0x001u}, // ambulance
    {0x47B9138Au, 0x0F8u}, // nrg900
    {0x480DAF95u, 0x1F7u}, // taxi2
    {0x4B5D021Eu, 0x007u}, // sabre2
    {0x4BA4E8DCu, 0x053u}, // landstalker
    {0x506434F6u, 0x077u}, // oracle
    {0x50732C82u, 0x073u}, // sentinel
    {0x50B0215Au, 0x003u}, // flatbed
    {0x5208A519u, 0x071u}, // pmp600
    {0x52DB01E0u, 0x01Fu}, // rancher
    {0x58E49664u, 0x001u}, // forklift
    {0x5B73F5B7u, 0x0F4u}, // uranus
    {0x63FFE6ECu, 0x07Fu}, // steed
    {0x66B4FC45u, 0x073u}, // stratum
    {0x6C9962A9u, 0x001u}, // supergt
    {0x6D19CCBCu, 0x072u}, // peyote
    {0x705A3E41u, 0x037u}, // cabby
    {0x72A4C31Eu, 0x007u}, // stalion
    {0x779B4F2Du, 0x032u}, // voodoo
    {0x779F23AAu, 0x031u}, // cavalcade
    {0x7836CE2Fu, 0x0F7u}, // futo
    {0x79FBB0C5u, 0x001u}, // police
    {0x7A61B330u, 0x07Fu}, // benson
    {0x81634188u, 0x002u}, // manana
    {0x81A9CDDFu, 0x016u}, // faction
    {0x86FE0B60u, 0x010u}, // cognoscenti
    {0x898ECCEAu, 0x003u}, // boxville
    {0x8A765902u, 0x037u}, // e109
    {0x8B0D2BA6u, 0x011u}, // pres
    {0x8B13F083u, 0x001u}, // stretch
    {0x8EB78F5Au, 0x001u}, // pstockade
    {0x8EF34547u, 0x001u}, // turismo
    {0x8FC3AADCu, 0x007u}, // emperor2
    {0x92E56A2Cu, 0x1C3u}, // bobber
    {0x973141FCu, 0x007u}, // vigero2
    {0x9B909C94u, 0x003u}, // sabregt
    {0x9F05F101u, 0x001u}, // police2
    {0xAFBB2CA4u, 0x011u}, // burrito
    {0xB3206692u, 0x077u}, // ingot
    {0xBB6B404Fu, 0x0F3u}, // primo
    {0xBE6FF06Au, 0x07Fu}, // yankee
    {0xBE9075F1u, 0x016u}, // feltzer
    {0xC1E908D2u, 0x013u}, // banshee
    {0xC703DB5Fu, 0x1F3u}, // taxi
    {0xC9CEAF06u, 0x1FFu}, // pcj
    {0xCD935EF9u, 0x003u}, // ripley
    {0xCFB3870Cu, 0x003u}, // speedo
    {0xCFCFEB3Bu, 0x031u}, // patriot
    {0xD577C962u, 0x003u}, // bus
    {0xDB20A373u, 0x003u}, // wolfsbane
    {0xDD3BD501u, 0x001u}, // vincent
    {0xDDF716D8u, 0x1C3u}, // angel
    {0xDE05FB87u, 0x0E7u}, // zombieb
    {0xEB70965Fu, 0x07Fu}, // blista
    {0xEB9F21D3u, 0x071u}, // hakumai
    {0xECC96C3Fu, 0x0F1u}, // schafter
    {0xED7EADA4u, 0x003u}, // minivan
    {0xEE6024BCu, 0x001u}, // sultanrs
    {0xF26CEFF9u, 0x056u}, // ruiner
    {0xF8DE29A8u, 0x003u}, // pony
};
// Extra bones can be nested under another Extra bone in the WFT hierarchy.
// The child may be toggled only after its parent is active.
struct VehicleExtraDependency {
  uint32_t model_hash;
  uint8_t extra;
  uint16_t required_mask;
};
inline constexpr VehicleExtraDependency kVehicleExtraDependencies[] = {
    {0x4020325Cu, 2u, 0x001u}, // bobcat: extra_2 is under extra_1
    {0x4020325Cu, 3u, 0x001u}, // bobcat: extra_3 is under extra_1
    {0x4020325Cu, 4u, 0x001u}, // bobcat: extra_4 is under extra_1
    {0x4020325Cu, 7u, 0x001u}, // bobcat: extra_7 is under extra_1
    {0x705A3E41u, 5u, 0x001u}, // cabby: extra_5 is under extra_1
    {0x8A765902u, 3u, 0x002u}, // e109: extra_3 is under extra_2
    {0x1F52A43Fu, 8u, 0x040u}, // moonbeam: extra_8 is under extra_7
    {0xC703DB5Fu, 7u, 0x100u}, // taxi: extra_7 is under extra_9
    {0xC703DB5Fu, 8u, 0x100u}, // taxi: extra_8 is under extra_9
    {0x480DAF95u, 7u, 0x100u}, // taxi2: extra_7 is under extra_9
    {0x480DAF95u, 8u, 0x100u}, // taxi2: extra_8 is under extra_9
};
inline constexpr size_t kVehicleExtraDependencyCount =
    sizeof(kVehicleExtraDependencies) / sizeof(kVehicleExtraDependencies[0]);

inline constexpr size_t kVehicleExtraMaskCount =
    sizeof(kVehicleExtraMasks) / sizeof(kVehicleExtraMasks[0]);
inline constexpr uint16_t VehicleExtraMaskForModel(uint32_t model_hash) {
  for (const auto& entry : kVehicleExtraMasks)
    if (entry.model_hash == model_hash) return entry.mask;
  return 0;
}
inline constexpr uint16_t VehicleExtraDirectRequirementMaskForModel(
    uint32_t model_hash, unsigned extra) {
  uint16_t mask = 0;
  for (const auto& entry : kVehicleExtraDependencies)
    if (entry.model_hash == model_hash && entry.extra == extra)
      mask |= entry.required_mask;
  return mask;
}
inline constexpr uint16_t VehicleExtraRequiredMaskForModel(
    uint32_t model_hash, unsigned extra) {
  if (extra < 1 || extra > 9) return 0;
  uint16_t result = VehicleExtraDirectRequirementMaskForModel(model_hash, extra);
  for (unsigned pass = 0; pass < 9; ++pass) {
    const uint16_t before = result;
    for (unsigned candidate = 1; candidate <= 9; ++candidate)
      if (result & (uint16_t(1u) << (candidate - 1)))
        result |= VehicleExtraDirectRequirementMaskForModel(model_hash, candidate);
    if (result == before) break;
  }
  return result;
}
inline constexpr unsigned VehicleExtraDependencyDepthForModel(
    uint32_t model_hash, unsigned extra) {
  uint16_t mask = VehicleExtraRequiredMaskForModel(model_hash, extra);
  unsigned depth = 0;
  while (mask) { depth += mask & 1u; mask >>= 1; }
  return depth;
}
inline constexpr uint16_t VehicleExtraDependentMaskForModel(
    uint32_t model_hash, unsigned extra) {
  if (extra < 1 || extra > 9) return 0;
  const uint16_t bit = uint16_t(1u) << (extra - 1);
  uint16_t result = 0;
  for (unsigned candidate = 1; candidate <= 9; ++candidate)
    if (VehicleExtraRequiredMaskForModel(model_hash, candidate) & bit)
      result |= uint16_t(1u) << (candidate - 1);
  return result;
}
inline constexpr bool ModelHasVehicleExtra(uint32_t model_hash, unsigned extra) {
  return extra >= 1 && extra <= 9 &&
      (VehicleExtraMaskForModel(model_hash) & (uint16_t(1u) << (extra - 1))) != 0;
}

}  // namespace recomp::gen::trainer
