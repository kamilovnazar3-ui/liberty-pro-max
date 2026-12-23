// A repeatable benchmark scene: the game's own script commands (natives)
// put the player at a fixed place, facing a fixed way with the camera
// behind, at a fixed time of day and weather, once the game has been
// running for a while after loading. Input scripts then walk or drive the
// same route every run, whatever way the camera faced after loading.
//
//   GTAIV_BENCH=x,y,z,heading[,hour,weather]: the scene;
//   GTAIV_BENCH=log: only the player's position and heading every 2 s
//   (logged after placing too).
//
// And, unless GTAIV_PLAY_LOG=0, every 5 s of play a line in the game's log
// with where the player is, on foot or in a car, the time of day and the
// interior: a crash report then says where it happened.
//
// Natives are looked up and called as ScriptHook does (iv-sdk,
// CTheScripts::FindNativeAddress and NativeInvoke), from the main loop,
// right after it has waited for the render thread (008A1860).

#include <algorithm>
#include <atomic>
#include <chrono>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <initializer_list>
#include <limits>
#include <vector>

#include "runtime/lifted.h"
#include "runtime/log.h"
#include "runtime/runtime.h"
#include "script_natives.h"
#include "trainer_neon.h"
#include "trainer_vehicle_extras.h"
#include "trainer_neon_profiles.h"
#include "trainer_neon_denylist.h"
#include "trainer_neon_storage.h"

#if defined(__APPLE__)
#include <TargetConditionals.h>
#endif
#if !defined(TARGET_OS_IPHONE) || !TARGET_OS_IPHONE
// Desktop builds have no UIKit/NSUserDefaults bridge; saved iOS profiles are
// intentionally unavailable there, so the existing generated layout remains.
extern "C" bool GtaivTrainerNeonProfileCounts(uint32_t, std::size_t[4]) {
  return false;
}
extern "C" bool GtaivTrainerLoadNeonProfile(uint32_t, float*, std::size_t,
                                              const std::size_t[4]) {
  return false;
}
extern "C" bool GtaivTrainerSaveNeonProfile(uint32_t, const float*,
                                              const std::size_t[4]) {
  return false;
}
extern "C" bool GtaivTrainerDeleteNeonProfile(uint32_t) { return false; }
extern "C" float GtaivTrainerLoadNeonHeightOffset(uint32_t) { return 0.0f; }
extern "C" bool GtaivTrainerSaveNeonHeightOffset(uint32_t, float) {
  return false;
}
extern "C" bool GtaivTrainerLoadNeonModelSettings(uint32_t, int* enabled,
    float* intensity, int* red, int* green, int* blue) {
  if (enabled) *enabled = 1;
  if (intensity) *intensity = 40.0f;
  if (red) *red = 0;
  if (green) *green = 100;
  if (blue) *blue = 255;
  return false;
}
extern "C" bool GtaivTrainerSaveNeonModelSettings(uint32_t, int, float,
    int, int, int) { return false; }
#endif

namespace {
std::atomic<int> gTrainerCurrentVehicleExtraMask{0};
std::atomic<int> gTrainerCurrentVehicleExtraActiveMask{0};
std::atomic<int> gTrainerCurrentVehicleEngineLevel{0};
std::atomic<int> gTrainerCurrentVehicleBrakeLevel{0};
std::atomic<int> gTrainerCurrentVehicleSuspensionLevel{0};
std::atomic<int> gTrainerCurrentVehicleTractionLevel{0};
std::atomic<uint32_t> gTrainerCurrentVehicleModelHash{0};
std::atomic<uint32_t> gTrainerNeonBoundsModelHash{0};
std::atomic<float> gTrainerNeonBounds[6]{};
}

extern "C" int GtaivTrainerCurrentVehicleExtraMask() {
  return gTrainerCurrentVehicleExtraMask.load(std::memory_order_relaxed);
}

extern "C" int GtaivTrainerCurrentVehicleExtraActiveMask() {
  return gTrainerCurrentVehicleExtraActiveMask.load(std::memory_order_relaxed);
}

extern "C" int GtaivTrainerCurrentVehicleEngineLevel() {
  return gTrainerCurrentVehicleEngineLevel.load(std::memory_order_relaxed);
}
extern "C" int GtaivTrainerCurrentVehicleBrakeLevel() {
  return gTrainerCurrentVehicleBrakeLevel.load(std::memory_order_relaxed);
}
extern "C" int GtaivTrainerCurrentVehicleSuspensionLevel() {
  return gTrainerCurrentVehicleSuspensionLevel.load(std::memory_order_relaxed);
}
extern "C" int GtaivTrainerCurrentVehicleTractionLevel() {
  return gTrainerCurrentVehicleTractionLevel.load(std::memory_order_relaxed);
}

extern "C" uint32_t GtaivTrainerCurrentVehicleModelHash() {
  return gTrainerCurrentVehicleModelHash.load(std::memory_order_relaxed);
}

extern "C" bool GtaivTrainerCurrentVehicleNeonBounds(uint32_t modelHash,
                                                       float bounds[6]) {
  if (!modelHash || !bounds ||
      gTrainerNeonBoundsModelHash.load(std::memory_order_acquire) != modelHash)
    return false;
  for (unsigned i = 0; i < 6; ++i) {
    bounds[i] = gTrainerNeonBounds[i].load(std::memory_order_relaxed);
    if (!std::isfinite(bounds[i])) return false;
  }
  return bounds[3] - bounds[0] > 0.1f &&
         bounds[4] - bounds[1] > 0.1f;
}

#if defined(__APPLE__)
#include <TargetConditionals.h>
#endif
#if defined(TARGET_OS_IOS) && TARGET_OS_IOS && !TARGET_OS_TV
void GtaivTouchContext(bool in_game, bool in_vehicle, bool menu);  // PC touch overlay
bool GtaivPauseSync(bool paused);
void GtaivPauseSample(float x, float y, int width, int height);
void GtaivTrainerOverlayContext(bool in_game, bool in_vehicle, bool menu);  // trainer overlay
extern "C" int GtaivTrainerTakeCommand();  // touch_ios.mm
extern "C" int GtaivTrainerTakeVehicleCommand();  // touch_ios.mm
extern "C" void GtaivTrainerQueueVehicleModel(uint32_t model_hash);  // gameplay_misc2.cpp
extern "C" int GtaivTrainerLoadSetting(int key, int fallback);  // touch_ios.mm
extern "C" void GtaivTrainerSaveSetting(int key, int value);  // touch_ios.mm
#endif

namespace recomp::gen {

void MainLoopWaitRender(Ctx& c);  // perf.cpp: 008A1860's lifted body, timed

namespace {

using natives::kFindPlayerPed;
using natives::kOut;
using natives::kSize;

enum : uint32_t {
  GET_PLAYER_ID = 0x62E319C6,
  CONVERT_INT_TO_PLAYERINDEX = 0x5996315E,
  GET_PLAYER_CHAR = 0x511454A9,
  GET_CHAR_COORDINATES = 0x2B5C06E6,
  GET_FIRST_BLIP_INFO_ID = 0x3BD729E9,
  GET_BLIP_COORDS = 0x4C1E75DB,
  GET_GROUND_Z_FOR_3D_COORD = 0x6D902EE3,
  GET_CAR_COORDINATES = 0x2D432EAB,
  GET_MODEL_DIMENSIONS = 0x191B7021,
  SET_CAR_COORDINATES = 0x567B6C56,
  GET_CHAR_HEADING = 0x057A3AC7,
  SET_CHAR_COORDINATES = 0x689D0F5F,
  SET_CHAR_HEADING = 0x46B5523B,
  SET_CAM_BEHIND_PED = 0x48740598,
  LOAD_SCENE = 0x39F62BFB,
  REQUEST_COLLISION_AT_POSN = 0x12ED0BC9,
  FORCE_TIME_OF_DAY = 0x0B9B5070,
  FORCE_WEATHER_NOW = 0x63737D31,
  IS_CHAR_IN_ANY_CAR = 0x71184DA3,
  IS_PAUSE_MENU_ACTIVE = 0x6C4568A7,
  SET_CHAR_HEALTH = 0x575E2880,
  SET_CHAR_INVINCIBLE = 0x2A58578B,
  ADD_SCORE = 0x537379A8,
  STORE_SCORE = 0x1E203014,
  ADD_ARMOUR_TO_CHAR = 0x1C623537,
  CLEAR_WANTED_LEVEL = 0x205622AC,
  GIVE_WEAPON_TO_CHAR = 0x03E90416,
  SET_CURRENT_CHAR_WEAPON = 0x6CF44DD6,
  ADD_AMMO_TO_CHAR = 0x1ADA0C3A,
  FIX_CAR = 0x3D562F78,
  GET_CAR_CHAR_IS_USING = 0x1B067237,
  GET_CAR_MODEL = 0x5FF84497,
  GET_CAR_HEALTH = 0x4D417CD3,
  GET_ENGINE_HEALTH = 0x2B0A05E0,
  GET_PETROL_TANK_HEALTH = 0x2C835642,
  GET_CAR_DEFORMATION_AT_POS = 0x1F913BC7,
  IS_CAR_DOOR_DAMAGED = 0x5AFE791F,
  IS_CAR_TYRE_BURST = 0x1DF623F9,
  IS_VEHICLE_EXTRA_TURNED_ON = 0x4B920E81,
  TURN_OFF_VEHICLE_EXTRA = 0x05966824,
  TURN_ON_VEHICLE_EXTRA_NO_REPAIR = 0xB421B0B3,  // optional custom native
  GET_OFFSET_FROM_CAR_IN_WORLD_COORDS = 0x7F8D3DD9,
  DRAW_LIGHT_WITH_RANGE = 0x30D27EB1,
  REQUEST_MODEL = 0x502B5185,
  IS_MODEL_IN_CDIMAGE = 0x771C2838,
  IS_THIS_MODEL_A_CAR = 0x6EA92FD5,
  IS_THIS_MODEL_A_BIKE = 0x57F46B33,
  HAS_MODEL_LOADED = 0x4E61480A,
  MARK_MODEL_AS_NO_LONGER_NEEDED = 0x0FA0E33,
  CREATE_CAR = 0x2F1D6843,
  WARP_CHAR_INTO_CAR = 0x73D3504A,
  GET_TIME_OF_DAY = 0x384B3876,
  GET_INTERIOR_FROM_CHAR = 0x028227F7,
  GET_MAX_AMMO_IN_CLIP = 0x01794A3C,
  SET_AMMO_IN_CLIP = 0x6E1A0A84,
  SET_CHAR_AMMO = 0x437D247E,
  GET_CLOSEST_CAR = 0x2CB303F8,
  DOES_VEHICLE_EXIST = 0x67A42263,
  TASK_ENTER_CAR_AS_DRIVER = 0x5BF03315,
  SET_CAR_FORWARD_SPEED = 0x65BB0060,
  GET_CAR_SPEED = 0x16DD2D00,
  DISPLAY_HUD = 0x52632919,
  DISPLAY_RADAR = 0x17920FA7,
  EXPLODE_CAR = 0x505518A2,
  TASK_COMBAT_HATED_TARGETS_AROUND_CHAR = 0x15012850,
  SET_PLAYER_NEVER_GETS_TIRED = 0x0DDC19F4,
  SET_POLICE_IGNORE_PLAYER = 0x619D51D3,
  SET_EVERYONE_IGNORE_PLAYER = 0x059901B9,
  SET_PLAYER_INVISIBLE_TO_AI = 0x68083431,
  SET_CHAR_PROOFS = 0x76F25B4B,
  SET_CHAR_VISIBLE = 0x04CF0105,
  SET_CAR_PROOFS = 0x137C35BA,
  SET_CAR_CAN_BE_VISIBLY_DAMAGED = 0x4727446B,
  SET_CHAR_MOVE_ANIM_SPEED_MULTIPLIER = 0x5DC456DE,
  SET_CHAR_MAX_MOVE_BLEND_RATIO = 0x640E7764,
  GET_CHAR_MAX_MOVE_BLEND_RATIO = 0x54AE4F4B,
  GET_CHAR_MOVE_ANIM_SPEED_MULTIPLIER = 0x325B1A34,
  SET_CHAR_GRAVITY = 0x602C46E7,
  SET_RANDOM_CAR_DENSITY_MULTIPLIER = 0x073505E0,
  SET_CAR_DENSITY_MULTIPLIER = 0x0AA73A12,
  SET_SCENARIO_PED_DENSITY_MULTIPLIER = 0x3F0022F7,
  SWITCH_MAD_DRIVERS = 0x34CB6291,
  SET_PED_DENSITY_MULTIPLIER = 0x540F2DF7,
  SET_TIME_SCALE = 0x24D467CC,
  GET_CHAR_VELOCITY = 0x3B977FD4,
  SET_CHAR_VELOCITY = 0x07C76803,
  GET_CLOSEST_CHAR = 0x0F4B0239,
  DOES_CHAR_EXIST = 0x46531797,
  FREEZE_CHAR_POSITION = 0x20266A86,
  SET_CAR_HEALTH = 0x49B6525C,
  SET_CAR_CAN_BE_DAMAGED = 0x394E733E,
  SET_CAR_COLOUR_COMBINATION = 0x0B823C8D,
  GET_NUM_CAR_COLOURS = 0x5AA025C2,
  GET_CAR_COLOURS = 0x6CAC3D62,
  CHANGE_CAR_COLOUR = 0x06441EAF,
  GET_EXTRA_CAR_COLOURS = 0x25B87BCA,
  SET_EXTRA_CAR_COLOURS = 0x6CB14354,
  GET_NUM_CAR_LIVERIES = 0x0A632BB4,
  GET_CAR_LIVERY = 0x10237666,
  SET_CAR_LIVERY = 0x2E9E149D,
  SET_ENGINE_HEALTH = 0x3F413561,
  SET_CAR_TRACTION = 0x278F2D0A,
  SET_PLAYER_FAST_RELOAD = 0x29B53DFF,
  ALTER_WANTED_LEVEL_NO_DROP = 0x5F3B6079,
  APPLY_WANTED_LEVEL_CHANGE_NOW = 0x705A6ED9,
  GET_CURRENT_CHAR_WEAPON = 0x5AB8289F,
  SET_CHAR_COMPONENT_VARIATION = 0x71A52973,
  GET_CHAR_DRAWABLE_VARIATION = 0x1A1A6D83,
  GET_CHAR_TEXTURE_VARIATION = 0x3A7B78C5,
  GET_NUMBER_OF_CHAR_DRAWABLE_VARIATIONS = 0x3C293296,
  GET_NUMBER_OF_CHAR_TEXTURE_VARIATIONS = 0x06C4113E,
  SET_CHAR_PROP_INDEX = 0x5FE95249,
  GET_CHAR_PROP_INDEX = 0x3AC85DB1,
  CLEAR_CHAR_PROP = 0x51546112,
};

uint32_t Bits(float f) {
  uint32_t u;
  std::memcpy(&u, &f, 4);
  return u;
}

float Float(uint32_t u) {
  float f;
  std::memcpy(&f, &u, 4);
  return f;
}

// Calls native `hash` with 4-byte arguments; returns its first result.
uint32_t Native(Ctx& c, uint32_t base, uint32_t hash, std::initializer_list<uint32_t> args) {
  const gaddr fn = natives::Find(c, hash);
  if (!fn) {
    WarnF("gtaiv: bench: no native %08X\n", hash);
    return 0;
  }
  return natives::Call(c, base, fn, args);
}

#if defined(TARGET_OS_IOS) && TARGET_OS_IOS && !TARGET_OS_TV
// GTA IV 1.0.8.0 CVehicle::m_pHandling and tHandlingData layout,
// cross-checked against the IV-SDK and this port's vehicles_misc.cpp.
constexpr uint32_t kTrainerVehiclePool = 0x01252CD0;
constexpr uint32_t kTrainerHandlingOffset = 0xE18;
constexpr uint32_t kTrainerHandlingSize = 0x110;
constexpr unsigned kTrainerHandlingSlots = 128;

struct TrainerHandlingSlot {
  uint32_t handle = 0;
  uint32_t original = 0;
  uint32_t clone = 0;
  uint8_t packageStage = 0;
  uint8_t engineLevel = 0;
  uint8_t brakeLevel = 0;
  uint8_t suspensionLevel = 0;
  uint8_t tractionLevel = 0;
};

TrainerHandlingSlot g_trainerHandlingSlots[kTrainerHandlingSlots]{};
uint32_t g_trainerHandlingPool = 0;
unsigned g_trainerHandlingPoolUsed = 0;

bool TrainerGuestRangeReadable(uint32_t address, uint32_t size) {
  if (!g_proc || !address || !size || address + size < address) return false;
  const uint32_t last = address + size - 1;
  const auto readable = [](uint32_t va) {
    return g_proc->mem.IsCommitted(va) &&
           (uint8_t(g_proc->mem.QueryProt(va)) & uint8_t(Prot::R)) != 0;
  };
  return readable(address) && readable(last);
}

// Convert GTA IV's vehicle pool handle (slot << 8 | generation byte)
// into the live CVehicle pointer, rejecting freed/reused slots.
uint32_t TrainerVehiclePointer(uint32_t handle) {
  const uint32_t pool = Rd32(kTrainerVehiclePool);
  if (!pool || !handle || handle == ~0u) return 0;
  const uint32_t slot = handle >> 8;
  const uint32_t count = Rd32(pool + 8);
  const uint32_t stride = Rd32(pool + 0xC);
  const uint32_t flags = Rd32(pool + 4);
  const uint32_t objects = Rd32(pool);
  if (!objects || !flags || !stride || slot >= count) return 0;
  if (Rd8(flags + slot) != (handle & 0xFFu)) return 0;
  return objects + slot * stride;
}

uint32_t TrainerAllocateHandlingClone() {
  if (!g_trainerHandlingPool) {
    constexpr uint32_t kPoolBytes = 0x10000;
    const uint64_t address = g_proc->vm.Reserve(0, kPoolBytes);
    if (!address || !g_proc->vm.Commit(address, kPoolBytes, Prot::RW)) return 0;
    g_trainerHandlingPool = uint32_t(address);
  }
  if (g_trainerHandlingPoolUsed >= kTrainerHandlingSlots) return 0;
  const uint32_t address =
      g_trainerHandlingPool + g_trainerHandlingPoolUsed * kTrainerHandlingSize;
  ++g_trainerHandlingPoolUsed;
  return address;
}

TrainerHandlingSlot* TrainerGetHandlingSlot(uint32_t handle, uint32_t vehicle) {
  if (!handle || !vehicle) return nullptr;
  const uint32_t currentHandling = Rd32(vehicle + kTrainerHandlingOffset);
  if (!TrainerGuestRangeReadable(currentHandling, kTrainerHandlingSize)) {
    WarnF("gtaiv: trainer: invalid handling pointer %08X for vehicle %08X\n",
          currentHandling, handle);
    return nullptr;
  }

  TrainerHandlingSlot* slot = nullptr;
  for (auto& candidate : g_trainerHandlingSlots) {
    if (candidate.handle == handle) {
      slot = &candidate;
      break;
    }
  }
  if (!slot) {
    for (auto& candidate : g_trainerHandlingSlots) {
      if (!candidate.handle || !TrainerVehiclePointer(candidate.handle)) {
        slot = &candidate;
        break;
      }
    }
    if (!slot) {
      WarnF("gtaiv: trainer: per-vehicle handling pool is full\n");
      return nullptr;
    }
    if (!slot->clone) slot->clone = TrainerAllocateHandlingClone();
    if (!slot->clone) {
      WarnF("gtaiv: trainer: unable to allocate private handling data\n");
      return nullptr;
    }
    slot->handle = handle;
    slot->original = currentHandling;
    slot->packageStage = 0;
    slot->engineLevel = 0;
    slot->brakeLevel = 0;
    slot->suspensionLevel = 0;
    slot->tractionLevel = 0;
  } else if (currentHandling != slot->clone) {
    // The game restored/replaced the vehicle's handling pointer. Treat the
    // newly installed pointer as its stock data and reset only this instance.
    slot->original = currentHandling;
    slot->packageStage = 0;
    slot->engineLevel = 0;
    slot->brakeLevel = 0;
    slot->suspensionLevel = 0;
    slot->tractionLevel = 0;
  }

  if (!TrainerGuestRangeReadable(slot->original, kTrainerHandlingSize))
    return nullptr;
  return slot;
}

bool TrainerApplyHandlingUpgrades(Ctx& c, uint32_t base, uint32_t handle,
                                    uint32_t vehicle, TrainerHandlingSlot& slot) {
  slot.engineLevel = std::min<uint8_t>(slot.engineLevel, 3);
  slot.brakeLevel = std::min<uint8_t>(slot.brakeLevel, 3);
  slot.suspensionLevel = std::min<uint8_t>(slot.suspensionLevel, 3);
  slot.tractionLevel = std::min<uint8_t>(slot.tractionLevel, 3);

  const bool anyUpgrade = slot.engineLevel || slot.brakeLevel ||
                          slot.suspensionLevel || slot.tractionLevel;
  if (!anyUpgrade) {
    if (Rd32(vehicle + kTrainerHandlingOffset) == slot.clone)
      Native(c, base, SET_CAR_TRACTION, {handle, Bits(1.0f)});
    Wr32(vehicle + kTrainerHandlingOffset, slot.original);
    WarnF("gtaiv: trainer: factory handling restored handle=%08X\n", handle);
    return true;
  }

  // Never write into the shared model handling table. Rebuild this vehicle's
  // private clone from its own original handling data before every adjustment.
  std::memcpy(GPtr(slot.clone), GPtr(slot.original), kTrainerHandlingSize);

  constexpr float kDriveFactor[] = {1.0f, 1.10f, 1.20f, 1.30f};
  constexpr float kInertiaFactor[] = {1.0f, 0.96f, 0.92f, 0.88f};
  constexpr float kSpeedFactor[] = {1.0f, 1.05f, 1.10f, 1.15f};
  constexpr float kBrakeFactor[] = {1.0f, 1.08f, 1.16f, 1.24f};
  constexpr float kSuspensionFactor[] = {1.0f, 1.04f, 1.08f, 1.12f};
  constexpr float kDampingFactor[] = {1.0f, 1.03f, 1.06f, 1.09f};
  constexpr float kTractionFactor[] = {1.0f, 1.08f, 1.16f, 1.25f};

  const auto scaleField = [&](uint32_t offset, float factor,
                              float minimum, float maximum) {
    const float value = Float(Rd32(slot.clone + offset));
    if (!std::isfinite(value) || value <= 0.0f) return;
    Wr32(slot.clone + offset,
         Bits(std::clamp(value * factor, minimum, maximum)));
  };

  // Engine: drive force, rotational inertia and per-gear velocity limits.
  scaleField(0x44, kDriveFactor[slot.engineLevel], 0.001f, 2.0f);
  scaleField(0x48, kInertiaFactor[slot.engineLevel], 0.05f, 10.0f);
  for (uint32_t offset = 0x4C; offset < 0x74; offset += 4)
    scaleField(offset, kSpeedFactor[slot.engineLevel], 1.0f, 400.0f);

  // Brakes: scale the vehicle's three braking fields independently.
  for (uint32_t offset = 0x74; offset <= 0x7C; offset += 4)
    scaleField(offset, kBrakeFactor[slot.brakeLevel], 0.001f, 3.0f);

  // Suspension: spring response and the two damping coefficients.
  scaleField(0xB4, kSuspensionFactor[slot.suspensionLevel], 0.001f, 10.0f);
  scaleField(0xB8, kDampingFactor[slot.suspensionLevel], 0.001f, 10.0f);
  scaleField(0xBC, kDampingFactor[slot.suspensionLevel], 0.001f, 10.0f);

  Wr32(vehicle + kTrainerHandlingOffset, slot.clone);
  Native(c, base, SET_CAR_TRACTION,
         {handle, Bits(kTractionFactor[slot.tractionLevel])});
  WarnF("gtaiv: trainer: independent upgrades handle=%08X engine=%u brakes=%u suspension=%u traction=%u\n",
        handle, unsigned(slot.engineLevel), unsigned(slot.brakeLevel),
        unsigned(slot.suspensionLevel), unsigned(slot.tractionLevel));
  return true;
}

bool TrainerApplyPerformanceStage(Ctx& c, uint32_t base, uint32_t handle,
                                  uint32_t vehicle, TrainerHandlingSlot& slot,
                                  uint32_t stage) {
  if (stage > 3) stage = 3;
  slot.packageStage = uint8_t(stage);
  slot.engineLevel = uint8_t(stage);
  slot.brakeLevel = uint8_t(stage);
  slot.suspensionLevel = uint8_t(stage);
  slot.tractionLevel = uint8_t(stage);
  return TrainerApplyHandlingUpgrades(c, base, handle, vehicle, slot);
}

// The stock TURN_OFF_VEHICLE_EXTRA native repairs the whole car when its
// third argument is false. Use the no-repair extension if present; otherwise
// only allow enabling on a car whose health, doors, tyres and sampled body
// deformation all pass a conservative pristine-vehicle check.
bool TrainerVehicleCleanEnoughForExtraEnable(Ctx& c, uint32_t base,
                                             uint32_t vehicle) {
  Wr32(base + kOut, 0);
  Native(c, base, GET_CAR_HEALTH, {vehicle, base + kOut});
  const uint32_t carHealth = Rd32(base + kOut);
  const float engineHealth = Float(Native(c, base, GET_ENGINE_HEALTH, {vehicle}));
  const float petrolHealth = Float(Native(c, base, GET_PETROL_TANK_HEALTH, {vehicle}));
  if (carHealth < 999u || !std::isfinite(engineHealth) ||
      !std::isfinite(petrolHealth) || engineHealth < 999.0f ||
      petrolHealth < 999.0f) return false;

  for (uint32_t door = 0; door < 6; ++door)
    if (Native(c, base, IS_CAR_DOOR_DAMAGED, {vehicle, door}) & 0xFFu) return false;
  for (uint32_t wheel = 0; wheel < 4; ++wheel)
    if (Native(c, base, IS_CAR_TYRE_BURST, {vehicle, wheel}) & 0xFFu) return false;

  static constexpr float xs[] = {-1.6f, 0.0f, 1.6f};
  static constexpr float ys[] = {-4.0f, -2.0f, 0.0f, 2.0f, 4.0f};
  static constexpr float zs[] = {0.35f, 1.0f, 1.65f};
  for (float x : xs) for (float y : ys) for (float z : zs) {
    Wr32(base + kOut, 0);
    Wr32(base + kOut + 4, 0);
    Wr32(base + kOut + 8, 0);
    Native(c, base, GET_CAR_DEFORMATION_AT_POS,
           {vehicle, Bits(x), Bits(y), Bits(z), base + kOut});
    const float dx = Float(Rd32(base + kOut));
    const float dy = Float(Rd32(base + kOut + 4));
    const float dz = Float(Rd32(base + kOut + 8));
    if (!std::isfinite(dx) || !std::isfinite(dy) || !std::isfinite(dz) ||
        std::fabs(dx) > 0.02f || std::fabs(dy) > 0.02f ||
        std::fabs(dz) > 0.02f) return false;
  }
  return true;
}

bool TrainerVehicleExtraIsOn(Ctx& c, uint32_t base, uint32_t vehicle,
                             unsigned extra) {
  return (Native(c, base, IS_VEHICLE_EXTRA_TURNED_ON,
                 {vehicle, extra}) & 0xFFu) != 0;
}

bool TrainerSetVehicleExtraEnabled(Ctx& c, uint32_t base, uint32_t vehicle,
                                   unsigned extra, bool enabled, gaddr noRepair) {
  const bool isOn = TrainerVehicleExtraIsOn(c, base, vehicle, extra);
  if (isOn == enabled) return true;
  if (!enabled) {
    Native(c, base, TURN_OFF_VEHICLE_EXTRA, {vehicle, extra, 1u});
    return !TrainerVehicleExtraIsOn(c, base, vehicle, extra);
  }
  if (noRepair) {
    return (natives::Call(c, base, noRepair, {vehicle, extra}) & 0xFFu) != 0;
  }
  if (!TrainerVehicleCleanEnoughForExtraEnable(c, base, vehicle)) return false;
  Native(c, base, TURN_OFF_VEHICLE_EXTRA, {vehicle, extra, 0u});
  return TrainerVehicleExtraIsOn(c, base, vehicle, extra);
}

#endif

namespace neon = trainer::neon;
neon::State neonState;

namespace {
struct RuntimeNeonPoint {
  neon::Point point;
  neon::Zone zone;
};

std::uint32_t gNeonProfileModel = 0;
std::uint32_t gNeonProfileVehicle = 0;
bool gNeonProfileChecked = false;
bool gNeonProfileGenerated = false;
std::vector<RuntimeNeonPoint> gNeonProfilePoints;
std::vector<RuntimeNeonPoint> gNeonProfileBasePoints;
std::vector<neon::Probe> gNeonProfileProbes;
std::uint32_t gNeonProfileCorrectedVehicle = 0;
float gNeonProfileHeightOffset = 0.0f;
bool gNeonModelEnabled = true;
float gNeonModelIntensity = 40.0f;
int gNeonModelRed = 0, gNeonModelGreen = 100, gNeonModelBlue = 255;
bool gNeonModelSettingsOverride = false;

void LoadNeonProfileForModel(std::uint32_t model) {
  gNeonProfileModel = model;
  gNeonProfileChecked = true;
  gNeonProfileHeightOffset = GtaivTrainerLoadNeonHeightOffset(model);
  int modelEnabled = 1, modelRed = 0, modelGreen = 100, modelBlue = 255;
  float modelIntensity = 40.0f;
  gNeonModelSettingsOverride = GtaivTrainerLoadNeonModelSettings(
      model, &modelEnabled, &modelIntensity, &modelRed, &modelGreen, &modelBlue);
  gNeonModelEnabled = modelEnabled != 0;
  gNeonModelIntensity = std::clamp(modelIntensity, 0.0f, 255.0f);
  gNeonModelRed = std::clamp(modelRed, 0, 255);
  gNeonModelGreen = std::clamp(modelGreen, 0, 255);
  gNeonModelBlue = std::clamp(modelBlue, 0, 255);
  gNeonProfilePoints.clear();
  gNeonProfileBasePoints.clear();
  gNeonProfileProbes.clear();
  gNeonProfileCorrectedVehicle = 0;
  gNeonProfileGenerated = false;

  std::size_t counts[4]{};
  if (!GtaivTrainerNeonProfileCounts(model, counts)) return;
  std::size_t total = 0;
  for (std::size_t count : counts) total += count;
  if (!total || total > neon::kZoneCount * neon::kMaxProfilePointsPerZone) return;

  std::vector<float> xyz(total * 3);
  if (!GtaivTrainerLoadNeonProfile(model, xyz.data(), total, counts)) return;

  std::size_t cursor = 0;
  for (std::size_t zone = 0; zone < neon::kZoneCount; ++zone) {
    for (std::size_t i = 0; i < counts[zone]; ++i) {
      neon::Point point{xyz[cursor], xyz[cursor + 1], xyz[cursor + 2]};
      cursor += 3;
      // Reject implausible local offsets before they reach game natives.
      if (!point.Valid() || std::fabs(point.x) > 20.0f ||
          std::fabs(point.y) > 20.0f || std::fabs(point.z) > 10.0f) {
        gNeonProfilePoints.clear();
        return;
      }
      gNeonProfilePoints.push_back(
          {point, static_cast<neon::Zone>(zone)});
    }
  }
  gNeonProfileProbes.resize(gNeonProfilePoints.size());
  gNeonProfileBasePoints = gNeonProfilePoints;
}

// ApplyInitialGroundCorrection from NeonLights.net.dll, once per live vehicle.
// Keep an unmodified model profile so a respawn on different terrain never
// accumulates the previous vehicle's world-height correction.
bool ApplyNeonInitialGroundCorrection(Ctx& c, uint32_t base, uint32_t vehicle,
                                      gaddr ground, gaddr offset,
                                      std::vector<RuntimeNeonPoint>& points) {
  if (!ground || !offset || points.empty()) return false;
  static gaddr getCarCoordinates = 0;
  if (!getCarCoordinates)
    getCarCoordinates = natives::Find(c, GET_CAR_COORDINATES);
  if (!getCarCoordinates) return false;

  const uint32_t invalid = Bits(std::numeric_limits<float>::quiet_NaN());
  static_assert(kOut + 4 * sizeof(float) <= kSize);
  for (unsigned i = 0; i < 3; ++i) Wr32(base + kOut + 4 * i, invalid);
  natives::Call(c, base, getCarCoordinates,
      {vehicle, base + kOut, base + kOut + 4, base + kOut + 8});
  const float vehicleX = Float(Rd32(base + kOut));
  const float vehicleY = Float(Rd32(base + kOut + 4));
  const float vehicleZ = Float(Rd32(base + kOut + 8));
  // The DLL invokes this correction once when vehicle configuration changes;
  // an unavailable/invalid sample skips correction rather than retrying it
  // every frame and shifting the profile later when collision data appears.
  if (!std::isfinite(vehicleX) || !std::isfinite(vehicleY) ||
      !std::isfinite(vehicleZ)) return true;

  Wr32(base + kOut + 12, invalid);
  natives::Call(c, base, ground,
      {Bits(vehicleX), Bits(vehicleY), Bits(vehicleZ + 5.0f),
       base + kOut + 12});
  const float groundZ = Float(Rd32(base + kOut + 12));
  if (!std::isfinite(groundZ)) return true;

  const float vehicleGroundDelta = vehicleZ - groundZ;
  if (vehicleGroundDelta < -1.0f || vehicleGroundDelta > 2.5f)
    return true;  // Original DLL skips correction when the vehicle is airborne/invalid.

  for (unsigned i = 0; i < 3; ++i) Wr32(base + kOut + 4 * i, invalid);
  natives::Call(c, base, offset,
      {vehicle, Bits(0.0f), Bits(0.0f), Bits(points.front().point.z),
       base + kOut, base + kOut + 4, base + kOut + 8});
  const float firstPointWorldZ = Float(Rd32(base + kOut + 8));
  if (!std::isfinite(firstPointWorldZ)) return true;

  const float correction =
      neon::InitialGroundCorrection(vehicleZ, groundZ, firstPointWorldZ);
  if (correction > 0.0f) {
    for (RuntimeNeonPoint& point : points) {
      point.point.z += correction;
    }
  }
  return true;
}
}  // namespace

// Called only by TrainerFrame with its guest scratch space. Native pointer
// outputs at kOut are not cleared by natives::Call, even on a failed lookup.
void DrawTrainerNeon(Ctx& c, uint32_t base, uint32_t player,
                      int red, int green, int blue, bool drawLights = true) {
  Wr32(base + kOut, 0);
  Native(c, base, GET_CAR_CHAR_IS_USING, {player, base + kOut});
  const uint32_t vehicle = Rd32(base + kOut);
  if (!vehicle || !(Native(c, base, DOES_VEHICLE_EXIST, {vehicle}) & 0xFFu)) {
    neonState.Select(0, 0);
    return;
  }
  Wr32(base + kOut, 0);
  Native(c, base, GET_CAR_MODEL, {vehicle, base + kOut});
  const uint32_t model = Rd32(base + kOut);
  neonState.Select(vehicle, model);
  // The PC denylist is used by Liberty City Customs to block kit purchases,
  // not by NeonScript_Tick to suppress rendering for an already configured model.
  if (!model) return;

  static gaddr point = 0, ground = 0, offset = 0, dimensions = 0;
  static uint32_t dimensionsModel = 0;
  static float dimMinX = std::numeric_limits<float>::quiet_NaN();
  static float dimMinY = std::numeric_limits<float>::quiet_NaN();
  static float dimMinZ = std::numeric_limits<float>::quiet_NaN();
  static float dimMaxX = std::numeric_limits<float>::quiet_NaN();
  static float dimMaxY = std::numeric_limits<float>::quiet_NaN();
  static float dimMaxZ = std::numeric_limits<float>::quiet_NaN();
  if (!point) point = natives::Find(c, DRAW_LIGHT_WITH_RANGE);
  if (!ground) ground = natives::Find(c, GET_GROUND_Z_FOR_3D_COORD);
  if (!offset) offset = natives::Find(c, GET_OFFSET_FROM_CAR_IN_WORLD_COORDS);
  if (!dimensions) dimensions = natives::Find(c, GET_MODEL_DIMENSIONS);
  if (dimensionsModel != model) {
    dimensionsModel = model;
    gTrainerNeonBoundsModelHash.store(0, std::memory_order_release);
    dimMinX = dimMinY = dimMinZ = dimMaxX = dimMaxY = dimMaxZ =
        std::numeric_limits<float>::quiet_NaN();
  }

  const uint32_t invalid = Bits(std::numeric_limits<float>::quiet_NaN());
  static_assert(kOut + 6 * sizeof(float) <= kSize);
  if (!neonState.hasBounds) {
    for (unsigned i = 0; i < 6; ++i) Wr32(base + kOut + 4 * i, invalid);
    if (dimensions) {
      natives::Call(c, base, dimensions, {model, base + kOut, base + kOut + 12});
    }
    dimMinX = Float(Rd32(base + kOut));
    dimMinY = Float(Rd32(base + kOut + 4));
    dimMinZ = Float(Rd32(base + kOut + 8));
    dimMaxX = Float(Rd32(base + kOut + 12));
    dimMaxY = Float(Rd32(base + kOut + 16));
    dimMaxZ = Float(Rd32(base + kOut + 20));
    const neon::Layout bounds{dimMinX, dimMinY, dimMinZ, dimMaxX, dimMaxY, dimMaxZ};
    if (bounds.Valid()) {
      neonState.layout = bounds;
      neonState.hasBounds = true;
      neonState.probes = {};
      gTrainerNeonBounds[0].store(dimMinX, std::memory_order_relaxed);
      gTrainerNeonBounds[1].store(dimMinY, std::memory_order_relaxed);
      gTrainerNeonBounds[2].store(dimMinZ, std::memory_order_relaxed);
      gTrainerNeonBounds[3].store(dimMaxX, std::memory_order_relaxed);
      gTrainerNeonBounds[4].store(dimMaxY, std::memory_order_relaxed);
      gTrainerNeonBounds[5].store(dimMaxZ, std::memory_order_relaxed);
      gTrainerNeonBoundsModelHash.store(model, std::memory_order_release);
    }
  }

  // Bounds are also cached while neon is disabled so the profile editor
  // can open with this model's automatic four-zone layout.
  if (!drawLights) return;

  const auto& layout = neonState.layout;
  if (!gNeonProfileChecked || gNeonProfileModel != model)
    LoadNeonProfileForModel(model);
  if (gNeonProfileVehicle != vehicle) {
    gNeonProfileVehicle = vehicle;
    gNeonProfileCorrectedVehicle = 0;
    if (!gNeonProfileBasePoints.empty())
      gNeonProfilePoints = gNeonProfileBasePoints;
    std::fill(gNeonProfileProbes.begin(), gNeonProfileProbes.end(), neon::Probe{});
  }
  // A saved model profile always wins. Otherwise create one four-zone
  // automatic layout from this model's dimensions and cache it until the
  // model changes. This replaces the old side/rear-only generic point set.
  if (gNeonProfilePoints.empty() && !gNeonProfileGenerated &&
      neonState.hasBounds) {
    const neon::Bounds bounds{layout.minX, layout.minY, layout.minZ,
                              layout.maxX, layout.maxY, layout.maxZ};
    const neon::ModelLayout automatic =
        neon::GenerateAutomaticLayout(model, bounds);
    gNeonProfileGenerated = true;
    if (automatic.Valid()) {
      for (std::size_t zone = 0; zone < neon::kZoneCount; ++zone) {
        for (const neon::Point& p : automatic.zones[zone])
          gNeonProfilePoints.push_back(
              {p, static_cast<neon::Zone>(zone)});
      }
      gNeonProfileProbes.resize(gNeonProfilePoints.size());
      gNeonProfileBasePoints = gNeonProfilePoints;
    }
  }
  if (!gNeonProfilePoints.empty() && gNeonProfileBasePoints.empty())
    gNeonProfileBasePoints = gNeonProfilePoints;
  if (gNeonProfileCorrectedVehicle != vehicle &&
      !gNeonProfileBasePoints.empty()) {
    gNeonProfilePoints = gNeonProfileBasePoints;
    if (ApplyNeonInitialGroundCorrection(c, base, vehicle, ground, offset,
                                         gNeonProfilePoints)) {
      gNeonProfileCorrectedVehicle = vehicle;
      std::fill(gNeonProfileProbes.begin(), gNeonProfileProbes.end(), neon::Probe{});
    }
  }
  // PC DLL metadata is loaded per model; absent entries use its defaults.
  if (!gNeonModelEnabled) return;
  const int lightRed = gNeonModelSettingsOverride ? gNeonModelRed : red;
  const int lightGreen = gNeonModelSettingsOverride ? gNeonModelGreen : green;
  const int lightBlue = gNeonModelSettingsOverride ? gNeonModelBlue : blue;
  const float lightIntensity = gNeonModelSettingsOverride
      ? gNeonModelIntensity : 40.0f;
  const bool hasCustomProfile = !gNeonProfilePoints.empty();
  unsigned draws = 0;
  const unsigned pointCount = hasCustomProfile
      ? static_cast<unsigned>(gNeonProfilePoints.size()) : layout.Count();
  if (point && offset) {
    for (unsigned i = 0; i < pointCount; ++i) {
      const RuntimeNeonPoint* custom =
          hasCustomProfile ? &gNeonProfilePoints[i] : nullptr;
      const float localX = custom ? custom->point.x : layout.X(i);
      const float localY = custom ? custom->point.y : layout.Y(i);
      // The DLL applies the model's separate HeightOffset after the
      // one-shot ground correction, without rewriting stored point Z values.
      const float localZ =
          (custom ? custom->point.z : layout.Z(i)) + gNeonProfileHeightOffset;

      // Match NeonLights.net.dll: apply ground correction once when the
      // vehicle profile is initialized, then transform and draw every zone
      // without per-frame ground probes.
      for (unsigned j = 0; j < 3; ++j) Wr32(base + kOut + 4 * j, invalid);
      natives::Call(c, base, offset,
          {vehicle, Bits(localX), Bits(localY), Bits(localZ),
           base + kOut, base + kOut + 4, base + kOut + 8});
      const float x = Float(Rd32(base + kOut));
      const float y = Float(Rd32(base + kOut + 4));
      const float lightZ = Float(Rd32(base + kOut + 8));
      if (!std::isfinite(x) || !std::isfinite(y) || !std::isfinite(lightZ) ||
          std::fabs(x) > 20000.0f || std::fabs(y) > 20000.0f ||
          std::fabs(lightZ) > 5000.0f) {
        if (i < 32) neonState.invalidMask |= 1u << i;
        continue;
      }

      // NeonLights.net.dll defaults: Range=1.4, Intensity=40.
      // DRAW_LIGHT_WITH_RANGE takes range before intensity.
      natives::Call(c, base, point,
          {Bits(x), Bits(y), Bits(lightZ), uint32_t(lightRed), uint32_t(lightGreen), uint32_t(lightBlue),
           Bits(1.4f), Bits(lightIntensity)});
      ++draws;
    }
  }

  // The original DLL has no per-frame ground-miss state in its draw loop.
  if (neonState.frames++ % 300 == 0) {
    WarnF("gtaiv: trainer neon: model=%08X point=%s ground=%s lights=%u "
          "rgb=%d,%d,%d offset=%s bounds=%s railX=%.2f/%.2f spanY=%.2f/%.2f localZ=%.2f "
          "missMask=%03X invalidMask=%03X\n",
          model, point ? "yes" : "no", ground ? "yes" : "no", draws,
          lightRed, lightGreen, lightBlue, offset ? "yes" : "no", neonState.hasBounds ? "model" : "default",
          hasCustomProfile ? gNeonProfilePoints.front().point.x : layout.X(0),
          hasCustomProfile ? gNeonProfilePoints.back().point.x : layout.X(1),
          hasCustomProfile ? gNeonProfilePoints.front().point.y : layout.Y(0),
          hasCustomProfile ? gNeonProfilePoints.back().point.y : layout.Y(pointCount ? pointCount - 1 : 0),
          hasCustomProfile ? gNeonProfilePoints.front().point.z : layout.Z(0),
          neonState.missMask, neonState.invalidMask);
    WarnF("gtaiv: trainer neon dimensions: model=%08X native=%s rawMin=%.3f,%.3f,%.3f "
          "rawMax=%.3f,%.3f,%.3f valid=%s\n",
          model, dimensions ? "yes" : "no",
          dimMinX, dimMinY, dimMinZ, dimMaxX, dimMaxY, dimMaxZ,
          neonState.hasBounds ? "yes" : "no");
    neonState.missMask = neonState.invalidMask = 0;
  }
}

// iOS invincibility toggle: command 1 calls SET_CHAR_INVINCIBLE on the game thread.
// Commands are queued by the UIKit overlay and executed here on GTA IV's
// main thread, where the script-native context and guest stack are valid.
void TrainerFrame(Ctx& c) {
  static bool invincible = false;
  static bool teleportPending = false;
  static float teleportX = 0.0f, teleportY = 0.0f;
  static float teleportProbeZ = 800.0f;
  static unsigned teleportProbeFrames = 0;
  static unsigned selectedVehicleIndex = 0;
  static bool trainerSettingsLoaded = false;
  static bool applySavedInvincibility = false;
  static unsigned weatherIndex = 0;
  static unsigned timePresetIndex = 0;
  static unsigned selectedWeaponIndex = 0;
  static bool infiniteStamina = false;
  static bool policeIgnore = false;
  static bool invisible = false;
  static bool playerProofs = false;
  static bool vehicleProofs = false;
  static uint32_t protectedVehicle = 0;
  static uint32_t frozenNearbyChar = 0;
  static bool fastRun = false;
  static uint32_t fastRunPed = 0;
  static float savedFastRunBlendRatio = 3.0f;
  static float savedFastRunAnimMultiplier = 1.0f;
  static bool lowGravity = false;
  static bool trafficOff = false;
  static bool infiniteAmmo = false;
  static bool noReload = false;
  static bool hudHidden = false;
  static bool chaosMode = false;
  static unsigned noReloadFrames = 0;
  static bool fastReload = false;
  static unsigned timeScaleMode = 0;
  static unsigned wantedPreset = 0;
  static unsigned ammoRefillFrames = 0;
  static unsigned paintCombination = 0;
  static float savedX = 0.0f, savedY = 0.0f, savedZ = 0.0f;
  static bool savedPositionValid = false;
  static bool savedOutfitValid = false;
  static uint32_t savedOutfitDrawable[5] = {};
  static uint32_t savedOutfitTexture[5] = {};
  static int32_t savedOutfitProps[11] = {-1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1};
  static bool neonEnabled = false;
  // Match NeonLights.net.dll's default Color.FromArgb(255, 0, 100, 255).
  static int neonRed = 0, neonGreen = 100, neonBlue = 255;
  static unsigned extraMaskRefreshTicks = 0;
  constexpr uint32_t trainerWeapons[] = {7, 10, 12, 13, 14, 15, 16};
  // GTA IV base-game land vehicles. Keep hashes sourced from the GTA IV model table.
  constexpr uint32_t trainerVehicles[] = {
      0x4B5C5320, // Admiral
      0x5D0AAC8F, // Airtug
      0x45D56ADA, // Ambulance
      0xC1E908D2, // Banshee
      0x7A61B330, // Benson
      0x32B91AE8, // Biff
      0xEB70965F, // Blista
      0x4020325C, // Bobcat
      0x898ECCEA, // Boxville
      0xD756460C, // Buccaneer
      0xAFBB2CA4, // Burrito
      0xC9E8FF76, // Burrito 2
      0xD577C962, // Bus
      0x705A3E41, // Cabby
      0x779F23AA, // Cavalcade
      0xFBFD5B62, // Chavos
      0x86FE0B60, // Cognoscenti
      0x3F637729, // Comet
      0x067BC037, // Coquette
      0x09B56631, // DF8
      0xBC993509, // Dilettante
      0x2B26F456, // Dukes
      0x8A765902, // E109
      0xD7278283, // Emperor
      0x8FC3AADC, // Rusty Emperor
      0xEF7ED55D, // Esperanto
      0x81A9CDDF, // Faction
      0x432EA949, // FIB Car
      0xBE9075F1, // Feltzer
      0x3A196CEA, // Feroci
      0x73920F8E, // Firetruck
      0x50B0215A, // Flatbed
      0x255FC509, // Fortune
      0x58E49664, // Forklift
      0x7836CE2F, // Futo
      0x28420460, // FXT
      0x34B7390F, // Habanero
      0xEB9F21D3, // Hakumai
      0x1D06D681, // Huntley
      0x18F25AC7, // Infernus
      0xB3206692, // Ingot
      0x34DD8AA1, // Intruder
      0x4BA4E8DC, // Landstalker
      0xFDCAF758, // Lokus
      0x81634188, // Manana
      0x4DC293EA, // Marbella
      0xB4D8797E, // Merit
      0xED7EADA4, // Minivan
      0x1F52A43F, // Moonbeam
      0x35ED670B, // Mule
      0x08DE2A8B, // NOOSE Patrol
      0x506434F6, // Oracle
      0x21EEE87D, // Packer
      0xCFCFEB3B, // Patriot
      0x84282613, // Perennial
      0x6D19CCBC, // Peyote
      0x07D10BDC, // Pinnacle
      0x5208A519, // PMP 600
      0x79FBB0C5, // Police Cruiser
      0x9F05F101, // Police Patrol
      0xEB221FC2, // Police Patriot
      0xF8DE29A8, // Pony
      0x8FB66F9B, // Premier
      0x8B0D2BA6, // Presidente
      0xBB6B404F, // Primo
      0x8EB78F5A, // Police Stockade
      0x52DB01E0, // Rancher
      0x04F48FC4, // Rebla
      0x2560B2FC, // Romero
      0x8CD0264C, // Roman's Taxi
      0xF26CEFF9, // Ruiner
      0xE53C7459, // Sabre
      0x4B5D021E, // Sabre 2
      0x9B909C94, // Sabre GT
      0xECC96C3F, // Schafter
      0x50732C82, // Sentinel
      0xCFB3870C, // Speedo
      0x72A4C31E, // Stallion
      0x63FFE6EC, // Steed
      0x6827CF72, // Stockade
      0x66B4FC45, // Stratum
      0x8B13F083, // Stretch
      0x39DA2754, // Sultan
      0xEE6024BC, // Sultan RS
      0x6C9962A9, // Super GT
      0xC703DB5F, // Taxi
      0x480DAF95, // Taxi 2
      0x72435A19, // Trashmaster
      0x8EF34547, // Turismo
      0x5B73F5B7, // Uranus
      0xCEC6B9B7, // Vigero
      0x973141FC, // Vigero 2
      0xDD3BD501, // Vincent
      0xE2504942, // Virgo
      0x779B4F2D, // Voodoo
      0x69F06B57, // Washington
      0x737DAEC2, // Willard
      0xBE6FF06A, // Yankee
      0x92E56A2C, // Bobber
      0x9229E4EB, // Faggio
      0x22DC8E7F, // Hellfury
      0x47B9138A, // NRG-900
      0xC9CEAF06, // PCJ-600
      0x2EF89E46, // Sanchez
      0xDE05FB87, // Zombie
  };
  if (!trainerSettingsLoaded) {
    invincible = ::GtaivTrainerLoadSetting(1, 0) != 0;
    weatherIndex = unsigned(std::clamp(::GtaivTrainerLoadSetting(2, 0), 0, 9));
    timePresetIndex = unsigned(std::clamp(::GtaivTrainerLoadSetting(3, 0), 0, 3));
    selectedWeaponIndex = unsigned(std::clamp(::GtaivTrainerLoadSetting(4, 0), 0, 6));
    selectedVehicleIndex = unsigned(std::clamp(::GtaivTrainerLoadSetting(5, 0), 0, int(sizeof(trainerVehicles) / sizeof(trainerVehicles[0])) - 1));
    savedOutfitValid = ::GtaivTrainerLoadSetting(99, 0) != 0;
    for (unsigned i = 0; i < 5; ++i) {
      savedOutfitDrawable[i] = uint32_t(std::max(0, ::GtaivTrainerLoadSetting(100 + int(i) * 2, 0)));
      savedOutfitTexture[i] = uint32_t(std::max(0, ::GtaivTrainerLoadSetting(101 + int(i) * 2, 0)));
    }
    for (unsigned i = 0; i < 11; ++i) {
      const int legacy = i < 2 ? ::GtaivTrainerLoadSetting(110 + int(i), -1) : -1;
      savedOutfitProps[i] = ::GtaivTrainerLoadSetting(130 + int(i), legacy);
    }
    neonRed = std::clamp(::GtaivTrainerLoadSetting(120, 0), 0, 255);
    neonGreen = std::clamp(::GtaivTrainerLoadSetting(121, 100), 0, 255);
    neonBlue = std::clamp(::GtaivTrainerLoadSetting(122, 255), 0, 255);
    trainerSettingsLoaded = true;
    applySavedInvincibility = true;
  }
  const int queuedCommand = ::GtaivTrainerTakeCommand();
  // Consume vehicle requests on this known-per-frame main-loop path. The
  // GET_FRAME_TIME hook is not guaranteed to run in every gameplay state;
  // leaving the vehicle queue to that hook caused requests to accumulate
  // until the 32-slot queue filled without ever reaching REQUEST_MODEL.
  int queuedVehicleCommand = 0;
  for (unsigned drained = 0; drained < 32; ++drained) {
    const int nextVehicleCommand = ::GtaivTrainerTakeVehicleCommand();
    if (!nextVehicleCommand) break;
    if (nextVehicleCommand >= 1000 && nextVehicleCommand < 1000 + (int)(sizeof(trainerVehicles) / sizeof(trainerVehicles[0])))
      queuedVehicleCommand = nextVehicleCommand;  // coalesce taps; spawn latest selection
    else
      WarnF("gtaiv: trainer: rejected vehicle queue command=%d\n", nextVehicleCommand);
  }
  const bool spawnSelectedVehicle = queuedVehicleCommand >= 1000;
  const int command = spawnSelectedVehicle ? 15 : queuedCommand;
  const unsigned requestedVehicleIndex = spawnSelectedVehicle
      ? unsigned(queuedVehicleCommand - 1000) : 0;
  if (spawnSelectedVehicle)
    WarnF("gtaiv: trainer: main-loop consumed vehicle command=%d index=%u\n",
          queuedVehicleCommand, requestedVehicleIndex);
  const bool refreshExtraMask = (++extraMaskRefreshTicks >= 10);
  if (refreshExtraMask) extraMaskRefreshTicks = 0;
  if (!command && !teleportPending && !applySavedInvincibility && !infiniteAmmo && !noReload &&
      !neonEnabled && !refreshExtraMask) return;

  const uint32_t eax = c.eax, ebx = c.ebx, ecx = c.ecx, edx = c.edx;
  const uint32_t esi = c.esi, edi = c.edi, ebp = c.ebp, esp = c.esp;
  c.esp -= kSize;
  const uint32_t base = uint32_t(c.esp) & ~0xFu;
  c.esp = base;

  const uint32_t playerIndex =
      Native(c, base, CONVERT_INT_TO_PLAYERINDEX, {Native(c, base, GET_PLAYER_ID, {})});
  Native(c, base, GET_PLAYER_CHAR, {playerIndex, base + kOut});
  const uint32_t playerChar = Rd32(base + kOut);

  if (refreshExtraMask) {
    int availableMask = 0;
    int activeMask = 0;
    int engineLevel = 0, brakeLevel = 0, suspensionLevel = 0, tractionLevel = 0;
    uint32_t currentModelHash = 0;
    if (playerChar) {
      Native(c, base, GET_CAR_CHAR_IS_USING, {playerChar, base + kOut});
      const uint32_t currentVehicle = Rd32(base + kOut);
      if (currentVehicle &&
          (Native(c, base, DOES_VEHICLE_EXIST, {currentVehicle}) & 0xFFu)) {
        Wr32(base + kOut, 0);
        Native(c, base, GET_CAR_MODEL, {currentVehicle, base + kOut});
        currentModelHash = Rd32(base + kOut);
        availableMask = int(recomp::gen::trainer::VehicleExtraMaskForModel(
            currentModelHash));
        for (unsigned extra = 1; extra <= 9; ++extra) {
          const uint16_t bit = uint16_t(1u) << (extra - 1);
          if ((availableMask & bit) &&
              TrainerVehicleExtraIsOn(c, base, currentVehicle, extra))
            activeMask |= bit;
        }
        for (const auto& slot : g_trainerHandlingSlots) {
          if (slot.handle != currentVehicle) continue;
          engineLevel = slot.engineLevel;
          brakeLevel = slot.brakeLevel;
          suspensionLevel = slot.suspensionLevel;
          tractionLevel = slot.tractionLevel;
          break;
        }
      }
    }
    gTrainerCurrentVehicleExtraMask.store(availableMask, std::memory_order_relaxed);
    gTrainerCurrentVehicleExtraActiveMask.store(activeMask, std::memory_order_relaxed);
    gTrainerCurrentVehicleEngineLevel.store(engineLevel, std::memory_order_relaxed);
    gTrainerCurrentVehicleBrakeLevel.store(brakeLevel, std::memory_order_relaxed);
    gTrainerCurrentVehicleSuspensionLevel.store(suspensionLevel, std::memory_order_relaxed);
    gTrainerCurrentVehicleTractionLevel.store(tractionLevel, std::memory_order_relaxed);
    gTrainerCurrentVehicleModelHash.store(currentModelHash, std::memory_order_relaxed);
  }

  if (!playerChar) neonState.Select(0, 0);
  if (playerChar) {
    DrawTrainerNeon(c, base, playerChar, neonRed, neonGreen, neonBlue, neonEnabled);
    if (applySavedInvincibility) {
      Native(c, base, SET_CHAR_INVINCIBLE, {playerChar, invincible ? 1u : 0u});
      applySavedInvincibility = false;
    }
    if (command == 1) {
      invincible = !invincible;
      Native(c, base, SET_CHAR_INVINCIBLE, {playerChar, invincible ? 1u : 0u});
      ::GtaivTrainerSaveSetting(1, invincible ? 1 : 0);
    } else if (command == 2) {
      Native(c, base, SET_CHAR_HEALTH, {playerChar, 1000u});
    } else if (command == 3) {
      Native(c, base, ADD_ARMOUR_TO_CHAR, {playerChar, 100u});
    } else if (command == 4) {
      Native(c, base, CLEAR_WANTED_LEVEL, {playerIndex});
    } else if (command == 5) {
      constexpr uint32_t weapons[] = {7, 10, 12, 13, 14, 15, 16};
      for (uint32_t weapon : weapons)
        Native(c, base, GIVE_WEAPON_TO_CHAR, {playerChar, weapon, 9999u, 1u});
    } else if (command == 6) {
      Native(c, base, GET_CAR_CHAR_IS_USING, {playerChar, base + kOut});
      const uint32_t vehicle = Rd32(base + kOut);
      if (vehicle) Native(c, base, FIX_CAR, {vehicle});
    } else if (command == 15) {
      constexpr unsigned vehicleCount = sizeof(trainerVehicles) / sizeof(trainerVehicles[0]);
      if (requestedVehicleIndex >= vehicleCount) {
        WarnF("gtaiv: trainer: rejected vehicle index %u (count %u)\n", requestedVehicleIndex, vehicleCount);
      } else {
        selectedVehicleIndex = requestedVehicleIndex;
        ::GtaivTrainerSaveSetting(5, int(selectedVehicleIndex));
        const uint32_t model = trainerVehicles[selectedVehicleIndex];
        ::GtaivTrainerQueueVehicleModel(model);
        WarnF("gtaiv: trainer: queued model=%08X for script-VM streaming (index=%u)\n",
              model, selectedVehicleIndex);
      }
    } else if (command == 8) {
      // GTA IV weather IDs: extra sunny, sunny, windy, cloudy, rain,
      // drizzle, fog, lightning, extra sunny 2, sunny windy 2.
      constexpr uint32_t weatherIds[] = {0, 1, 2, 3, 4, 5, 6, 7, 8, 9};
      Native(c, base, FORCE_WEATHER_NOW, {weatherIds[weatherIndex]});
      weatherIndex = (weatherIndex + 1) % (sizeof(weatherIds) / sizeof(weatherIds[0]));
      ::GtaivTrainerSaveSetting(2, int(weatherIndex));
    } else if (command == 9) {
      constexpr uint32_t hours[] = {6, 12, 18, 0};
      Native(c, base, FORCE_TIME_OF_DAY, {hours[timePresetIndex], 0});
      timePresetIndex = (timePresetIndex + 1) % (sizeof(hours) / sizeof(hours[0]));
      ::GtaivTrainerSaveSetting(3, int(timePresetIndex));
    } else if (command == 10) {
      selectedWeaponIndex = (selectedWeaponIndex + 1) %
                            (sizeof(trainerWeapons) / sizeof(trainerWeapons[0]));
      ::GtaivTrainerSaveSetting(4, int(selectedWeaponIndex));
      Native(c, base, SET_CURRENT_CHAR_WEAPON,
             {playerChar, trainerWeapons[selectedWeaponIndex], 1u});
    } else if (command == 11) {
      Native(c, base, ADD_AMMO_TO_CHAR,
             {playerChar, trainerWeapons[selectedWeaponIndex], 5000u});
    } else if (command == 12) {
      // SET_CHAR_MONEY changes a ped's carried cash, not the player's cash balance.
      // Read the actual player score, then apply only the delta to reach $1,000,000.
      Native(c, base, STORE_SCORE, {playerIndex, base + kOut});
      const uint32_t currentMoney = Rd32(base + kOut);
      const int64_t moneyDelta = int64_t(1000000) - int64_t(currentMoney);
      if (moneyDelta != 0 && moneyDelta >= INT32_MIN && moneyDelta <= INT32_MAX) {
        Native(c, base, ADD_SCORE, {playerIndex, uint32_t(int32_t(moneyDelta))});
      } else if (moneyDelta < INT32_MIN || moneyDelta > INT32_MAX) {
        WarnF("gtaiv: trainer: money adjustment out of range (current=%u)\n", currentMoney);
      }
      Native(c, base, STORE_SCORE, {playerIndex, base + kOut});
      WarnF("gtaiv: trainer: player cash %u -> %u (target 1000000)\n",
            currentMoney, Rd32(base + kOut));
    } else if (command == 20) {
      infiniteStamina = !infiniteStamina;
      Native(c, base, SET_PLAYER_NEVER_GETS_TIRED, {playerIndex, infiniteStamina ? 1u : 0u});
    } else if (command == 21) {
      policeIgnore = !policeIgnore;
      Native(c, base, SET_POLICE_IGNORE_PLAYER, {playerIndex, policeIgnore ? 1u : 0u});
      Native(c, base, SET_EVERYONE_IGNORE_PLAYER, {playerIndex, policeIgnore ? 1u : 0u});
    } else if (command == 22) {
      invisible = !invisible;
      Native(c, base, SET_CHAR_VISIBLE, {playerChar, invisible ? 0u : 1u});
      Native(c, base, SET_PLAYER_INVISIBLE_TO_AI, {invisible ? 1u : 0u});
    } else if (command == 23) {
      playerProofs = !playerProofs;
      Native(c, base, SET_CHAR_PROOFS,
             {playerChar, playerProofs ? 1u : 0u, playerProofs ? 1u : 0u,
              playerProofs ? 1u : 0u, playerProofs ? 1u : 0u, playerProofs ? 1u : 0u});
    } else if (command == 24) {
      if (!vehicleProofs) {
        if (Native(c, base, IS_CHAR_IN_ANY_CAR, {playerChar}) & 0xFFu) {
          Native(c, base, GET_CAR_CHAR_IS_USING, {playerChar, base + kOut});
          protectedVehicle = Rd32(base + kOut);
          if (protectedVehicle && (Native(c, base, DOES_VEHICLE_EXIST, {protectedVehicle}) & 0xFFu)) {
            vehicleProofs = true;
            Native(c, base, SET_CAR_PROOFS, {protectedVehicle, 1u, 1u, 1u, 1u, 1u});
            Native(c, base, SET_CAR_CAN_BE_DAMAGED, {protectedVehicle, 0u});
            Native(c, base, SET_CAR_CAN_BE_VISIBLY_DAMAGED, {protectedVehicle, 0u});
          } else {
            protectedVehicle = 0;
            WarnF("gtaiv: trainer: current vehicle unavailable for damage proofs\n");
          }
        } else {
          WarnF("gtaiv: trainer: enter a vehicle before enabling vehicle damage proofs\n");
        }
      } else {
        if (protectedVehicle && (Native(c, base, DOES_VEHICLE_EXIST, {protectedVehicle}) & 0xFFu)) {
          Native(c, base, SET_CAR_PROOFS, {protectedVehicle, 0u, 0u, 0u, 0u, 0u});
          Native(c, base, SET_CAR_CAN_BE_DAMAGED, {protectedVehicle, 1u});
          Native(c, base, SET_CAR_CAN_BE_VISIBLY_DAMAGED, {protectedVehicle, 1u});
        }
        protectedVehicle = 0;
        vehicleProofs = false;
      }
    } else if (command == 25) {
      if (!fastRun) {
        savedFastRunBlendRatio = Float(Native(c, base, GET_CHAR_MAX_MOVE_BLEND_RATIO, {playerChar}));
        Native(c, base, GET_CHAR_MOVE_ANIM_SPEED_MULTIPLIER, {playerChar, base + kOut});
        savedFastRunAnimMultiplier = Float(Rd32(base + kOut));
        // Older builds left the maximum blend ratio at 1.0, which prevents running.
        if (!std::isfinite(savedFastRunBlendRatio) || savedFastRunBlendRatio < 1.5f)
          savedFastRunBlendRatio = 3.0f;
        if (!std::isfinite(savedFastRunAnimMultiplier) || savedFastRunAnimMultiplier < 0.1f ||
            std::fabs(savedFastRunAnimMultiplier - 1.35f) < 0.02f)
          savedFastRunAnimMultiplier = 1.0f;
        fastRunPed = playerChar;
        fastRun = true;
        Native(c, base, SET_CHAR_MAX_MOVE_BLEND_RATIO, {playerChar, Bits(3.0f)});
        Native(c, base, SET_CHAR_MOVE_ANIM_SPEED_MULTIPLIER, {playerChar, Bits(1.0f)});
      } else {
        fastRun = false;
        const float restoreBlend = fastRunPed == playerChar ? savedFastRunBlendRatio : 3.0f;
        const float restoreAnim = fastRunPed == playerChar ? savedFastRunAnimMultiplier : 1.0f;
        Native(c, base, SET_CHAR_MAX_MOVE_BLEND_RATIO, {playerChar, Bits(restoreBlend)});
        Native(c, base, SET_CHAR_MOVE_ANIM_SPEED_MULTIPLIER, {playerChar, Bits(restoreAnim)});
        fastRunPed = 0;
      }
    } else if (command == 26) {
      lowGravity = !lowGravity;
      Native(c, base, SET_CHAR_GRAVITY, {playerChar, Bits(lowGravity ? 0.35f : 1.0f)});
    } else if (command == 27) {
      trafficOff = !trafficOff;
      Native(c, base, SET_RANDOM_CAR_DENSITY_MULTIPLIER, {Bits(trafficOff ? 0.0f : 1.0f)});
      Native(c, base, SET_PED_DENSITY_MULTIPLIER, {Bits(trafficOff ? 0.0f : 1.0f)});
    } else if (command == 28) {
      timeScaleMode = (timeScaleMode + 1) % 3;
      const float scale = timeScaleMode == 1 ? 0.5f : (timeScaleMode == 2 ? 1.5f : 1.0f);
      Native(c, base, SET_TIME_SCALE, {Bits(scale)});
    } else if (command == 29) {
      Native(c, base, GET_CHAR_COORDINATES,
             {playerChar, base + kOut, base + kOut + 4, base + kOut + 8});
      savedX = Float(Rd32(base + kOut));
      savedY = Float(Rd32(base + kOut + 4));
      savedZ = Float(Rd32(base + kOut + 8));
      savedPositionValid = std::isfinite(savedX) && std::isfinite(savedY) &&
                           std::isfinite(savedZ);
      WarnF("gtaiv: trainer: position save %s\n", savedPositionValid ? "ok" : "failed");
    } else if (command == 30) {
      if (savedPositionValid) {
        Native(c, base, SET_CHAR_COORDINATES,
               {playerChar, Bits(savedX), Bits(savedY), Bits(savedZ + 1.0f)});
        Native(c, base, SET_CAM_BEHIND_PED, {playerChar});
      }
    } else if (command == 31 || command == 32) {
      if (command == 32 && frozenNearbyChar) {
        if (Native(c, base, DOES_CHAR_EXIST, {frozenNearbyChar}) & 0xFFu)
          Native(c, base, FREEZE_CHAR_POSITION, {frozenNearbyChar, 0u});
        frozenNearbyChar = 0;
      } else {
        Native(c, base, GET_CHAR_COORDINATES,
               {playerChar, base + kOut, base + kOut + 4, base + kOut + 8});
        const float px = Float(Rd32(base + kOut));
        const float py = Float(Rd32(base + kOut + 4));
        const float pz = Float(Rd32(base + kOut + 8));
        const bool foundNearby = (Native(c, base, GET_CLOSEST_CHAR,
               {Bits(px), Bits(py), Bits(pz), Bits(12.0f), 1u, 0u, base + kOut + 12}) & 0xFFu) != 0;
        const uint32_t nearby = foundNearby ? Rd32(base + kOut + 12) : 0u;
        if (nearby && nearby != playerChar) {
          if (command == 31) Native(c, base, SET_CHAR_HEALTH, {nearby, 0u});
          else {
            Native(c, base, FREEZE_CHAR_POSITION, {nearby, 1u});
            frozenNearbyChar = nearby;
          }
        }
      }
    } else if (command == 33) {
      Native(c, base, GET_CAR_CHAR_IS_USING, {playerChar, base + kOut});
      const uint32_t vehicle = Rd32(base + kOut);
      if (vehicle) {
        Native(c, base, FIX_CAR, {vehicle});
        Native(c, base, SET_CAR_HEALTH, {vehicle, 1000u});
        Native(c, base, SET_CAR_CAN_BE_DAMAGED, {vehicle, 1u});
      }
    } else if (command == 34) {
      fastReload = !fastReload;
      Native(c, base, SET_PLAYER_FAST_RELOAD, {playerIndex, fastReload ? 1u : 0u});
    } else if (command == 35) {
      Native(c, base, GET_CHAR_VELOCITY,
             {playerChar, base + kOut, base + kOut + 4, base + kOut + 8});
      const float vx = Float(Rd32(base + kOut));
      const float vy = Float(Rd32(base + kOut + 4));
      Native(c, base, SET_CHAR_VELOCITY,
             {playerChar, Bits(vx), Bits(vy), Bits(8.5f)});
    } else if (command == 36) {
      wantedPreset = (wantedPreset + 1) % 6;
      if (wantedPreset == 0) Native(c, base, CLEAR_WANTED_LEVEL, {playerIndex});
      else {
        Native(c, base, ALTER_WANTED_LEVEL_NO_DROP, {playerIndex, wantedPreset});
        Native(c, base, APPLY_WANTED_LEVEL_CHANGE_NOW, {playerIndex});
      }
    } else if (command == 37) {
      infiniteAmmo = !infiniteAmmo;
      ammoRefillFrames = 0;
    } else if (command == 38) {
      noReload = !noReload;
      noReloadFrames = 0;
    } else if (command == 39) {
      constexpr uint32_t allWeapons[] = {7, 10, 12, 13, 14, 15, 16};
      for (uint32_t weapon : allWeapons)
        Native(c, base, SET_CHAR_AMMO, {playerChar, weapon, 99999u});
    } else if (command == 40) {
      Native(c, base, GET_CHAR_COORDINATES,
             {playerChar, base + kOut, base + kOut + 4, base + kOut + 8});
      const float px = Float(Rd32(base + kOut));
      const float py = Float(Rd32(base + kOut + 4));
      const float pz = Float(Rd32(base + kOut + 8));
      const uint32_t vehicle = Native(c, base, GET_CLOSEST_CAR,
             {Bits(px), Bits(py), Bits(pz), Bits(25.0f), 0u, 70u});
      if (vehicle && (Native(c, base, DOES_VEHICLE_EXIST, {vehicle}) & 0xFFu))
        Native(c, base, TASK_ENTER_CAR_AS_DRIVER, {playerChar, vehicle, 10000u});
    } else if (command == 41) {
      Native(c, base, GET_CAR_CHAR_IS_USING, {playerChar, base + kOut});
      const uint32_t vehicle = Rd32(base + kOut);
      if (vehicle && (Native(c, base, DOES_VEHICLE_EXIST, {vehicle}) & 0xFFu)) {
        Native(c, base, GET_CAR_SPEED, {vehicle, base + kOut + 4});
        const float currentSpeed = Float(Rd32(base + kOut + 4));
        if (std::isfinite(currentSpeed)) {
          const float targetSpeed = std::clamp(currentSpeed + 5.0f, 0.0f, 65.0f);
          Native(c, base, SET_CAR_FORWARD_SPEED, {vehicle, Bits(targetSpeed)});
          WarnF("gtaiv: trainer: vehicle boost %.1f -> %.1f m/s\n", currentSpeed, targetSpeed);
        }
      }
    } else if (command == 42) {
      hudHidden = !hudHidden;
      Native(c, base, DISPLAY_HUD, {hudHidden ? 0u : 1u});
      Native(c, base, DISPLAY_RADAR, {hudHidden ? 0u : 1u});
    } else if (command == 43) {
      Native(c, base, GET_CHAR_COORDINATES,
             {playerChar, base + kOut, base + kOut + 4, base + kOut + 8});
      const float px = Float(Rd32(base + kOut));
      const float py = Float(Rd32(base + kOut + 4));
      const float pz = Float(Rd32(base + kOut + 8));
      const uint32_t vehicle = Native(c, base, GET_CLOSEST_CAR,
             {Bits(px), Bits(py), Bits(pz), Bits(18.0f), 0u, 70u});
      if (vehicle && (Native(c, base, DOES_VEHICLE_EXIST, {vehicle}) & 0xFFu))
        Native(c, base, EXPLODE_CAR, {vehicle, 1u, 0u});
    } else if (command == 44) {
      Native(c, base, TASK_COMBAT_HATED_TARGETS_AROUND_CHAR,
             {playerChar, Bits(35.0f)});
    } else if (command == 82) {
      neonEnabled = !neonEnabled;
      neonState.Select(0, 0);
      WarnF("gtaiv: trainer: underbody neon %s rgb=%d,%d,%d\n",
            neonEnabled ? "enabled" : "disabled", neonRed, neonGreen, neonBlue);
    } else if (command == 83) {
      neonRed = std::clamp(::GtaivTrainerLoadSetting(120, neonRed), 0, 255);
      neonGreen = std::clamp(::GtaivTrainerLoadSetting(121, neonGreen), 0, 255);
      neonBlue = std::clamp(::GtaivTrainerLoadSetting(122, neonBlue), 0, 255);
      WarnF("gtaiv: trainer: underbody neon colour rgb=%d,%d,%d\n",
            neonRed, neonGreen, neonBlue);
    } else if (command == 97) {
      // The UI saved or deleted this model's profile. Reload it on the game
      // thread before the next neon draw; no UI-thread cache mutation.
      gNeonProfileChecked = false;
      gNeonProfileModel = 0;
      gNeonProfilePoints.clear();
      gNeonProfileBasePoints.clear();
      gNeonProfileProbes.clear();
      gNeonProfileCorrectedVehicle = 0;
      gNeonProfileVehicle = 0;
      neonState.Select(0, 0);
      WarnF("gtaiv: trainer: neon model profile cache invalidated\n");
    } else if (command >= 84 && command <= 92) {
      const unsigned extra = unsigned(command - 83);
      Native(c, base, GET_CAR_CHAR_IS_USING, {playerChar, base + kOut});
      const uint32_t vehicle = Rd32(base + kOut);
      if (!vehicle || !(Native(c, base, DOES_VEHICLE_EXIST, {vehicle}) & 0xFFu)) {
        WarnF("gtaiv: trainer: Extra %u requires being inside a vehicle\n", extra);
      } else {
        Wr32(base + kOut, 0);
        Native(c, base, GET_CAR_MODEL, {vehicle, base + kOut});
        const uint32_t modelHash = Rd32(base + kOut);
        const uint16_t availableMask =
            recomp::gen::trainer::VehicleExtraMaskForModel(modelHash);
        const uint16_t targetBit = uint16_t(1u) << (extra - 1);
        if (!(availableMask & targetBit)) {
          WarnF("gtaiv: trainer: model %08X has no audited Extra %u\n", modelHash, extra);
        } else if (TrainerVehicleExtraIsOn(c, base, vehicle, extra)) {
          // Remove descendants first so no child remains attached to a hidden parent.
          const uint16_t dependents =
              recomp::gen::trainer::VehicleExtraDependentMaskForModel(modelHash, extra);
          for (int depth = 8; depth >= 0; --depth) {
            for (unsigned candidate = 1; candidate <= 9; ++candidate) {
              const uint16_t bit = uint16_t(1u) << (candidate - 1);
              if (!(dependents & bit) ||
                  recomp::gen::trainer::VehicleExtraDependencyDepthForModel(modelHash, candidate) !=
                      unsigned(depth)) continue;
              if (TrainerVehicleExtraIsOn(c, base, vehicle, candidate)) {
                TrainerSetVehicleExtraEnabled(c, base, vehicle, candidate, false, 0);
                WarnF("gtaiv: trainer: dependent Extra %u disabled before parent %u\n",
                      candidate, extra);
              }
            }
          }
          TrainerSetVehicleExtraEnabled(c, base, vehicle, extra, false, 0);
          WarnF("gtaiv: trainer: model %08X Extra %u disabled\n", modelHash, extra);
        } else {
          const gaddr noRepair = natives::Find(c, TURN_ON_VEHICLE_EXTRA_NO_REPAIR);
          uint16_t initiallyOnMask = 0;
          for (unsigned candidate = 1; candidate <= 9; ++candidate) {
            const uint16_t bit = uint16_t(1u) << (candidate - 1);
            if ((availableMask & bit) &&
                TrainerVehicleExtraIsOn(c, base, vehicle, candidate))
              initiallyOnMask |= bit;
          }
          const uint16_t required =
              recomp::gen::trainer::VehicleExtraRequiredMaskForModel(modelHash, extra);
          bool enabled = true;
          // Activate the ancestor chain from the root outward.
          for (unsigned depth = 0; depth <= 8 && enabled; ++depth) {
            for (unsigned candidate = 1; candidate <= 9; ++candidate) {
              const uint16_t bit = uint16_t(1u) << (candidate - 1);
              if (!(required & bit) ||
                  recomp::gen::trainer::VehicleExtraDependencyDepthForModel(modelHash, candidate) != depth)
                continue;
              if (!TrainerSetVehicleExtraEnabled(c, base, vehicle, candidate, true, noRepair)) {
                enabled = false;
                WarnF("gtaiv: trainer: required parent Extra %u could not be enabled\n",
                      candidate);
                break;
              }
            }
          }
          if (enabled)
            enabled = TrainerSetVehicleExtraEnabled(c, base, vehicle, extra, true, noRepair);
          if (!enabled) {
            // Roll back only parts this command turned on; keep the user's earlier selection.
            for (int depth = 8; depth >= 0; --depth) {
              for (unsigned candidate = 1; candidate <= 9; ++candidate) {
                const uint16_t bit = uint16_t(1u) << (candidate - 1);
                if ((availableMask & bit) && !(initiallyOnMask & bit) &&
                    recomp::gen::trainer::VehicleExtraDependencyDepthForModel(modelHash, candidate) ==
                        unsigned(depth) &&
                    TrainerVehicleExtraIsOn(c, base, vehicle, candidate))
                  TrainerSetVehicleExtraEnabled(c, base, vehicle, candidate, false, 0);
              }
            }
            WarnF("gtaiv: trainer: model %08X Extra %u enable failed; previous state restored\n",
                  modelHash, extra);
          } else {
            WarnF("gtaiv: trainer: model %08X Extra %u enabled with required parents\n",
                  modelHash, extra);
          }
        }
      }
    } else if (command == 61) {
      Native(c, base, GET_CAR_CHAR_IS_USING, {playerChar, base + kOut});
      const uint32_t vehicle = Rd32(base + kOut);
      if (vehicle && (Native(c, base, DOES_VEHICLE_EXIST, {vehicle}) & 0xFFu)) {
        Native(c, base, GET_NUM_CAR_COLOURS, {vehicle, base + kOut + 4});
        const uint32_t colourCount = Rd32(base + kOut + 4);
        if (colourCount > 0 && colourCount <= 64) {
          paintCombination = (paintCombination + 1) % colourCount;
          Native(c, base, SET_CAR_COLOUR_COMBINATION, {vehicle, paintCombination});
          WarnF("gtaiv: trainer: vehicle paint combination %u/%u\n", paintCombination + 1, colourCount);
        } else {
          WarnF("gtaiv: trainer: vehicle has no valid colour combinations\n");
        }
      } else {
        WarnF("gtaiv: trainer: paint change requires current vehicle\n");
      }
    } else if (command == 62) {
      Native(c, base, GET_CAR_CHAR_IS_USING, {playerChar, base + kOut});
      const uint32_t vehicle = Rd32(base + kOut);
      if (vehicle && (Native(c, base, DOES_VEHICLE_EXIST, {vehicle}) & 0xFFu)) {
        Native(c, base, SET_CAR_HEALTH, {vehicle, 1000u});
        Native(c, base, SET_ENGINE_HEALTH, {vehicle, Bits(1000.0f)});
        Native(c, base, FIX_CAR, {vehicle});
        WarnF("gtaiv: trainer: engine and body restored\n");
      } else WarnF("gtaiv: trainer: engine restore requires current vehicle\n");
    } else if (command == 63 || command == 64) {
      Native(c, base, GET_CAR_CHAR_IS_USING, {playerChar, base + kOut});
      const uint32_t handle = Rd32(base + kOut);
      const uint32_t vehicle = TrainerVehiclePointer(handle);
      if (vehicle && (Native(c, base, DOES_VEHICLE_EXIST, {handle}) & 0xFFu)) {
        TrainerHandlingSlot* slot = TrainerGetHandlingSlot(handle, vehicle);
        if (slot) {
          slot->tractionLevel = command == 63 ? 3 : 0;
          slot->packageStage = 0;
          TrainerApplyHandlingUpgrades(c, base, handle, vehicle, *slot);
        }
      } else {
        WarnF("gtaiv: trainer: traction tuning requires current vehicle\n");
      }
    } else if (command == 65 || command == 66) {
      // The base-game carcols.dat defines 134 paint colours (IDs 0..133).
      // Read both live channels first so changing one never overwrites the other.
      constexpr uint32_t kVehicleColourCount = 134;
      Native(c, base, GET_CAR_CHAR_IS_USING, {playerChar, base + kOut});
      const uint32_t vehicle = Rd32(base + kOut);
      if (vehicle && (Native(c, base, DOES_VEHICLE_EXIST, {vehicle}) & 0xFFu)) {
        Native(c, base, GET_CAR_COLOURS, {vehicle, base + kOut, base + kOut + 4});
        uint32_t primary = Rd32(base + kOut);
        uint32_t secondary = Rd32(base + kOut + 4);
        if (primary >= kVehicleColourCount) primary = 0;
        if (secondary >= kVehicleColourCount) secondary = 0;
        if (command == 65)
          primary = (primary + 1) % kVehicleColourCount;
        else
          secondary = (secondary + 1) % kVehicleColourCount;
        Native(c, base, CHANGE_CAR_COLOUR, {vehicle, primary, secondary});
        WarnF("gtaiv: trainer: vehicle %s colour set primary=%u secondary=%u\n",
              command == 65 ? "primary" : "secondary", primary, secondary);
      } else {
        WarnF("gtaiv: trainer: paint channel change requires current vehicle\n");
      }
    } else if (command == 67 || command == 68) {
      // The third and fourth GTA IV paint channels are model-dependent.
      constexpr uint32_t kVehicleColourCount = 134;
      Native(c, base, GET_CAR_CHAR_IS_USING, {playerChar, base + kOut});
      const uint32_t vehicle = Rd32(base + kOut);
      if (vehicle && (Native(c, base, DOES_VEHICLE_EXIST, {vehicle}) & 0xFFu)) {
        Native(c, base, GET_EXTRA_CAR_COLOURS,
               {vehicle, base + kOut, base + kOut + 4});
        uint32_t third = Rd32(base + kOut);
        uint32_t fourth = Rd32(base + kOut + 4);
        if (third >= kVehicleColourCount) third = 0;
        if (fourth >= kVehicleColourCount) fourth = 0;
        if (command == 67)
          third = (third + 1) % kVehicleColourCount;
        else
          fourth = (fourth + 1) % kVehicleColourCount;
        Native(c, base, SET_EXTRA_CAR_COLOURS, {vehicle, third, fourth});
        WarnF("gtaiv: trainer: extra paint channels third=%u fourth=%u\n",
              third, fourth);
      } else {
        WarnF("gtaiv: trainer: extra paint requires current vehicle\n");
      }
    } else if (command == 69) {
      Native(c, base, GET_CAR_CHAR_IS_USING, {playerChar, base + kOut});
      const uint32_t vehicle = Rd32(base + kOut);
      if (vehicle && (Native(c, base, DOES_VEHICLE_EXIST, {vehicle}) & 0xFFu)) {
        Native(c, base, GET_NUM_CAR_LIVERIES, {vehicle, base + kOut + 4});
        const uint32_t count = Rd32(base + kOut + 4);
        if (count > 1 && count <= 4) {
          Native(c, base, GET_CAR_LIVERY, {vehicle, base + kOut + 4});
          uint32_t current = Rd32(base + kOut + 4);
          if (current >= count) current = 0;
          const uint32_t next = (current + 1) % count;
          Native(c, base, SET_CAR_LIVERY, {vehicle, next});
          WarnF("gtaiv: trainer: vehicle livery %u/%u\n", next + 1, count);
        } else {
          WarnF("gtaiv: trainer: this model has no alternate livery\n");
        }
      } else {
        WarnF("gtaiv: trainer: livery change requires current vehicle\n");
      }
    } else if (command == 70 || command == 71) {
      Native(c, base, GET_CAR_CHAR_IS_USING, {playerChar, base + kOut});
      const uint32_t handle = Rd32(base + kOut);
      const uint32_t vehicle = TrainerVehiclePointer(handle);
      if (vehicle && (Native(c, base, DOES_VEHICLE_EXIST, {handle}) & 0xFFu)) {
        TrainerHandlingSlot* slot = TrainerGetHandlingSlot(handle, vehicle);
        if (slot) {
          const uint32_t stage = command == 70 ? (uint32_t(slot->packageStage) + 1) % 4 : 0;
          TrainerApplyPerformanceStage(c, base, handle, vehicle, *slot, stage);
        }
      } else {
        WarnF("gtaiv: trainer: performance tuning requires current vehicle\n");
      }
    } else if (command >= 93 && command <= 96) {
      Native(c, base, GET_CAR_CHAR_IS_USING, {playerChar, base + kOut});
      const uint32_t handle = Rd32(base + kOut);
      const uint32_t vehicle = TrainerVehiclePointer(handle);
      if (vehicle && (Native(c, base, DOES_VEHICLE_EXIST, {handle}) & 0xFFu)) {
        TrainerHandlingSlot* slot = TrainerGetHandlingSlot(handle, vehicle);
        if (slot) {
          uint8_t* level = command == 93 ? &slot->engineLevel
              : command == 94 ? &slot->brakeLevel
              : command == 95 ? &slot->suspensionLevel : &slot->tractionLevel;
          *level = uint8_t((*level + 1) % 4);
          slot->packageStage = 0;
          const bool applied = TrainerApplyHandlingUpgrades(c, base, handle, vehicle, *slot);
          const char* part = command == 93 ? "engine" :
                             command == 94 ? "brakes" :
                             command == 95 ? "suspension" : "traction";
          WarnF("gtaiv: trainer: %s level=%u %s\n", part, unsigned(*level),
                applied ? "applied" : "failed");
        }
      } else {
        WarnF("gtaiv: trainer: independent tuning requires current vehicle\n");
      }
    } else if (command == 45) {
      chaosMode = !chaosMode;
      const float carDensity = chaosMode ? 1.5f : 1.0f;
      const float pedDensity = chaosMode ? 1.35f : 1.0f;
      Native(c, base, SET_CAR_DENSITY_MULTIPLIER, {Bits(carDensity)});
      Native(c, base, SET_RANDOM_CAR_DENSITY_MULTIPLIER, {Bits(carDensity)});
      Native(c, base, SET_PED_DENSITY_MULTIPLIER, {Bits(pedDensity)});
      Native(c, base, SET_SCENARIO_PED_DENSITY_MULTIPLIER, {Bits(pedDensity), Bits(pedDensity)});
      Native(c, base, SWITCH_MAD_DRIVERS, {chaosMode ? 1u : 0u});
      WarnF("gtaiv: trainer: chaos traffic %s (mad drivers, cars %.2f, peds %.2f)\n",
            chaosMode ? "enabled" : "disabled", carDensity, pedDensity);
    } else if (command >= 50 && command <= 54) {
      // Enumerate the live player's complete drawable range and every texture.
      // The stock player data contains upper-body drawable index 16.
      constexpr uint32_t clothingComponents[] = {1u, 2u, 5u, 6u, 7u};
      constexpr uint32_t kMaxDrawableVariations = 256;
      const uint32_t component = clothingComponents[unsigned(command - 50)];
      const uint32_t drawableCount =
          Native(c, base, GET_NUMBER_OF_CHAR_DRAWABLE_VARIATIONS, {playerChar, component});
      if (drawableCount > 0 && drawableCount <= kMaxDrawableVariations) {
        uint32_t currentDrawable =
            Native(c, base, GET_CHAR_DRAWABLE_VARIATION, {playerChar, component});
        if (currentDrawable >= drawableCount) currentDrawable %= drawableCount;
        uint32_t currentTexture =
            Native(c, base, GET_CHAR_TEXTURE_VARIATION, {playerChar, component});
        const uint32_t currentTextureCount =
            Native(c, base, GET_NUMBER_OF_CHAR_TEXTURE_VARIATIONS,
                   {playerChar, component, currentDrawable});
        if (currentTextureCount == 0) {
          WarnF("gtaiv: trainer: Niko component %u current drawable %u has no textures\n",
                component, currentDrawable);
        } else {
          if (currentTexture >= currentTextureCount) currentTexture = 0;
          uint32_t nextDrawable = currentDrawable;
          uint32_t nextTexture = currentTexture;
          bool foundNext = false;
          if (currentTexture + 1 < currentTextureCount) {
            nextTexture = currentTexture + 1;
            foundNext = true;
          } else {
            for (uint32_t step = 1; step < drawableCount; ++step) {
              const uint32_t candidate = (currentDrawable + step) % drawableCount;
              const uint32_t candidateTextures =
                  Native(c, base, GET_NUMBER_OF_CHAR_TEXTURE_VARIATIONS,
                         {playerChar, component, candidate});
              if (candidateTextures > 0) {
                nextDrawable = candidate;
                nextTexture = 0;
                foundNext = true;
                break;
              }
            }
            if (!foundNext && currentTextureCount > 1) {
              nextTexture = 0;
              foundNext = true;
            }
          }
          if (foundNext) {
            Native(c, base, SET_CHAR_COMPONENT_VARIATION,
                   {playerChar, component, nextDrawable, nextTexture});
            const uint32_t appliedDrawable =
                Native(c, base, GET_CHAR_DRAWABLE_VARIATION, {playerChar, component});
            const uint32_t appliedTexture =
                Native(c, base, GET_CHAR_TEXTURE_VARIATION, {playerChar, component});
            WarnF("gtaiv: trainer: Niko component %u -> drawable %u/%u texture %u/%u (applied %u/%u)\n",
                  component, nextDrawable + 1, drawableCount, nextTexture + 1,
                  Native(c, base, GET_NUMBER_OF_CHAR_TEXTURE_VARIATIONS,
                         {playerChar, component, nextDrawable}),
                  appliedDrawable, appliedTexture);
          } else {
            WarnF("gtaiv: trainer: Niko component %u has no additional drawable or texture (count %u)\n",
                  component, drawableCount);
          }
        }
      } else {
        WarnF("gtaiv: trainer: Niko component %u invalid drawable count %u\n",
              component, drawableCount);
      }
    } else if (command == 55 || command == 56 || (command >= 72 && command <= 80)) {
      // GTA IV prop anchors: head, eyes, ears, mouth, hands, wrists, hip and feet.
      // The game allows at most two accessories on a character at once.
      const uint32_t position = (command == 55) ? 0u :
          ((command == 56) ? 1u : uint32_t(command - 70));
      Native(c, base, GET_CHAR_PROP_INDEX, {playerChar, position, base + kOut});
      const int32_t currentProp = static_cast<int32_t>(Rd32(base + kOut));
      bool applied = false;
      uint32_t appliedProp = 0;
      for (uint32_t step = 1; step <= 8; ++step) {
        const uint32_t candidate = currentProp < 0
            ? step - 1u : (uint32_t(currentProp) + step) % 8u;
        if (currentProp >= 0 && candidate == uint32_t(currentProp)) continue;
        Native(c, base, SET_CHAR_PROP_INDEX, {playerChar, position, candidate});
        Native(c, base, GET_CHAR_PROP_INDEX, {playerChar, position, base + kOut});
        const int32_t observed = static_cast<int32_t>(Rd32(base + kOut));
        if (observed == static_cast<int32_t>(candidate)) {
          applied = true;
          appliedProp = candidate;
          break;
        }
      }
      if (applied) {
        WarnF("gtaiv: trainer: Niko prop anchor %u -> variation %u\n",
              position, appliedProp);
      } else {
        WarnF("gtaiv: trainer: Niko prop anchor %u has no further available variation; two-prop limit may be reached\n",
              position);
      }
    } else if (command == 57 || command == 58) {
      const uint32_t position = command == 57 ? 0u : 1u;
      Native(c, base, CLEAR_CHAR_PROP, {playerChar, position});
    } else if (command == 59) {
      constexpr uint32_t outfitComponents[] = {1u, 2u, 5u, 6u, 7u};
      for (unsigned i = 0; i < 5; ++i) {
        savedOutfitDrawable[i] = Native(c, base, GET_CHAR_DRAWABLE_VARIATION,
                                         {playerChar, outfitComponents[i]});
        savedOutfitTexture[i] = Native(c, base, GET_CHAR_TEXTURE_VARIATION,
                                       {playerChar, outfitComponents[i]});
      }
      for (unsigned i = 0; i < 11; ++i) {
        Native(c, base, GET_CHAR_PROP_INDEX, {playerChar, i, base + kOut + i * 4});
        savedOutfitProps[i] = static_cast<int32_t>(Rd32(base + kOut + i * 4));
      }
      savedOutfitValid = true;
      ::GtaivTrainerSaveSetting(99, 1);
      for (unsigned i = 0; i < 5; ++i) {
        ::GtaivTrainerSaveSetting(100 + int(i) * 2, int(savedOutfitDrawable[i]));
        ::GtaivTrainerSaveSetting(101 + int(i) * 2, int(savedOutfitTexture[i]));
      }
      for (unsigned i = 0; i < 11; ++i)
        ::GtaivTrainerSaveSetting(130 + int(i), savedOutfitProps[i]);
      WarnF("gtaiv: trainer: Niko outfit saved (all accessory anchors)\n");
    } else if (command == 60) {
      if (savedOutfitValid) {
        constexpr uint32_t outfitComponents[] = {1u, 2u, 5u, 6u, 7u};
        for (unsigned i = 0; i < 5; ++i)
          Native(c, base, SET_CHAR_COMPONENT_VARIATION,
                 {playerChar, outfitComponents[i], savedOutfitDrawable[i], savedOutfitTexture[i]});
        for (unsigned i = 0; i < 11; ++i) {
          if (savedOutfitProps[i] >= 0)
            Native(c, base, SET_CHAR_PROP_INDEX,
                   {playerChar, i, static_cast<uint32_t>(savedOutfitProps[i])});
          else
            Native(c, base, CLEAR_CHAR_PROP, {playerChar, i});
        }
        WarnF("gtaiv: trainer: saved Niko outfit restored\n");
      } else {
        WarnF("gtaiv: trainer: no saved Niko outfit\n");
      }
    } else if (command == 13 && !teleportPending) {
      // GTA IV's waypoint is BLIP_WAYPOINT (8). Read it once, then stream
      // the destination and probe ground height across subsequent game frames.
      const uint32_t marker = Native(c, base, GET_FIRST_BLIP_INFO_ID, {8u});
      if (marker) {
        Native(c, base, GET_BLIP_COORDS, {marker, base + kOut});
        teleportX = Float(Rd32(base + kOut));
        teleportY = Float(Rd32(base + kOut + 4));
        const float markerZ = Float(Rd32(base + kOut + 8));
        if (std::isfinite(teleportX) && std::isfinite(teleportY) &&
            std::isfinite(markerZ) && std::fabs(teleportX) < 10000.0f &&
            std::fabs(teleportY) < 10000.0f) {
          teleportProbeZ = 800.0f;
          teleportProbeFrames = 0;
          teleportPending = true;
          Native(c, base, LOAD_SCENE,
                 {Bits(teleportX), Bits(teleportY), Bits(teleportProbeZ)});
          Native(c, base, REQUEST_COLLISION_AT_POSN,
                 {Bits(teleportX), Bits(teleportY), Bits(teleportProbeZ)});
          WarnF("gtaiv: trainer: waypoint %.1f,%.1f; streaming destination\n",
                teleportX, teleportY);
        } else {
          WarnF("gtaiv: trainer: waypoint returned invalid coordinates\n");
        }
      } else {
        WarnF("gtaiv: trainer: no map waypoint found (set a waypoint first)\n");
      }
    }

    // Ground probing is deliberately spread over frames so LOAD_SCENE can
    // stream the destination before GET_GROUND_Z_FOR_3D_COORD is queried.
    if (teleportPending && playerChar) {
      Native(c, base, LOAD_SCENE,
             {Bits(teleportX), Bits(teleportY), Bits(teleportProbeZ)});
      Native(c, base, REQUEST_COLLISION_AT_POSN,
             {Bits(teleportX), Bits(teleportY), Bits(teleportProbeZ)});
      const uint32_t foundGround = Native(c, base, GET_GROUND_Z_FOR_3D_COORD,
          {Bits(teleportX), Bits(teleportY), Bits(teleportProbeZ), base + kOut});
      const float groundZ = Float(Rd32(base + kOut));
      if ((foundGround & 0xFFu) && std::isfinite(groundZ) &&
          groundZ > -500.0f && groundZ < 2000.0f) {
        const float targetZ = groundZ + 2.0f;
        if (Native(c, base, IS_CHAR_IN_ANY_CAR, {playerChar}) & 0xFFu) {
          Native(c, base, GET_CAR_CHAR_IS_USING, {playerChar, base + kOut});
          const uint32_t vehicle = Rd32(base + kOut);
          if (vehicle) {
            Native(c, base, SET_CAR_COORDINATES,
                   {vehicle, Bits(teleportX), Bits(teleportY), Bits(targetZ)});
          } else {
            Native(c, base, SET_CHAR_COORDINATES,
                   {playerChar, Bits(teleportX), Bits(teleportY), Bits(targetZ)});
          }
        } else {
          Native(c, base, SET_CHAR_COORDINATES,
                 {playerChar, Bits(teleportX), Bits(teleportY), Bits(targetZ)});
        }
        Native(c, base, SET_CAM_BEHIND_PED, {playerChar});
        WarnF("gtaiv: trainer: waypoint teleport completed at %.1f,%.1f,%.1f\n",
              teleportX, teleportY, targetZ);
        teleportPending = false;
        teleportProbeFrames = 0;
      } else {
        ++teleportProbeFrames;
        // Keep requesting collision at a stable point above the destination;
        // do not descend to z=0 before the world has streamed.
        if (teleportProbeFrames >= 180) {
          WarnF("gtaiv: trainer: ground not found after streaming waypoint; teleport cancelled\n");
          teleportPending = false;
          teleportProbeFrames = 0;
        }
      }
    }
  }

  if (playerChar && infiniteAmmo && ++ammoRefillFrames >= 30) {
    ammoRefillFrames = 0;
    const bool hasWeapon = (Native(c, base, GET_CURRENT_CHAR_WEAPON,
                                   {playerChar, base + kOut}) & 0xFFu) != 0;
    const uint32_t currentWeapon = hasWeapon ? Rd32(base + kOut) : 0u;
    if (currentWeapon) {
      Native(c, base, SET_CHAR_AMMO, {playerChar, currentWeapon, 9999u});
      Native(c, base, GET_MAX_AMMO_IN_CLIP,
             {playerChar, currentWeapon, base + kOut + 4});
      const uint32_t clipCapacity = Rd32(base + kOut + 4);
      if (clipCapacity)
        Native(c, base, SET_AMMO_IN_CLIP, {playerChar, currentWeapon, clipCapacity});
    }
  }

  if (playerChar && noReload && ++noReloadFrames >= 2) {
    noReloadFrames = 0;
    const bool hasWeapon = (Native(c, base, GET_CURRENT_CHAR_WEAPON,
                                   {playerChar, base + kOut}) & 0xFFu) != 0;
    const uint32_t currentWeapon = hasWeapon ? Rd32(base + kOut) : 0u;
    if (currentWeapon) {
      Native(c, base, GET_MAX_AMMO_IN_CLIP, {playerChar, currentWeapon, base + kOut + 4});
      const uint32_t clipCapacity = Rd32(base + kOut + 4);
      if (clipCapacity) Native(c, base, SET_AMMO_IN_CLIP, {playerChar, currentWeapon, clipCapacity});
    }
  }

  // Model streaming is polled once per game frame; never stall the render loop.
  c.eax = eax; c.ebx = ebx; c.ecx = ecx; c.edx = edx;
  c.esi = esi; c.edi = edi; c.ebp = ebp; c.esp = esp;
}

struct Scene {
  bool log = false;
  float x = 0, y = 0, z = 0, heading = 0;
  int hour = -1, weather = -1;
};

const Scene& Config() {
  static const Scene s = [] {
    Scene s;
    const char* e = std::getenv("GTAIV_BENCH");
    if (!e || !*e) return s;
    if (!std::strcmp(e, "log")) {
      s.log = true;
      return s;
    }
    std::sscanf(e, "%f,%f,%f,%f,%d,%d", &s.x, &s.y, &s.z, &s.heading, &s.hour, &s.weather);
    return s;
  }();
  return s;
}

// The play log (GTAIV_PLAY_LOG, on unless 0).
bool PlayLog() {
  static const bool on = [] {
    const char* e = std::getenv("GTAIV_PLAY_LOG");
    return !(e && *e == '0');
  }();
  return on;
}

// Whether 5 s have passed since the last play log line.
bool PlayLogDue() {
  using Clock = std::chrono::steady_clock;
  static Clock::time_point last{};
  const Clock::time_point now = Clock::now();
  if (now - last < std::chrono::seconds(5)) return false;
  last = now;
  return true;
}

}  // namespace

void GtaivPadIconsFrame();  // pad_icons.cpp
void GtaivPadFeedbackFrame(Ctx& c);  // pad_feedback.cpp
void GtaivAchievementVehicleFrame(Ctx& c);  // vehicles_misc.cpp
void GtaivBloomSettingsFrame(Ctx& c);  // bloom_menu.cpp

// The main loop's wait for the render thread (thiscall, no arguments).
void f_008A1860(Ctx& c) {
  MainLoopWaitRender(c);
#if defined(TARGET_OS_IOS) && TARGET_OS_IOS && !TARGET_OS_TV
  // Do not call trainer Script Natives until the player ped exists. During
  // startup the main loop can run before the world/player is initialized.
  // CallGuest uses the guest register context, so preserve it around the probe.
  const uint32_t trainer_eax = c.eax, trainer_ebx = c.ebx;
  const uint32_t trainer_ecx = c.ecx, trainer_edx = c.edx;
  const uint32_t trainer_esi = c.esi, trainer_edi = c.edi;
  const uint32_t trainer_ebp = c.ebp, trainer_esp = c.esp;
  const bool trainer_player_ready = CallGuest(c, kFindPlayerPed, {}) != 0;
  c.eax = trainer_eax; c.ebx = trainer_ebx;
  c.ecx = trainer_ecx; c.edx = trainer_edx;
  c.esi = trainer_esi; c.edi = trainer_edi;
  c.ebp = trainer_ebp; c.esp = trainer_esp;
  if (trainer_player_ready) TrainerFrame(c);
  else neonState.Select(0, 0);
#endif
  GtaivBloomSettingsFrame(c);
  GtaivPadIconsFrame();
  GtaivPadFeedbackFrame(c);
  GtaivAchievementVehicleFrame(c);
#if defined(TARGET_OS_IOS) && TARGET_OS_IOS && !TARGET_OS_TV
  // Check CMenuManager each frame (same flag as options.cpp). Only poll
  // vehicle state at the old rate, or immediately on a menu transition.
  static uint32_t touch_frames = 0;
  static bool last_menu = false, paused = false;
  const bool menu_active = trainer_player_ready && Rd8(0x010FC63F);
  if (++touch_frames % 10 == 0 || last_menu != menu_active || paused != menu_active) {
    last_menu = menu_active;
    const uint32_t eax = c.eax, ebx = c.ebx, esi = c.esi, edi = c.edi, ebp = c.ebp;
    const uint32_t ecx = c.ecx, edx = c.edx, esp = c.esp;
    const bool in_game = trainer_player_ready;
    bool in_vehicle = false, menu = false;
    if (in_game) {
      c.esp -= kSize;
      const uint32_t base = uint32_t(c.esp) & ~0xFu;
      c.esp = base;
      const uint32_t player =
          Native(c, base, CONVERT_INT_TO_PLAYERINDEX, {Native(c, base, GET_PLAYER_ID, {})});
      Native(c, base, GET_PLAYER_CHAR, {player, base + kOut});
      in_vehicle = (Native(c, base, IS_CHAR_IN_ANY_CAR, {Rd32(base + kOut)}) & 0xFF) != 0;
      menu = (Native(c, base, IS_PAUSE_MENU_ACTIVE, {}) & 0xFF) != 0;
    }
    paused = in_game && menu;
    c.ecx = ecx;
    c.edx = edx;
    c.eax = eax;
    c.ebx = ebx;
    c.esi = esi;
    c.edi = edi;
    c.ebp = ebp;
    c.esp = esp;
    ::GtaivTouchContext(in_game, in_vehicle, menu);
    ::GtaivTrainerOverlayContext(in_game, in_vehicle, menu);
  }
  if (::GtaivPauseSync(paused)) {
    // GET_MOUSE_POSITION returns normalized screen coordinates. Sample on
    // the guest thread, never from UIKit. Render dimensions follow mode changes.
    const uint32_t eax=c.eax, ebx=c.ebx, ecx=c.ecx, edx=c.edx;
    const uint32_t esi=c.esi, edi=c.edi, ebp=c.ebp, esp=c.esp;
    const uint32_t base=(uint32_t(c.esp)-kSize)&~0xFu;
    c.esp=base;
    Wr32(base+kOut, Bits(-1.f));
    Wr32(base+kOut+4, Bits(-1.f));
    Native(c,base,0x0ECB2DEE,{base+kOut,base+kOut+4});
    float x=Float(Rd32(base+kOut)), y=Float(Rd32(base+kOut+4));
    c.eax=eax; c.ebx=ebx; c.ecx=ecx; c.edx=edx;
    c.esi=esi; c.edi=edi; c.ebp=ebp; c.esp=esp;
    ::GtaivPauseSample(x,y,int(Rd32(0x010A7518)),int(Rd32(0x010A751C)));
  }
#endif
  const Scene& s = Config();
  if (!s.log && s.x == 0 && s.y == 0 && !PlayLog()) return;

  // Frames since the player first existed: the scene is set up once the
  // world has settled after loading.
  static uint32_t frames = 0;
  static bool placed = false;
  const uint32_t eax = c.eax, ebx = c.ebx, esi = c.esi, edi = c.edi, ebp = c.ebp;
  const uint32_t esp = c.esp;
  const bool bench = s.log || s.x != 0 || s.y != 0;
  if (!CallGuest(c, kFindPlayerPed, {})) {
    frames = 0;
  } else if (++frames >= 120 && (bench || PlayLogDue())) {
    c.esp -= kSize;
    const uint32_t base = uint32_t(c.esp) & ~0xFu;
    c.esp = base;
    const uint32_t player =
        Native(c, base, CONVERT_INT_TO_PLAYERINDEX, {Native(c, base, GET_PLAYER_ID, {})});
    Native(c, base, GET_PLAYER_CHAR, {player, base + kOut});
    const uint32_t ped = Rd32(base + kOut);
    if (PlayLog() && (!bench || PlayLogDue())) {
      Native(c, base, GET_CHAR_COORDINATES, {ped, base + kOut, base + kOut + 4, base + kOut + 8});
      Native(c, base, GET_CHAR_HEADING, {ped, base + kOut + 12});
      const bool car = (Native(c, base, IS_CHAR_IN_ANY_CAR, {ped}) & 0xFF) != 0;
      const float x = Float(Rd32(base + kOut)), y = Float(Rd32(base + kOut + 4)), z = Float(Rd32(base + kOut + 8)),
                  h = Float(Rd32(base + kOut + 12));
      Native(c, base, GET_TIME_OF_DAY, {base + kOut, base + kOut + 4});
      const uint32_t hour = Rd32(base + kOut), minute = Rd32(base + kOut + 4);
      Native(c, base, GET_INTERIOR_FROM_CHAR, {ped, base + kOut});
      WarnF("gtaiv: play: at %.1f,%.1f,%.1f heading %.0f, %s, %02u:%02u, interior %u\n", x, y, z, h,
            car ? "in a car" : "on foot", hour, minute, Rd32(base + kOut));
    }
    if (!bench) {
    } else if (!s.log && !placed) {
      placed = true;
      if (s.hour >= 0) Native(c, base, FORCE_TIME_OF_DAY, {uint32_t(s.hour), 0});
      if (s.weather >= 0) Native(c, base, FORCE_WEATHER_NOW, {uint32_t(s.weather)});
      Native(c, base, LOAD_SCENE, {Bits(s.x), Bits(s.y), Bits(s.z)});
      Native(c, base, SET_CHAR_COORDINATES, {ped, Bits(s.x), Bits(s.y), Bits(s.z)});
      Native(c, base, SET_CHAR_HEADING, {ped, Bits(s.heading)});
      Native(c, base, SET_CAM_BEHIND_PED, {ped});
      WarnF("gtaiv: bench: player placed at %.2f,%.2f,%.2f heading %.1f\n", s.x, s.y, s.z,
            s.heading);
    } else if (frames % 240 == 0) {
      Native(c, base, GET_CHAR_COORDINATES, {ped, base + kOut, base + kOut + 4, base + kOut + 8});
      Native(c, base, GET_CHAR_HEADING, {ped, base + kOut + 12});
      WarnF("gtaiv: bench: player at %.2f,%.2f,%.2f heading %.1f\n", Float(Rd32(base + kOut)),
            Float(Rd32(base + kOut + 4)), Float(Rd32(base + kOut + 8)),
            Float(Rd32(base + kOut + 12)));
    }
  }
  c.eax = eax;
  c.ebx = ebx;
  c.esi = esi;
  c.edi = edi;
  c.ebp = ebp;
  c.esp = esp;
}

}  // namespace recomp::gen
