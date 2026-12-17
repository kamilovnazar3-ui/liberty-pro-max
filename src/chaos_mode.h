// Native Chaos Mode scheduler. Game effects are registered separately once their
// native/script bindings are mapped; this layer owns timing, cooldowns and
// weighted selection and is deliberately independent of Windows ASI loading.
#pragma once

#include <cstdint>
#include <functional>
#include <optional>
#include <random>
#include <vector>

namespace gtaiv::chaos {

struct Effect {
  uint32_t id = 0;
  uint32_t duration_ms = 0;
  uint32_t cooldown_ms = 0;
  uint32_t weight = 1;
};

enum class EventType { Started, Ended };

struct Event {
  EventType type;
  uint32_t effect_id;
};

class Scheduler {
 public:
  explicit Scheduler(uint32_t seed = 0xD1AC405u);

  bool Configure(std::vector<Effect> effects);
  void SetInterval(uint32_t min_ms, uint32_t max_ms);
  void Enable(uint64_t now_ms);
  void Disable();
  bool enabled() const { return enabled_; }
  std::optional<uint32_t> active_effect() const { return active_; }

  // At most one transition is emitted per call. Call again on the next
  // game tick to process a newly due transition.
  std::optional<Event> Tick(uint64_t now_ms);

 private:
  uint64_t NextInterval();
  std::optional<uint32_t> Choose(uint64_t now_ms);

  std::vector<Effect> effects_;
  std::vector<uint64_t> available_at_;
  std::mt19937 rng_;
  uint32_t min_interval_ms_ = 30000;
  uint32_t max_interval_ms_ = 60000;
  uint64_t next_pick_ms_ = 0;
  uint64_t active_until_ms_ = 0;
  std::optional<uint32_t> active_;
  bool enabled_ = false;
};

}  // namespace gtaiv::chaos
using EffectCallback = std::function<void()>;

struct Handler {
  Effect effect;
  EffectCallback start;
  EffectCallback stop;
};

class Runtime {
 public:
  bool Configure(std::vector<Handler> handlers);
  void Enable(uint64_t now_ms);
  void Disable();
  void Tick(uint64_t now_ms);
  bool enabled() const { return scheduler_.enabled(); }
  std::optional<uint32_t> active_effect() const { return scheduler_.active_effect(); }
  void SetInterval(uint32_t min_ms, uint32_t max_ms) { scheduler_.SetInterval(min_ms, max_ms); }

 private:
  Scheduler scheduler_;
  std::vector<Handler> handlers_;
};


