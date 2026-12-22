#pragma once
#include <cstdint>
namespace flora {
// Keep the independent streams of bevy_flora so station IDs and saved variants
// stay stable.
struct Random {
  uint64_t state;
  Random(uint32_t seed, uint32_t stream) {
    uint64_t z =
        (seed | ((uint64_t(stream) + 1) << 32)) + 0x9E3779B97F4A7C15ULL;
    z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9ULL;
    z = (z ^ (z >> 27)) * 0x94D049BB133111EBULL;
    state = z ^ (z >> 31);
    if (!state)
      state = 1;
  }
  uint64_t next() {
    state ^= state << 13;
    state ^= state >> 7;
    return state ^= state << 17;
  }
  float unit() { return float(next() >> 40) / 16777216.f; }
};
} // namespace flora
