// Safe, game-thread-only access to the first player trainer natives.
// The caller must invoke these methods from a guest/game thread with a
// writable 0xC0-byte scratch region in guest memory. Do not call from UIKit,
// SDL input callbacks, or a detached host thread.
#pragma once

#include <cstdint>

#include "script_natives.h"

namespace recomp::gen::trainer {

namespace ids {
constexpr uint32_t kGetPlayerId = 0x62E319C6;
constexpr uint32_t kConvertIntToPlayerIndex = 0x5996315E;
constexpr uint32_t kGetPlayerChar = 0x511454A9;
constexpr uint32_t kGetCharHealth = 0x4B6C2256;
constexpr uint32_t kSetCharHealth = 0x575E2880;
constexpr uint32_t kSetCharInvincible = 0x2A58578B;
constexpr uint32_t kSetCharProofs = 0x76F25B4B;
}  // namespace ids

class Player {
 public:
  // scratch is a guest virtual address, not a host pointer. It must refer
  // to at least natives::kSize writable bytes and must not overlap the
  // active guest stack frame.
  Player(Ctx& context, uint32_t scratch) : context_(context), scratch_(scratch) {}

  bool GetPed(uint32_t player_index, uint32_t* ped) {
    if (!ped || !scratch_) return false;
    // Mirror the game's own script path: GET_PLAYER_ID followed by
    // CONVERT_INT_TO_PLAYERINDEX before GET_PLAYER_CHAR.
    const gaddr get_id = natives::Find(context_, ids::kGetPlayerId);
    const gaddr to_index = natives::Find(context_, ids::kConvertIntToPlayerIndex);
    const gaddr get_char = natives::Find(context_, ids::kGetPlayerChar);
    if (!get_id || !to_index || !get_char) return false;

    const uint32_t player_id = natives::Call(context_, scratch_, get_id, {});
    const uint32_t index = natives::Call(context_, scratch_, to_index, {player_id});
    const uint32_t out = scratch_ + natives::kOut;
    Wr32(out, 0);
    natives::Call(context_, scratch_, get_char, {index == 0xFFFFFFFFu ? player_index : index, out});
    *ped = Rd32(out);
    return *ped != 0;
  }

  bool GetHealth(uint32_t ped, int32_t* health) {
    if (!ped || !health || !scratch_) return false;
    const gaddr handler = natives::Find(context_, ids::kGetCharHealth);
    if (!handler) return false;
    const uint32_t out = scratch_ + natives::kOut;
    Wr32(out, 0);
    natives::Call(context_, scratch_, handler, {ped, out});
    *health = static_cast<int32_t>(Rd32(out));
    return true;
  }

  bool SetHealth(uint32_t ped, int32_t health) {
    if (!ped || !scratch_) return false;
    return Invoke(ids::kSetCharHealth,
                  {ped, static_cast<uint32_t>(health)});
  }

  bool SetInvincible(uint32_t ped, bool enabled) {
    if (!ped || !scratch_) return false;
    return Invoke(ids::kSetCharInvincible, {ped, enabled ? 1u : 0u});
  }

  bool SetProofs(uint32_t ped, bool bullets, bool fire, bool explosions,
                 bool collisions, bool melee) {
    if (!ped || !scratch_) return false;
    return Invoke(ids::kSetCharProofs,
                  {ped, bullets ? 1u : 0u, fire ? 1u : 0u,
                   explosions ? 1u : 0u, collisions ? 1u : 0u,
                   melee ? 1u : 0u});
  }

  bool Restore(uint32_t player_index = 0, int32_t health = 250) {
    uint32_t ped = 0;
    return GetPed(player_index, &ped) && SetHealth(ped, health);
  }

  bool SetPlayerInvincible(bool enabled, uint32_t player_index = 0) {
    uint32_t ped = 0;
    if (!GetPed(player_index, &ped)) return false;
    // SET_CHAR_PROOFS covers damage types which are not consistently
    // blocked by SET_CHAR_INVINCIBLE alone in GTA IV.
    return SetInvincible(ped, enabled) &&
           SetProofs(ped, enabled, enabled, enabled, enabled, enabled);
  }

 private:
  bool Invoke(uint32_t hash, std::initializer_list<uint32_t> args) {
    const gaddr handler = natives::Find(context_, hash);
    if (!handler) return false;
    natives::Call(context_, scratch_, handler, args);
    return true;
  }

  Ctx& context_;
  uint32_t scratch_;
};

}  // namespace recomp::gen::trainer
