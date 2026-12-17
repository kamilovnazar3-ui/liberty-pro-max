#include "chaos_mode.h"

#include <cassert>
#include <vector>

using namespace gtaiv::chaos;

int main() {
  Scheduler s(1234);
  assert(s.Configure({{1, 100, 500, 1}, {2, 200, 500, 3}}));
  s.SetInterval(10, 10);
  s.Enable(0);
  assert(!s.Tick(9));
  auto start = s.Tick(10);
  assert(start && start->type == EventType::Started);
  const uint32_t id = start->effect_id;
  assert(s.active_effect() == id);
  const uint64_t duration = id == 1 ? 100 : 200;
  assert(!s.Tick(10 + duration - 1));
  auto end = s.Tick(10 + duration);
  assert(end && end->type == EventType::Ended && end->effect_id == id);
  assert(!s.active_effect());

  s.Disable();
  assert(!s.enabled());
  assert(!s.Tick(10000));
  assert(!s.Configure({{1, 0, 0, 1}}));
  assert(!s.Configure({{1, 10, 0, 1}, {1, 20, 0, 1}}));

  Scheduler a(77), b(77);
  assert(a.Configure({{1, 10, 0, 1}, {2, 10, 0, 1}}));
  assert(b.Configure({{1, 10, 0, 1}, {2, 10, 0, 1}}));
  a.SetInterval(1, 1); b.SetInterval(1, 1);
  a.Enable(0); b.Enable(0);
  auto ea = a.Tick(1), eb = b.Tick(1);
  assert(ea && eb && ea->effect_id == eb->effect_id);
}
