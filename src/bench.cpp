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
#include <chrono>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <initializer_list>

#include "runtime/lifted.h"
#include "runtime/log.h"
#include "runtime/runtime.h"
#include "script_natives.h"

#if defined(__APPLE__)
#include <TargetConditionals.h>
#endif
#if defined(TARGET_OS_IOS) && TARGET_OS_IOS && !TARGET_OS_TV
void GtaivTouchContext(bool in_game, bool in_vehicle, bool menu);  // PC touch overlay
void GtaivTrainerOverlayContext(bool in_game, bool in_vehicle, bool menu);  // trainer overlay
extern "C" int GtaivTrainerTakeCommand();  // touch_ios.mm
extern "C" int GtaivTrainerTakeVehicleCommand();  // touch_ios.mm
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
// iOS invincibility toggle: command 1 calls SET_CHAR_INVINCIBLE on the game thread.
// Commands are queued by the UIKit overlay and executed here on GTA IV's
// main thread, where the script-native context and guest stack are valid.
void TrainerFrame(Ctx& c) {
  static bool invincible = false;
  static bool sultanModelPending = false;
  static unsigned sultanLoadFrames = 0;
  static bool teleportPending = false;
  static float teleportX = 0.0f, teleportY = 0.0f;
  static float teleportProbeZ = 800.0f;
  static unsigned teleportProbeFrames = 0;
  static uint32_t pendingVehicleModel = 0x39DA2754;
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
  static int32_t savedOutfitProps[2] = {-1, -1};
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
    for (unsigned i = 0; i < 2; ++i)
      savedOutfitProps[i] = ::GtaivTrainerLoadSetting(110 + int(i), -1);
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
      WarnF("gtaiv: trainer: rejected vehicle queue command=%d\\n", nextVehicleCommand);
  }
  const bool spawnSelectedVehicle = queuedVehicleCommand >= 1000;
  const int command = spawnSelectedVehicle ? 15 : queuedCommand;
  const unsigned requestedVehicleIndex = spawnSelectedVehicle
      ? unsigned(queuedVehicleCommand - 1000) : 0;
  if (spawnSelectedVehicle)
    WarnF("gtaiv: trainer: main-loop consumed vehicle command=%d index=%u\\n",
          queuedVehicleCommand, requestedVehicleIndex);
  if (!command && !sultanModelPending && !teleportPending && !applySavedInvincibility && !infiniteAmmo && !noReload) return;
  bool requestedModelThisFrame = false;

  const uint32_t eax = c.eax, ebx = c.ebx, ecx = c.ecx, edx = c.edx;
  const uint32_t esi = c.esi, edi = c.edi, ebp = c.ebp, esp = c.esp;
  c.esp -= kSize;
  const uint32_t base = uint32_t(c.esp) & ~0xFu;
  c.esp = base;

  const uint32_t playerIndex =
      Native(c, base, CONVERT_INT_TO_PLAYERINDEX, {Native(c, base, GET_PLAYER_ID, {})});
  Native(c, base, GET_PLAYER_CHAR, {playerIndex, base + kOut});
  const uint32_t playerChar = Rd32(base + kOut);

  if (playerChar) {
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
    } else if (command == 15 && !sultanModelPending) {
      constexpr unsigned vehicleCount = sizeof(trainerVehicles) / sizeof(trainerVehicles[0]);
      if (requestedVehicleIndex >= vehicleCount) {
        WarnF("gtaiv: trainer: rejected vehicle index %u (count %u)\n", requestedVehicleIndex, vehicleCount);
      } else {
        selectedVehicleIndex = requestedVehicleIndex;
        ::GtaivTrainerSaveSetting(5, int(selectedVehicleIndex));
        pendingVehicleModel = trainerVehicles[selectedVehicleIndex];
        const bool inImage = (Native(c, base, IS_MODEL_IN_CDIMAGE, {pendingVehicleModel}) & 0xFFu) != 0;
        const bool isCar = (Native(c, base, IS_THIS_MODEL_A_CAR, {pendingVehicleModel}) & 0xFFu) != 0;
        const bool isBike = (Native(c, base, IS_THIS_MODEL_A_BIKE, {pendingVehicleModel}) & 0xFFu) != 0;
        if (!inImage || (!isCar && !isBike)) {
          WarnF("gtaiv: trainer: rejected vehicle model %08X (inImage=%u car=%u bike=%u)\n",
                pendingVehicleModel, inImage ? 1u : 0u, isCar ? 1u : 0u, isBike ? 1u : 0u);
        } else {
          WarnF("gtaiv: trainer: validated vehicle %u model %08X; requesting model on the same game frame\n",
                selectedVehicleIndex, pendingVehicleModel);
          // Keep the request in the same live game-thread context as model validation.
          // The previous one-frame deferred path crashed inside the game's streaming handler.
          Native(c, base, REQUEST_MODEL, {pendingVehicleModel});
          sultanModelPending = true;
          sultanLoadFrames = 0;
          requestedModelThisFrame = true;
        }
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
      const uint32_t vehicle = Rd32(base + kOut);
      if (vehicle && (Native(c, base, DOES_VEHICLE_EXIST, {vehicle}) & 0xFFu)) {
        const float traction = command == 63 ? 1.25f : 1.0f;
        Native(c, base, SET_CAR_TRACTION, {vehicle, Bits(traction)});
        WarnF("gtaiv: trainer: vehicle traction set %.2f\n", traction);
      } else WarnF("gtaiv: trainer: traction tuning requires current vehicle\n");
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
      // GTA IV clothing components: upper body, lower body, feet, jacket, hair.
      // Query the live Niko model rather than assuming every drawable exists.
      constexpr uint32_t clothingComponents[] = {1u, 2u, 5u, 6u, 7u};
      const uint32_t component = clothingComponents[unsigned(command - 50)];
      const uint32_t drawableCount =
          Native(c, base, GET_NUMBER_OF_CHAR_DRAWABLE_VARIATIONS, {playerChar, component});
      if (drawableCount > 0 && drawableCount <= 16) {
        const uint32_t currentDrawable =
            Native(c, base, GET_CHAR_DRAWABLE_VARIATION, {playerChar, component});
        uint32_t nextDrawable = currentDrawable;
        uint32_t textureCount = 0;
        // Probe every documented drawable index, skipping the current one so
        // a single-variation jacket is not reported as a successful change.
        for (uint32_t candidate = 0; candidate < 16; ++candidate) {
          if (candidate == currentDrawable) continue;
          const uint32_t candidateTextures =
              Native(c, base, GET_NUMBER_OF_CHAR_TEXTURE_VARIATIONS,
                     {playerChar, component, candidate});
          if (candidateTextures) {
            nextDrawable = candidate;
            textureCount = candidateTextures;
            break;
          }
        }
        if (textureCount) {
          uint32_t texture =
              Native(c, base, GET_CHAR_TEXTURE_VARIATION, {playerChar, component});
          if (texture >= textureCount) texture = 0;
          Native(c, base, SET_CHAR_COMPONENT_VARIATION,
                 {playerChar, component, nextDrawable, texture});
          WarnF("gtaiv: trainer: Niko component %u changed %u -> %u (drawable count %u, texture %u/%u)\n",
                component, currentDrawable, nextDrawable, drawableCount, texture, textureCount);
        } else {
          WarnF("gtaiv: trainer: Niko component %u has no alternate drawable (count %u, current %u)\n",
                component, drawableCount, currentDrawable);
        }
      } else {
        WarnF("gtaiv: trainer: Niko component %u has no drawable variations (count %u)\n",
              component, drawableCount);
      }
    } else if (command == 55 || command == 56) {
      // GTA IV supports at most two props. Position 0 is headwear; 1 is glasses.
      const uint32_t position = command == 55 ? 0u : 1u;
      Native(c, base, GET_CHAR_PROP_INDEX, {playerChar, position, base + kOut});
      int32_t currentProp = static_cast<int32_t>(Rd32(base + kOut));
      const uint32_t nextProp = currentProp < 0 || currentProp >= 7
          ? 0u : static_cast<uint32_t>(currentProp + 1);
      Native(c, base, SET_CHAR_PROP_INDEX, {playerChar, position, nextProp});
      WarnF("gtaiv: trainer: Niko prop position %u -> %u\n", position, nextProp);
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
      for (unsigned i = 0; i < 2; ++i) {
        Native(c, base, GET_CHAR_PROP_INDEX, {playerChar, i, base + kOut + i * 4});
        savedOutfitProps[i] = static_cast<int32_t>(Rd32(base + kOut + i * 4));
      }
      savedOutfitValid = true;
      ::GtaivTrainerSaveSetting(99, 1);
      for (unsigned i = 0; i < 5; ++i) {
        ::GtaivTrainerSaveSetting(100 + int(i) * 2, int(savedOutfitDrawable[i]));
        ::GtaivTrainerSaveSetting(101 + int(i) * 2, int(savedOutfitTexture[i]));
      }
      for (unsigned i = 0; i < 2; ++i)
        ::GtaivTrainerSaveSetting(110 + int(i), savedOutfitProps[i]);
      WarnF("gtaiv: trainer: Niko outfit saved\n");
    } else if (command == 60) {
      if (savedOutfitValid) {
        constexpr uint32_t outfitComponents[] = {1u, 2u, 5u, 6u, 7u};
        for (unsigned i = 0; i < 5; ++i)
          Native(c, base, SET_CHAR_COMPONENT_VARIATION,
                 {playerChar, outfitComponents[i], savedOutfitDrawable[i], savedOutfitTexture[i]});
        for (unsigned i = 0; i < 2; ++i) {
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
  if (sultanModelPending && playerChar && !requestedModelThisFrame)
    if (Native(c, base, HAS_MODEL_LOADED, {pendingVehicleModel}) & 0xFF) {
      WarnF("gtaiv: trainer: model %08X loaded; reading player coordinates\n", pendingVehicleModel);
      Native(c, base, GET_CHAR_COORDINATES,
             {playerChar, base + kOut, base + kOut + 4, base + kOut + 8});
      const float px = Float(Rd32(base + kOut));
      const float py = Float(Rd32(base + kOut + 4));
      const float pz = Float(Rd32(base + kOut + 8));
      if (!std::isfinite(px) || !std::isfinite(py) || !std::isfinite(pz) ||
          std::fabs(px) > 10000.0f || std::fabs(py) > 10000.0f || std::fabs(pz) > 10000.0f) {
        WarnF("gtaiv: trainer: invalid player coordinates; cancelling vehicle spawn\n");
        Native(c, base, MARK_MODEL_AS_NO_LONGER_NEEDED, {pendingVehicleModel});
        sultanModelPending = false;
        sultanLoadFrames = 0;
      } else {
        WarnF("gtaiv: trainer: creating vehicle %08X at %.1f,%.1f,%.1f\n",
              pendingVehicleModel, px, py, pz);
        Native(c, base, CREATE_CAR,
               {pendingVehicleModel, Bits(px), Bits(py), Bits(pz + 0.75f), base + kOut, 0u});
        const uint32_t vehicle = Rd32(base + kOut);
        WarnF("gtaiv: trainer: CREATE_CAR returned handle %08X\n", vehicle);
        if (!vehicle) {
          WarnF("gtaiv: trainer: CREATE_CAR did not return a vehicle handle\n");
        } else {
          WarnF("gtaiv: trainer: vehicle created; player remains on foot\n");
        }
        Native(c, base, MARK_MODEL_AS_NO_LONGER_NEEDED, {pendingVehicleModel});
        sultanModelPending = false;
        sultanLoadFrames = 0;
      }
    } else if (++sultanLoadFrames > 600) {
      // Cancel the pending request after ~10 seconds at 60 fps.
      Native(c, base, MARK_MODEL_AS_NO_LONGER_NEEDED, {pendingVehicleModel});
      sultanModelPending = false;
      sultanLoadFrames = 0;
      WarnF("gtaiv: trainer: vehicle model streaming timed out (%08X)\n", pendingVehicleModel);
    }

  c.eax = eax; c.ebx = ebx; c.ecx = ecx; c.edx = edx;
  c.esi = esi; c.edi = edi; c.ebp = ebp; c.esp = esp;
}
#endif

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
#endif
  GtaivBloomSettingsFrame(c);
  GtaivPadIconsFrame();
  GtaivPadFeedbackFrame(c);
  GtaivAchievementVehicleFrame(c);
#if defined(TARGET_OS_IOS) && TARGET_OS_IOS && !TARGET_OS_TV
  // The touch controls' layout, a few times a second.
  static uint32_t touch_frames = 0;
  if (++touch_frames % 10 == 0) {
    const uint32_t eax = c.eax, ebx = c.ebx, esi = c.esi, edi = c.edi, ebp = c.ebp;
    const uint32_t esp = c.esp;
    const bool in_game = CallGuest(c, kFindPlayerPed, {}) != 0;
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
    c.eax = eax;
    c.ebx = ebx;
    c.esi = esi;
    c.edi = edi;
    c.ebp = ebp;
    c.esp = esp;
    ::GtaivTouchContext(in_game, in_vehicle, menu);
    ::GtaivTrainerOverlayContext(in_game, in_vehicle, menu);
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
