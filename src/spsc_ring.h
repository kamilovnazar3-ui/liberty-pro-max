#pragma once

#include <atomic>
#include <cstddef>

namespace recomp {

// Single-producer/single-consumer bounded FIFO. Capacity must be a power of
// two; one slot remains empty to distinguish full from empty.
template <typename T, std::size_t Capacity>
class SpscRing {
  static_assert(Capacity >= 2 && (Capacity & (Capacity - 1)) == 0,
                "SPSC ring capacity must be a power of two");

 public:
  bool TryPush(const T& value) {
    const std::size_t head = head_.load(std::memory_order_relaxed);
    const std::size_t next = (head + 1) & (Capacity - 1);
    if (next == tail_.load(std::memory_order_acquire)) return false;
    values_[head] = value;
    head_.store(next, std::memory_order_release);
    return true;
  }

  bool TryPop(T& value) {
    const std::size_t tail = tail_.load(std::memory_order_relaxed);
    if (tail == head_.load(std::memory_order_acquire)) return false;
    value = values_[tail];
    tail_.store((tail + 1) & (Capacity - 1), std::memory_order_release);
    return true;
  }

 private:
  T values_[Capacity]{};
  alignas(64) std::atomic<std::size_t> head_{0};
  alignas(64) std::atomic<std::size_t> tail_{0};
};

}  // namespace recomp
