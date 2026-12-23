#pragma once

#include <cstddef>
#include <cstdint>

namespace recomp::gen::trainer::neon {

enum class DenyCategory : std::uint8_t {
  Bike, Boat, Helicopter, Commercial, Industrial, PublicService, Emergency
};

struct DenyEntry {
  std::uint32_t modelHash;
  const char* model;
  DenyCategory category;
};

// Exact hash/category pairs extracted from LibertyCityCustoms.net.dll's
// embedded VehicleNeonDenylist.csv (95 rows). Hashes are stored as uint32_t;
// the CSV represented some of them as signed decimal integers.
inline constexpr DenyEntry kDenylist[] = {
    {0x5D0AAC8Fu, "AIRTUG", DenyCategory::PublicService},
    {0x63ABADE7u, "AKUMA", DenyCategory::Bike},
    {0x45D56ADAu, "AMBULANCE", DenyCategory::Emergency},
    {0xDDF716D8u, "ANGEL", DenyCategory::Bike},
    {0x31F0B376u, "ANNIHILATOR", DenyCategory::Helicopter},
    {0x2189D250u, "APC", DenyCategory::Emergency},
    {0xEF1E8F88u, "AVAN", DenyCategory::PublicService},
    {0xF9300CC5u, "BATI", DenyCategory::Bike},
    {0xCADD5D2Du, "BATI2", DenyCategory::Bike},
    {0x7A61B330u, "BENSON", DenyCategory::Commercial},
    {0x32B91AE8u, "BIFF", DenyCategory::Industrial},
    {0xB820ED5Eu, "BLADE", DenyCategory::Boat},
    {0x92E56A2Cu, "BOBBER", DenyCategory::Bike},
    {0x898ECCEAu, "BOXVILLE", DenyCategory::Commercial},
    {0xAFBB2CA4u, "BURRITO", DenyCategory::Commercial},
    {0xC9E8FF76u, "BURRITO2", DenyCategory::Commercial},
    {0xD577C962u, "BUS", DenyCategory::PublicService},
    {0x2F03547Bu, "BUZZARD", DenyCategory::Helicopter},
    {0x705A3E41u, "CABBY", DenyCategory::PublicService},
    {0xC6C3242Du, "CABLECAR", DenyCategory::PublicService},
    {0x44623884u, "CADDY", DenyCategory::PublicService},
    {0x77934CEEu, "DAEMON", DenyCategory::Bike},
    {0xE7AD9DF9u, "DIABOLUS", DenyCategory::Bike},
    {0x3D961290u, "DINGHY", DenyCategory::Boat},
    {0x9C669788u, "DOUBLE", DenyCategory::Bike},
    {0x971AB25Bu, "DOUBLE2", DenyCategory::Bike},
    {0x9229E4EBu, "FAGGIO", DenyCategory::Bike},
    {0x0350D1ABu, "FAGGIO2", DenyCategory::Bike},
    {0x432EA949u, "FBI", DenyCategory::Emergency},
    {0x3D285C4Au, "FEROCI2", DenyCategory::PublicService},
    {0x73920F8Eu, "FIRETRUK", DenyCategory::Emergency},
    {0x50B0215Au, "FLATBED", DenyCategory::Industrial},
    {0x98CC6F33u, "FLOATER", DenyCategory::Boat},
    {0x58E49664u, "FORKLIFT", DenyCategory::Industrial},
    {0x97FA4F36u, "GBURRITO", DenyCategory::Commercial},
    {0x4B6C568Au, "HAKUCHOU", DenyCategory::Bike},
    {0xF0C2A91Fu, "HAKUCHOU2", DenyCategory::Bike},
    {0x22DC8E7Fu, "HELLFURY", DenyCategory::Bike},
    {0x11F76C14u, "HEXER", DenyCategory::Bike},
    {0xF683EACAu, "INNOVATION", DenyCategory::Bike},
    {0x33581161u, "JETMAX", DenyCategory::Boat},
    {0x2FCECEB7u, "LYCAN", DenyCategory::Bike},
    {0xC1CE1183u, "MARQUIS", DenyCategory::Boat},
    {0x9D0450CAu, "MAVERICK", DenyCategory::Helicopter},
    {0x22C16A2Fu, "MRTASTY", DenyCategory::Commercial},
    {0x35ED670Bu, "MULE", DenyCategory::Commercial},
    {0xA0438767u, "NIGHTBLADE", DenyCategory::Bike},
    {0x08DE2A8Bu, "NOOSE", DenyCategory::Emergency},
    {0x47B9138Au, "NRG900", DenyCategory::Bike},
    {0x71EF6313u, "NSTOCKADE", DenyCategory::Emergency},
    {0x21EEE87Du, "PACKER", DenyCategory::Industrial},
    {0x0C5E290Fu, "PACKER2", DenyCategory::Industrial},
    {0x885F3671u, "PBUS", DenyCategory::Emergency},
    {0xC9CEAF06u, "PCJ", DenyCategory::Bike},
    {0xA1363020u, "PERENNIAL2", DenyCategory::PublicService},
    {0x809AA4CBu, "PHANTOM", DenyCategory::Industrial},
    {0x79FBB0C5u, "POLICE", DenyCategory::Emergency},
    {0x9F05F101u, "POLICE2", DenyCategory::Emergency},
    {0x71FA16EAu, "POLICE3", DenyCategory::Emergency},
    {0x8A63C7B9u, "POLICE4", DenyCategory::Emergency},
    {0xFDEFAEC3u, "POLICEB", DenyCategory::Emergency},
    {0x36299F36u, "POLICEW", DenyCategory::Emergency},
    {0x1517D4D9u, "POLMAV", DenyCategory::Helicopter},
    {0xEB221FC2u, "POLPATRIOT", DenyCategory::Emergency},
    {0xF8DE29A8u, "PONY", DenyCategory::Commercial},
    {0xE2E7D4ABu, "PREDATOR", DenyCategory::Boat},
    {0x8EB78F5Au, "PSTOCKADE", DenyCategory::Emergency},
    {0x68E27CB6u, "REEFER", DenyCategory::Boat},
    {0xEA9789D1u, "REVENANT", DenyCategory::Bike},
    {0xCD935EF9u, "RIPLEY", DenyCategory::PublicService},
    {0x2560B2FCu, "ROMERO", DenyCategory::Commercial},
    {0x2EF89E46u, "SANCHEZ", DenyCategory::Bike},
    {0x3E48BF23u, "SKYLIFT", DenyCategory::Helicopter},
    {0x2B7F9DE3u, "SLAMVAN", DenyCategory::Commercial},
    {0x38527DECu, "SMUGGLER", DenyCategory::Boat},
    {0xCFB3870Cu, "SPEEDO", DenyCategory::Commercial},
    {0x17DF5EC2u, "SQUALO", DenyCategory::Boat},
    {0x63FFE6ECu, "STEED", DenyCategory::Commercial},
    {0x6827CF72u, "STOCKADE", DenyCategory::Commercial},
    {0x8B887FDBu, "SUBWAY_HI", DenyCategory::PublicService},
    {0x2FBC4D30u, "SUBWAY_LO", DenyCategory::PublicService},
    {0xEBC24DF2u, "SWIFT", DenyCategory::Helicopter},
    {0xC703DB5Fu, "TAXI", DenyCategory::PublicService},
    {0x480DAF95u, "TAXI2", DenyCategory::PublicService},
    {0x78D70477u, "TOURMAV", DenyCategory::Helicopter},
    {0xB12314E0u, "TOWTRUCK", DenyCategory::PublicService},
    {0x72435A19u, "TRASH", DenyCategory::PublicService},
    {0x1149422Fu, "TROPIC", DenyCategory::Boat},
    {0x3F724E66u, "TUGA", DenyCategory::Boat},
    {0xF79A00F7u, "VADER", DenyCategory::Bike},
    {0xFB5D56B8u, "WAYFARER", DenyCategory::Bike},
    {0xDB20A373u, "WOLFSBANE", DenyCategory::Bike},
    {0xBE6FF06Au, "YANKEE", DenyCategory::Commercial},
    {0x8EDCFA90u, "YANKEE2", DenyCategory::Commercial},
    {0xDE05FB87u, "ZOMBIEB", DenyCategory::Bike},
};
inline constexpr std::size_t kDenylistCount =
    sizeof(kDenylist) / sizeof(kDenylist[0]);

inline constexpr const DenyEntry* FindDenyEntry(std::uint32_t modelHash) {
  for (const DenyEntry& entry : kDenylist)
    if (entry.modelHash == modelHash) return &entry;
  return nullptr;
}

inline constexpr bool IsDeniedModel(std::uint32_t modelHash) {
  return FindDenyEntry(modelHash) != nullptr;
}

inline constexpr const char* DenyReason(DenyCategory category) {
  switch (category) {
    case DenyDenyCategory::Bike: return "Motorcycles are excluded.";
    case DenyDenyCategory::Boat: return "Boats are excluded.";
    case DenyDenyCategory::Helicopter: return "Helicopters are excluded.";
    case DenyDenyCategory::Commercial: return "Commercial vehicles are excluded.";
    case DenyDenyCategory::Industrial: return "Industrial vehicles are excluded.";
    case DenyDenyCategory::PublicService: return "Public service vehicles are excluded.";
    case DenyDenyCategory::Emergency: return "Emergency vehicles are excluded.";
  }
  return "This vehicle is excluded.";
}

inline constexpr const char* DenyReasonForModel(std::uint32_t modelHash) {
  const DenyEntry* entry = FindDenyEntry(modelHash);
  return entry ? DenyReason(entry->category) : nullptr;
}

}  // namespace recomp::gen::trainer::neon
