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
    {0x5D0AAC8Fu, "AIRTUG", Category::PublicService},
    {0x63ABADE7u, "AKUMA", Category::Bike},
    {0x45D56ADAu, "AMBULANCE", Category::Emergency},
    {0xDDF716D8u, "ANGEL", Category::Bike},
    {0x31F0B376u, "ANNIHILATOR", Category::Helicopter},
    {0x2189D250u, "APC", Category::Emergency},
    {0xEF1E8F88u, "AVAN", Category::PublicService},
    {0xF9300CC5u, "BATI", Category::Bike},
    {0xCADD5D2Du, "BATI2", Category::Bike},
    {0x7A61B330u, "BENSON", Category::Commercial},
    {0x32B91AE8u, "BIFF", Category::Industrial},
    {0xB820ED5Eu, "BLADE", Category::Boat},
    {0x92E56A2Cu, "BOBBER", Category::Bike},
    {0x898ECCEAu, "BOXVILLE", Category::Commercial},
    {0xAFBB2CA4u, "BURRITO", Category::Commercial},
    {0xC9E8FF76u, "BURRITO2", Category::Commercial},
    {0xD577C962u, "BUS", Category::PublicService},
    {0x2F03547Bu, "BUZZARD", Category::Helicopter},
    {0x705A3E41u, "CABBY", Category::PublicService},
    {0xC6C3242Du, "CABLECAR", Category::PublicService},
    {0x44623884u, "CADDY", Category::PublicService},
    {0x77934CEEu, "DAEMON", Category::Bike},
    {0xE7AD9DF9u, "DIABOLUS", Category::Bike},
    {0x3D961290u, "DINGHY", Category::Boat},
    {0x9C669788u, "DOUBLE", Category::Bike},
    {0x971AB25Bu, "DOUBLE2", Category::Bike},
    {0x9229E4EBu, "FAGGIO", Category::Bike},
    {0x0350D1ABu, "FAGGIO2", Category::Bike},
    {0x432EA949u, "FBI", Category::Emergency},
    {0x3D285C4Au, "FEROCI2", Category::PublicService},
    {0x73920F8Eu, "FIRETRUK", Category::Emergency},
    {0x50B0215Au, "FLATBED", Category::Industrial},
    {0x98CC6F33u, "FLOATER", Category::Boat},
    {0x58E49664u, "FORKLIFT", Category::Industrial},
    {0x97FA4F36u, "GBURRITO", Category::Commercial},
    {0x4B6C568Au, "HAKUCHOU", Category::Bike},
    {0xF0C2A91Fu, "HAKUCHOU2", Category::Bike},
    {0x22DC8E7Fu, "HELLFURY", Category::Bike},
    {0x11F76C14u, "HEXER", Category::Bike},
    {0xF683EACAu, "INNOVATION", Category::Bike},
    {0x33581161u, "JETMAX", Category::Boat},
    {0x2FCECEB7u, "LYCAN", Category::Bike},
    {0xC1CE1183u, "MARQUIS", Category::Boat},
    {0x9D0450CAu, "MAVERICK", Category::Helicopter},
    {0x22C16A2Fu, "MRTASTY", Category::Commercial},
    {0x35ED670Bu, "MULE", Category::Commercial},
    {0xA0438767u, "NIGHTBLADE", Category::Bike},
    {0x08DE2A8Bu, "NOOSE", Category::Emergency},
    {0x47B9138Au, "NRG900", Category::Bike},
    {0x71EF6313u, "NSTOCKADE", Category::Emergency},
    {0x21EEE87Du, "PACKER", Category::Industrial},
    {0x0C5E290Fu, "PACKER2", Category::Industrial},
    {0x885F3671u, "PBUS", Category::Emergency},
    {0xC9CEAF06u, "PCJ", Category::Bike},
    {0xA1363020u, "PERENNIAL2", Category::PublicService},
    {0x809AA4CBu, "PHANTOM", Category::Industrial},
    {0x79FBB0C5u, "POLICE", Category::Emergency},
    {0x9F05F101u, "POLICE2", Category::Emergency},
    {0x71FA16EAu, "POLICE3", Category::Emergency},
    {0x8A63C7B9u, "POLICE4", Category::Emergency},
    {0xFDEFAEC3u, "POLICEB", Category::Emergency},
    {0x36299F36u, "POLICEW", Category::Emergency},
    {0x1517D4D9u, "POLMAV", Category::Helicopter},
    {0xEB221FC2u, "POLPATRIOT", Category::Emergency},
    {0xF8DE29A8u, "PONY", Category::Commercial},
    {0xE2E7D4ABu, "PREDATOR", Category::Boat},
    {0x8EB78F5Au, "PSTOCKADE", Category::Emergency},
    {0x68E27CB6u, "REEFER", Category::Boat},
    {0xEA9789D1u, "REVENANT", Category::Bike},
    {0xCD935EF9u, "RIPLEY", Category::PublicService},
    {0x2560B2FCu, "ROMERO", Category::Commercial},
    {0x2EF89E46u, "SANCHEZ", Category::Bike},
    {0x3E48BF23u, "SKYLIFT", Category::Helicopter},
    {0x2B7F9DE3u, "SLAMVAN", Category::Commercial},
    {0x38527DECu, "SMUGGLER", Category::Boat},
    {0xCFB3870Cu, "SPEEDO", Category::Commercial},
    {0x17DF5EC2u, "SQUALO", Category::Boat},
    {0x63FFE6ECu, "STEED", Category::Commercial},
    {0x6827CF72u, "STOCKADE", Category::Commercial},
    {0x8B887FDBu, "SUBWAY_HI", Category::PublicService},
    {0x2FBC4D30u, "SUBWAY_LO", Category::PublicService},
    {0xEBC24DF2u, "SWIFT", Category::Helicopter},
    {0xC703DB5Fu, "TAXI", Category::PublicService},
    {0x480DAF95u, "TAXI2", Category::PublicService},
    {0x78D70477u, "TOURMAV", Category::Helicopter},
    {0xB12314E0u, "TOWTRUCK", Category::PublicService},
    {0x72435A19u, "TRASH", Category::PublicService},
    {0x1149422Fu, "TROPIC", Category::Boat},
    {0x3F724E66u, "TUGA", Category::Boat},
    {0xF79A00F7u, "VADER", Category::Bike},
    {0xFB5D56B8u, "WAYFARER", Category::Bike},
    {0xDB20A373u, "WOLFSBANE", Category::Bike},
    {0xBE6FF06Au, "YANKEE", Category::Commercial},
    {0x8EDCFA90u, "YANKEE2", Category::Commercial},
    {0xDE05FB87u, "ZOMBIEB", Category::Bike},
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
    case DenyCategory::Bike: return "Motorcycles are excluded.";
    case DenyCategory::Boat: return "Boats are excluded.";
    case DenyCategory::Helicopter: return "Helicopters are excluded.";
    case DenyCategory::Commercial: return "Commercial vehicles are excluded.";
    case DenyCategory::Industrial: return "Industrial vehicles are excluded.";
    case DenyCategory::PublicService: return "Public service vehicles are excluded.";
    case DenyCategory::Emergency: return "Emergency vehicles are excluded.";
  }
  return "This vehicle is excluded.";
}

inline constexpr const char* DenyReasonForModel(std::uint32_t modelHash) {
  const DenyEntry* entry = FindDenyEntry(modelHash);
  return entry ? DenyReason(entry->category) : nullptr;
}

}  // namespace recomp::gen::trainer::neon
