// GTA IV vehicle model hashes. The order is shared with the in-game catalog.
// Hashes are model IDs (not native function IDs).
#pragma once

#include <cstddef>
#include <cstdint>

namespace recomp::gen::trainer {

struct VehicleModel {
  const char* label;
  uint32_t model_hash;
};

inline constexpr VehicleModel kVehicleModels[] = {
    {"Admiral", 0x4B5C5320u},
    {"Airtug", 0x5D0AAC8Fu},
    {"Ambulance", 0x45D56ADAu},
    {"Banshee", 0xC1E908D2u},
    {"Benson", 0x7A61B330u},
    {"Biff", 0x32B91AE8u},
    {"Blista", 0xEB70965Fu},
    {"Bobcat", 0x4020325Cu},
    {"Boxville", 0x898ECCEAu},
    {"Buccaneer", 0xD756460Cu},
    {"Burrito", 0xAFBB2CA4u},
    {"Burrito 2", 0xC9E8FF76u},
    {"Bus", 0xD577C962u},
    {"Cabby", 0x705A3E41u},
    {"Cavalcade", 0x779F23AAu},
    {"Chavos", 0xFBFD5B62u},
    {"Cognoscenti", 0x86FE0B60u},
    {"Comet", 0x3F637729u},
    {"Coquette", 0x067BC037u},
    {"DF8", 0x09B56631u},
    {"Dilettante", 0xBC993509u},
    {"Dukes", 0x2B26F456u},
    {"E109", 0x8A765902u},
    {"Emperor", 0xD7278283u},
    {"Rusty Emperor", 0x8FC3AADCu},
    {"Esperanto", 0xEF7ED55Du},
    {"Faction", 0x81A9CDDFu},
    {"FIB Car", 0x432EA949u},
    {"Feltzer", 0xBE9075F1u},
    {"Feroci", 0x3A196CEAu},
    {"Firetruck", 0x73920F8Eu},
    {"Flatbed", 0x50B0215Au},
    {"Fortune", 0x255FC509u},
    {"Forklift", 0x58E49664u},
    {"Futo", 0x7836CE2Fu},
    {"FXT", 0x28420460u},
    {"Habanero", 0x34B7390Fu},
    {"Hakumai", 0xEB9F21D3u},
    {"Huntley", 0x1D06D681u},
    {"Infernus", 0x18F25AC7u},
    {"Ingot", 0xB3206692u},
    {"Intruder", 0x34DD8AA1u},
    {"Landstalker", 0x4BA4E8DCu},
    {"Lokus", 0xFDCAF758u},
    {"Manana", 0x81634188u},
    {"Marbella", 0x4DC293EAu},
    {"Merit", 0xB4D8797Eu},
    {"Minivan", 0xED7EADA4u},
    {"Moonbeam", 0x1F52A43Fu},
    {"Mule", 0x35ED670Bu},
    {"NOOSE Patrol", 0x08DE2A8Bu},
    {"Oracle", 0x506434F6u},
    {"Packer", 0x21EEE87Du},
    {"Patriot", 0xCFCFEB3Bu},
    {"Perennial", 0x84282613u},
    {"Peyote", 0x6D19CCBCu},
    {"Pinnacle", 0x07D10BDCu},
    {"PMP 600", 0x5208A519u},
    {"Police Cruiser", 0x79FBB0C5u},
    {"Police Patrol", 0x9F05F101u},
    {"Police Patriot", 0xEB221FC2u},
    {"Pony", 0xF8DE29A8u},
    {"Premier", 0x8FB66F9Bu},
    {"Presidente", 0x8B0D2BA6u},
    {"Primo", 0xBB6B404Fu},
    {"Police Stockade", 0x8EB78F5Au},
    {"Rancher", 0x52DB01E0u},
    {"Rebla", 0x04F48FC4u},
    {"Romero", 0x2560B2FCu},
    {"Roman's Taxi", 0x8CD0264Cu},
    {"Ruiner", 0xF26CEFF9u},
    {"Sabre", 0xE53C7459u},
    {"Sabre 2", 0x4B5D021Eu},
    {"Sabre GT", 0x9B909C94u},
    {"Schafter", 0xECC96C3Fu},
    {"Sentinel", 0x50732C82u},
    {"Speedo", 0xCFB3870Cu},
    {"Stallion", 0x72A4C31Eu},
    {"Steed", 0x63FFE6ECu},
    {"Stockade", 0x6827CF72u},
    {"Stratum", 0x66B4FC45u},
    {"Stretch", 0x8B13F083u},
    {"Sultan", 0x39DA2754u},
    {"Sultan RS", 0xEE6024BCu},
    {"Super GT", 0x6C9962A9u},
    {"Taxi", 0xC703DB5Fu},
    {"Taxi 2", 0x480DAF95u},
    {"Trashmaster", 0x72435A19u},
    {"Turismo", 0x8EF34547u},
    {"Uranus", 0x5B73F5B7u},
    {"Vigero", 0xCEC6B9B7u},
    {"Vigero 2", 0x973141FCu},
    {"Vincent", 0xDD3BD501u},
    {"Virgo", 0xE2504942u},
    {"Voodoo", 0x779B4F2Du},
    {"Washington", 0x69F06B57u},
    {"Willard", 0x737DAEC2u},
    {"Yankee", 0xBE6FF06Au},
    {"Bobber", 0x92E56A2Cu},
    {"Faggio", 0x9229E4EBu},
    {"Hellfury", 0x22DC8E7Fu},
    {"NRG-900", 0x47B9138Au},
    {"PCJ-600", 0xC9CEAF06u},
    {"Sanchez", 0x2EF89E46u},
    {"Zombie", 0xDE05FB87u},
    {"Annihilator", 0x31F0B376u},
    {"Maverick", 0x9D0450CAu},
    {"Police Maverick", 0x1517D4D9u},
    {"Dinghy", 0x3D961290u},
    {"Jetmax", 0x33581161u},
    {"Marquis", 0xC1CE1183u},
    {"Predator", 0xE2E7D4ABu},
    {"Reefer", 0x68E27CB6u},
    {"Squalo", 0x17DF5EC2u},
    {"Tropic", 0x1149422Fu},
    {"Airport Feroci", 0x3D285C4Au},
    {"NOOSE Stockade", 0x71EF6313u},
    {"Airport Perennial", 0xA1363020u},
    {"Phantom", 0x809AA4CBu},
    {"Mr. Tasty", 0x22C16A2Fu},
    {"Ripley", 0xCD935EF9u},
    {"Tour Maverick", 0x78D70477u},
    {"Tuga", 0x3F724E66u},
    {"Solair", 0x50249008u},
};
inline constexpr size_t kVehicleModelCount = sizeof(kVehicleModels) / sizeof(kVehicleModels[0]);
inline constexpr int kVehicleSpawnCommandBase = 1000;
inline constexpr unsigned kVehicleStreamingTimeoutFrames = 600;
inline constexpr unsigned kVehicleGroundProbeTimeoutFrames = 180;

// A vehicle is safe to create only after both geometry and collision data
// have finished streaming. Keep the timeout policy deterministic and testable.
constexpr bool VehicleStreamingReady(bool model_loaded, bool collision_loaded) {
  return model_loaded && collision_loaded;
}
constexpr bool VehicleStreamingTimedOut(unsigned elapsed_frames) {
  return elapsed_frames > kVehicleStreamingTimeoutFrames;
}
constexpr bool VehicleGroundProbeTimedOut(unsigned elapsed_frames) {
  return elapsed_frames >= kVehicleGroundProbeTimeoutFrames;
}
constexpr bool IsValidVehicleGroundHeight(float height) {
  return height > -500.0f && height < 2000.0f;
}

constexpr bool IsValidVehicleHeading(float heading) {
  return heading >= 0.0f && heading < 360.0f;
}

// Validate the full player-relative spawn transform before passing coordinates
// into GTA's streaming and vehicle-creation natives. Comparisons also reject
// NaN and infinities without depending on platform-specific math helpers.
constexpr bool IsValidVehicleSpawnTransform(float x, float y, float z, float heading) {
  return x >= -10000.0f && x <= 10000.0f &&
         y >= -10000.0f && y <= 10000.0f &&
         z >= -10000.0f && z <= 10000.0f &&
         IsValidVehicleHeading(heading);
}

// Reject a surface result that is technically finite but implausibly far from
// the streamed probe altitude (for example, stale or unrelated world data).
constexpr bool IsPlausibleVehicleSurfaceHeight(float surface_height, float probe_z) {
  return IsValidVehicleGroundHeight(surface_height) &&
         probe_z > -500.0f && probe_z < 2000.0f &&
         surface_height > probe_z - 100.0f && surface_height < probe_z + 100.0f;
}

// Keep the UI, queue validation, and game-thread decoder on one command
// encoding. Invalid indices never become commands.
constexpr int EncodeVehicleSpawnCommand(std::size_t index) {
  return index < kVehicleModelCount
             ? kVehicleSpawnCommandBase + static_cast<int>(index)
             : 0;
}

constexpr bool IsVehicleSpawnCommand(int command) {
  return command >= kVehicleSpawnCommandBase &&
         static_cast<std::size_t>(command - kVehicleSpawnCommandBase) <
             kVehicleModelCount;
}

constexpr std::size_t DecodeVehicleSpawnCommand(int command) {
  return IsVehicleSpawnCommand(command)
             ? static_cast<std::size_t>(command - kVehicleSpawnCommandBase)
             : kVehicleModelCount;
}

// The game loop may take a queued vehicle request only when no prior request
// is being streamed. Ordinary trainer actions keep priority over deferred
// vehicle spawns, while legacy command 15 explicitly permits the spawn.
constexpr bool CanTakeVehicleSpawnCommand(int deferred_command, bool model_pending) {
  return deferred_command == 0 && !model_pending;
}

constexpr bool ShouldDispatchDeferredVehicleSpawn(int queued_command,
                                                   int deferred_vehicle_command) {
  return IsVehicleSpawnCommand(deferred_vehicle_command) &&
         (queued_command == 0 || queued_command == 15);
}

// Resolve the catalog index for the command that actually wins this frame.
// Legacy command 15 means "spawn the currently selected vehicle"; an encoded
// UI command or an eligible deferred request always carries its own index.
constexpr std::size_t ResolveVehicleSpawnIndex(int queued_command,
                                               int deferred_vehicle_command,
                                               std::size_t selected_index) {
  if (IsVehicleSpawnCommand(queued_command))
    return DecodeVehicleSpawnCommand(queued_command);
  if (ShouldDispatchDeferredVehicleSpawn(queued_command, deferred_vehicle_command))
    return DecodeVehicleSpawnCommand(deferred_vehicle_command);
  if (queued_command == 15 && selected_index < kVehicleModelCount)
    return selected_index;
  return kVehicleModelCount;
}

}  // namespace recomp::gen::trainer
