#include "spsc_ring.h"

#include <atomic>
#include <cstdio>
#include <thread>

int main() {
  recomp::SpscRing<int, 4> queue;
  int value = -1;
  if (queue.TryPop(value)) return 1;
  if (!queue.TryPush(10) || !queue.TryPush(20) || !queue.TryPush(30)) return 2;
  if (queue.TryPush(40)) return 3;  // one slot is reserved to distinguish full.
  if (!queue.TryPop(value) || value != 10) return 4;
  if (!queue.TryPush(40)) return 5;  // wrap around the backing array.
  constexpr int expected[] = {20, 30, 40};
  for (int item : expected) {
    if (!queue.TryPop(value) || value != item) {
      std::fprintf(stderr, "FIFO mismatch: expected %d, got %d\n", item, value);
      return 6;
    }
  }
  if (queue.TryPop(value)) return 7;

  // Exercise many complete fill/drain cycles so head/tail wrap repeatedly.
  for (int cycle = 0; cycle < 10000; ++cycle) {
    for (int item = 0; item < 3; ++item) {
      if (!queue.TryPush(cycle * 3 + item)) return 8;
    }
    for (int item = 0; item < 3; ++item) {
      if (!queue.TryPop(value) || value != cycle * 3 + item) return 9;
    }
  }
  if (queue.TryPop(value)) return 10;

  // Exercise the actual single-producer/single-consumer contract concurrently.
  recomp::SpscRing<int, 1024> concurrent_queue;
  constexpr int item_count = 250000;
  std::atomic<bool> producer_failed{false};
  std::thread producer([&] {
    for (int item = 1; item <= item_count; ++item) {
      while (!concurrent_queue.TryPush(item)) {
        if (producer_failed.load(std::memory_order_relaxed)) return;
      }
    }
  });
  for (int expected_item = 1; expected_item <= item_count; ++expected_item) {
    while (!concurrent_queue.TryPop(value)) {
      if (producer_failed.load(std::memory_order_relaxed)) {
        producer.join();
        return 11;
      }
    }
    if (value != expected_item) {
      producer_failed.store(true, std::memory_order_relaxed);
      producer.join();
      std::fprintf(stderr, "Concurrent FIFO mismatch: expected %d, got %d\\n",
                   expected_item, value);
      return 12;
    }
  }
  producer.join();
  if (concurrent_queue.TryPop(value)) return 13;
  return 0;
}
