#pragma once
#include <stdint.h>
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

// Primary growth has no dependency on Godot or on a mesh representation.
// The renderer supplies trigonometry, normalization and the branch sink.
struct Branching {
  float height, start, end, density, break_chance, phyllotaxis, angle,
      angle_variation, flatness, randomness, attraction, length, variation,
      influence, dominance, curve;
  enum Shape { Other, Conical, Spherical, Hemispherical, InverseConical,
               TaperedCylindrical, Spreading, Flame };
  static constexpr float pi = 3.14159265359f, tau = 2*pi, rad = pi/180;
  static float mix(float a, float b, float t) { return a + t * (b - a); }
  static float bound(float v, float lo = 0, float hi = 1) {
    return v < lo ? lo : v > hi ? hi : v;
  }
  template<class Sin>
  static float crown(Shape shape, float t, Sin sine) {
    if (shape == Conical)
      return 1 - .8f * t;
    if (shape == Spherical)
      return .2f + .8f * sine(pi * t);
    if (shape == Hemispherical)
      return .2f + .8f * sine(.5f * pi * t);
    if (shape == InverseConical)
      return .2f + .8f * t;
    if (shape == TaperedCylindrical)
      return 1 - .5f * t;
    if (shape == Spreading)
      return .62f + .38f * sine(pi * (.12f + .88f * t));
    if (shape == Flame)
      return t < .7f ? .3f + t : 1 - .8f * (t - .7f) / .3f;
    return 1;
  }

  template<class Sin, class Cos, class Normalize, class Emit>
  void sprout(Random &rng, uint32_t seed, Shape shape, bool undergrowth,
              int limit, Sin sine, Cos cosine, Normalize normalize, Emit emit) const {
    auto range = [&](float a, float b) { return mix(a, b, rng.unit()); };
    float base = height * start, zone = height * end - base,
          step = 1 / (density + .001f), angle_sum = 0;
    Random crown_rng(seed, 0x43524f57u);
    float opening = crown_rng.unit() * tau,
          breadth = mix(-.13f, .09f, crown_rng.unit()),
          lobes = crown_rng.unit() * tau, tiers = mix(4, 7, crown_rng.unit());
    float strength = bound(variation * 6.f) *
                     (undergrowth ? 1.f : bound(2 - length));
    for (int i = 0; i < int(zone / step) && i < limit; ++i) {
      float y = base + step * i + range(0, step * .5f);
      if (y > base + zone)
        break;
      if (break_chance > 0 &&
          rng.unit() < break_chance)
        continue;
      angle_sum += phyllotaxis + range(-10, 10);
      float t = y / height, ratio = (y - base) / zone, azimuth = angle_sum * rad;
      float slope =
          bound((angle +
                angle_variation * (ratio - .5f) * 30) /
               90);

      float x = cosine(azimuth)*slope, ydir = 1 - slope, z = sine(azimuth)*slope;
      if (flatness > 0) {
        ydir *= 1 - flatness;
        normalize(x, ydir, z);
      }
      float nx = range(-1,1), ny = range(-1,1), nz = range(-1,1);
      normalize(nx, ny, nz);
      x += nx * randomness;
      ydir += ny * randomness;
      ydir += attraction;
      z += nz * randomness;
      normalize(x, ydir, z);
      float relief = shape == Conical
                         ? .18f * cosine(ratio * tiers * tau + lobes)
                         : .12f * cosine(3 * azimuth + lobes + 2 * ratio);
      float reach =
          1 + strength *
                  bound(breadth + .17f * cosine(azimuth - opening) + relief,
                             -.38f, .24f) *
                  (1 - .5f * ratio);
      float extent = height * length *
                     mix(1, crown(shape, ratio, sine), influence) *
                     (1 - dominance * ratio * .5f) *
                     range(1 - variation, 1) * reach;
      ydir += sine(curve * ratio * 30 * rad);
      normalize(x, ydir, z);
      emit(t, ratio, x, ydir, z, extent);
    }
  }
};
} // namespace flora
