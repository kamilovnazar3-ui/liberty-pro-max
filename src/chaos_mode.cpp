#include "chaos_mode.h"

#include <algorithm>
#include <limits>
#include <utility>

namespace gtaiv::chaos {

Scheduler::Scheduler(uint32_t seed) : rng_(seed) {}

bool Scheduler::Configure(std::vector<Effect> effects) {
  for (size_t i = 0; i < effects.size(); ++i) {
    const Effect& e = effects[i];
    if (!e.id || !e.duration_ms || !e.weight) return false;
    for (size_t j = 0; j < i; ++j)
      if (effects[j].id == e.id) return false;
  }
  effects_ = std::move(effects);
  available_at_.assign(effects_.size(), 0);
  active_.reset();
  return true;
}

void Scheduler::SetInterval(uint32_t min_ms, uint32_t max_ms) {
  if (!min_ms) min_ms = 1;
  if (!max_ms) max_ms = 1;
  if (max_ms < min_ms) std::swap(min_ms, max_ms);
  min_interval_ms_ = min_ms;
  max_interval_ms_ = max_ms;
}

uint64_t Scheduler::NextInterval() {
  std::uniform_int_distribution<uint32_t> dist(min_interval_ms_, max_interval_ms_);
  return dist(rng_);
}

void Scheduler::Enable(uint64_t now_ms) {
  if (enabled_) return;
  enabled_ = true;
  active_.reset();
  next_pick_ms_ = now_ms + NextInterval();
}

void Scheduler::Disable() {
  enabled_ = false;
  active_.reset();
  active_until_ms_ = 0;
  next_pick_ms_ = 0;
}

std::optional<uint32_t> Scheduler::Choose(uint64_t now_ms) {
  uint64_t total = 0;
  for (size_t i = 0; i < effects_.size(); ++i)
    if (available_at_[i] <= now_ms) total += effects_[i].weight;
  if (!total) return std::nullopt;

  std::uniform_int_distribution<uint64_t> dist(1, total);
  uint64_t pick = dist(rng_);
  for (size_t i = 0; i < effects_.size(); ++i) {
    if (available_at_[i] > now_ms) continue;
    if (pick <= effects_[i].weight) {
      available_at_[i] = now_ms + effects_[i].cooldown_ms;
      active_until_ms_ = now_ms + effects_[i].duration_ms;
      return effects_[i].id;
    }
    pick -= effects_[i].weight;
  }
  return std::nullopt;
}

std::optional<Event> Scheduler::Tick(uint64_t now_ms) {
  if (!enabled_) return std::nullopt;
  if (active_) {
    if (now_ms < active_until_ms_) return std::nullopt;
    const uint32_t ended = *active_;
    active_.reset();
    next_pick_ms_ = now_ms + NextInterval();
    return Event{EventType::Ended, ended};
  }
  if (now_ms < next_pick_ms_) return std::nullopt;
  if (auto id = Choose(now_ms)) {
    active_ = *id;
    return Event{EventType::Started, *id};
  }
  // All effects are cooling down. Retry without busy looping.
  next_pick_ms_ = now_ms + std::min<uint32_t>(1000, min_interval_ms_);
  return std::nullopt;
}

bool Runtime::Configure(std::vector<Handler> handlers) {
  std::vector<Effect> effects;
  effects.reserve(handlers.size());
  for (const Handler& handler : handlers) {
    if (!handler.start || !handler.stop) return false;
    effects.push_back(handler.effect);
  }
  if (!scheduler_.Configure(std::move(effects))) return false;
  handlers_ = std::move(handlers);
  return true;
}

void Runtime::Enable(uint64_t now_ms) {
  scheduler_.Enable(now_ms);
}

void Runtime::Disable() {
  if (const auto active = scheduler_.active_effect()) {
    for (const Handler& handler : handlers_) {
      if (handler.effect.id == *active) {
        handler.stop();
        break;
      }
    }
  }
  scheduler_.Disable();
}

void Runtime::Tick(uint64_t now_ms) {
  const auto event = scheduler_.Tick(now_ms);
  if (!event) return;
  for (const Handler& handler : handlers_) {
    if (handler.effect.id != event->effect_id) continue;
    if (event->type == EventType::Started) handler.start();
    else handler.stop();
    return;
  }
}

}  // namespace gtaiv::chaos
