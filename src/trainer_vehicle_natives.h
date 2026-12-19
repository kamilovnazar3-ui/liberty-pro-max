// Non-blocking vehicle model streaming and spawning on the GTA IV script thread.
// This mirrors the working MacPort trainer's model-load -> create -> settle flow,
// but uses this port's guest script-native dispatcher rather than copying its
// incompatible engine-specific binary code.
#pragma once

#include <cstdint>
#include <cstring>

#include "script_natives.h"

namespace recomp::gen::trainer {

namespace vehicle_ids {
constexpr uint32_t kRequestModel = 0x502B5185;
constexpr uint32_t kHasModelLoaded = 0x4E61480A;
constexpr uint32_t kMarkModelAsNoLongerNeeded = 0x00FA0E33;
constexpr uint32_t kGetOffsetFromCharInWorldCoords = 0x737F24F9;
constexpr uint32_t kGetCharHeading = 0x057A3AC7;
constexpr uint32_t kCreateCar = 0x2F1D6843;
constexpr uint32_t kSetCarHeading = 0x75E40528;
constexpr uint32_t kSetCarOnGroundProperly = 0x0E717E98;
constexpr uint32_t kSetCarAsMissionCar = 0x210A33B2;
}  // namespace vehicle_ids

inline uint32_t TrainerFloatBits(float value) {
  uint32_t bits = 0;
  std::memcpy(&bits, &value, sizeof(bits));
  return bits;
}

class VehicleSpawner {
 public:
  bool Pending() const { return pending_; }
  uint32_t LastVehicle() const { return last_vehicle_; }

  bool Start(uint32_t model_hash, uint32_t frame) {
    if (pending_ || !model_hash) return false;
    model_hash_ = model_hash;
    started_frame_ = frame;
    model_requested_ = false;
    pending_ = true;
    return true;
  }

  // Called at most once per game frame, with the current player ped handle.
  // The model request is asynchronous: no script-thread wait loop can freeze
  // the game while streaming is in progress.
  void Tick(Ctx& context, uint32_t scratch, uint32_t ped, uint32_t frame) {
    if (!pending_ || !scratch) return;
    constexpr uint32_t kModelLoadTimeoutFrames = 900;
    if (frame - started_frame_ > kModelLoadTimeoutFrames) {
      ReleaseModel(context, scratch);
      pending_ = false;
      return;
    }
    if (!ped) return;
    if (!Resolve(context)) {
      pending_ = false;
      return;
    }

    // REQUEST_MODEL starts streaming; issue it once per spawn, then poll
    // HAS_MODEL_LOADED on later game frames instead of re-requesting it.
    if (!model_requested_) {
      natives::Call(context, scratch, request_model_, {model_hash_});
      model_requested_ = true;
    }
    if (!natives::Call(context, scratch, has_model_loaded_, {model_hash_})) return;

    const uint32_t out = scratch + natives::kOut;
    const uint32_t x_out = out;
    const uint32_t y_out = out + 4;
    const uint32_t z_out = out + 8;
    const uint32_t heading_out = out + 12;
    const uint32_t vehicle_out = out + 16;
    Wr32(x_out, 0);
    Wr32(y_out, 0);
    Wr32(z_out, 0);
    Wr32(heading_out, 0);
    Wr32(vehicle_out, 0);

    // Spawn ten metres in front of Niko and slightly above the road, then
    // let the game's own ground-placement routine settle the vehicle.
    natives::Call(context, scratch, get_offset_,
                  {ped, TrainerFloatBits(0.0f), TrainerFloatBits(10.0f),
                   TrainerFloatBits(2.0f), x_out, y_out, z_out});
    natives::Call(context, scratch, get_heading_, {ped, heading_out});

    natives::Call(context, scratch, create_car_,
                  {model_hash_, Rd32(x_out), Rd32(y_out), Rd32(z_out), vehicle_out, 0u});
    const uint32_t vehicle = Rd32(vehicle_out);
    if (vehicle && vehicle != 0xFFFFFFFFu) {
      natives::Call(context, scratch, set_car_mission_, {vehicle});
      natives::Call(context, scratch, set_car_heading_, {vehicle, Rd32(heading_out)});
      natives::Call(context, scratch, set_car_ground_, {vehicle});
      last_vehicle_ = vehicle;
    }
    ReleaseModel(context, scratch);
    pending_ = false;
  }

 private:
  bool Resolve(Ctx& context) {
    if (resolved_) return request_model_ && has_model_loaded_ && mark_model_ &&
                            get_offset_ && get_heading_ && create_car_ &&
                            set_car_heading_ && set_car_ground_ && set_car_mission_;
    resolved_ = true;
    request_model_ = natives::Find(context, vehicle_ids::kRequestModel);
    has_model_loaded_ = natives::Find(context, vehicle_ids::kHasModelLoaded);
    mark_model_ = natives::Find(context, vehicle_ids::kMarkModelAsNoLongerNeeded);
    get_offset_ = natives::Find(context, vehicle_ids::kGetOffsetFromCharInWorldCoords);
    get_heading_ = natives::Find(context, vehicle_ids::kGetCharHeading);
    create_car_ = natives::Find(context, vehicle_ids::kCreateCar);
    set_car_heading_ = natives::Find(context, vehicle_ids::kSetCarHeading);
    set_car_ground_ = natives::Find(context, vehicle_ids::kSetCarOnGroundProperly);
    set_car_mission_ = natives::Find(context, vehicle_ids::kSetCarAsMissionCar);
    return request_model_ && has_model_loaded_ && mark_model_ && get_offset_ &&
           get_heading_ && create_car_ && set_car_heading_ && set_car_ground_ &&
           set_car_mission_;
  }

  void ReleaseModel(Ctx& context, uint32_t scratch) {
    if (model_requested_ && mark_model_ && model_hash_)
      natives::Call(context, scratch, mark_model_, {model_hash_});
    model_requested_ = false;
  }

  bool pending_ = false;
  bool model_requested_ = false;
  bool resolved_ = false;
  uint32_t model_hash_ = 0;
  uint32_t started_frame_ = 0;
  uint32_t last_vehicle_ = 0;
  gaddr request_model_ = 0;
  gaddr has_model_loaded_ = 0;
  gaddr mark_model_ = 0;
  gaddr get_offset_ = 0;
  gaddr get_heading_ = 0;
  gaddr create_car_ = 0;
  gaddr set_car_heading_ = 0;
  gaddr set_car_ground_ = 0;
  gaddr set_car_mission_ = 0;
};

}  // namespace recomp::gen::trainer
