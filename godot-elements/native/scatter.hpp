#pragma once
#include "environment.hpp"
namespace elements::rocks {
inline uint64_t mix(uint64_t v) {
  v = (v ^ (v >> 30)) * 0xBF58476D1CE4E5B9ULL;
  v = (v ^ (v >> 27)) * 0x94D049BB133111EBULL;
  return v ^ (v >> 31);
}
inline uint64_t hash(uint64_t seed, uint64_t salt, int x, int z) {
  return mix(seed ^ salt * 0x9E3779B97F4A7C15ULL ^ x * 0xD6E8FEB86659FD93ULL ^
             z * 0xA0761D6478BD642FULL);
}
inline float random01(uint64_t h) { return (h & 0xFFFFFF) / 16777216.f; }
inline float noise(P p, uint64_t seed) {
  auto fade = [](float t) { return t * t * t * (t * (t * 6 - 15) + 10); };
  P b = p.floor(), d = p - b;
  auto row = [&](int z) {
    auto v = [&](int x) { return random01(hash(seed, 0x51, x, z)); };
    return std::lerp(v(b.x), v(b.x + 1), fade(d.x));
  };
  return std::lerp(row(b.y), row(b.y + 1), fade(d.y));
}
// Integrate the number density in each diameter class and invert its CDF for
// accepted stones.
struct Distribution {
  float a, b;
  static constexpr int n = 32;
  float exponent(float k) const { return 1.79f + .152f / std::max(1.e-4f, k); }
  float density(float k) const {
    float q = exponent(k), h = (b - a) / n;
    auto f = [&](float d) {
      return k * q * std::exp(-q * d) / (float(pi / 4) * d * d);
    };
    float sum = f(a) + f(b);
    for (int i = 1; i < n; i++)
      sum += (i % 2 ? 4 : 2) * f(a + h * i);
    return sum * h / 3;
  }
  float diameter(float k, float u) const {
    float q = exponent(k), h = (b - a) / n, c[n + 1] = {};
    auto f = [&](float d) { return std::exp(-q * (d - a)) / (d * d); };
    for (int i = 1; i <= n; i++) {
      float d = a + (i - 1) * h;
      c[i] = c[i - 1] + .5f * (f(d) + f(d + h)) * h;
    }
    float target = u * c[n];
    int i = std::lower_bound(c + 1, c + n, target) - c;
    return a +
           (i - 1 +
            std::clamp((target - c[i - 1]) / std::max(c[i] - c[i - 1], 1.e-12f),
                       0.f, 1.f)) *
               h;
  }
};
inline A scatter(const Land &land, const D &args, P centre, auto inside,
                 auto normal, auto distance_to_path) {
  float talus = std::clamp(val(args, "talus"), 0., .3),
        meadow = std::clamp(val(args, "meadow"), 0., .12),
        base = std::clamp(val(args, "floor"), 0., .05);
  float radius = std::clamp(val(args, "radius"), 1., 250.);
  uint64_t seed = std::max(0., val(args, "seed"));
  A out;
  constexpr float limits[] = {.25f, .5f, 1, 2, 3.6f};
  float maximum = std::max({talus * 1.65f, meadow, base, .001f});
  auto slope = [](V n) {
    return std::acos(std::clamp(n.y, -1.f, 1.f)) * float(1 / rad);
  };
  for (int group = 0; group < 4; group++) {
    Distribution distribution{limits[group], limits[group + 1]};
    float width =
        std::sqrt(1 / std::max(1.e-6f, distribution.density(maximum)));
    int cells = std::max(1, int(std::round(radius / (3 * width))));
    float tile = cells * width;
    // Preserve the tile traversal order for streamed MultiMeshes.
    for (int z = floor((centre.y - radius) / tile);
         z <= (centre.y + radius) / tile; z++)
      for (int x = floor((centre.x - radius) / tile);
           x <= (centre.x + radius) / tile; x++)
        for (int j = z * cells; j < (z + 1) * cells; j++)
          for (int i = x * cells; i < (x + 1) * cells; i++) {
            auto h = hash(seed, 0xC1A5 + group, i, j);
            auto draw = [&](int k) {
              return random01(mix(h ^ k * 0x2545F4914F6CDD1DULL));
            };
            P p = P(i + draw(1), j + draw(2)) * width;
            if (!inside(p) || p.distance_squared_to(centre) > radius * radius)
              continue;
            V up = normal(p);
            float a = slope(up);
            float band = smooth(16, 26, a) * (1 - smooth(31, 40, a)), cliff = 0;
            if (band > 0) {
              P uphill = P(-up.x, -up.z).normalized();
              for (float s : {6, 14, 24, 36}) {
                P next = p + uphill * s;
                if (inside(next))
                  cliff = std::max(cliff,
                                   float(smooth(36, 44, slope(normal(next)))));
              }
            }
            P uv = p / 220.f;
            float patch =
                smooth(.56, .70,
                       (2 * noise(uv, seed) +
                        noise(uv * 2.03f + P(17.3, 17.3), seed ^ 0x7F)) /
                           3);
            float cluster = .35f + 1.30f * noise(p / 18.f, seed ^ 0xC1);
            float rocky =
                std::min(1., (patch + .6 * smooth(10, 26, a)) * cluster);
            float sand = 1 - smooth(.15, .5, land.sample(p, 1));
            float debris = talus * band * cliff * cluster * sand;
            float field =
                std::lerp(base, meadow, rocky) * (1 - smooth(30, 40, a)) * sand;
            float k = std::max(debris, field);
            if (k <= 0 || draw(3) >= distribution.density(k) * width * width)
              continue;
            float d = distribution.diameter(k, draw(4));
            if (distance_to_path(p) < d * .5f)
              continue;
            int shape = (debris > field ? 0 : 6) + int(draw(5) * 6);
            out.append(A::make(p.x, land.sample(p), p.y, shape, d,
                               draw(6) * float(2 * pi), arr(up),
                               arr((P(draw(7), draw(8)) * 2 - P(1, 1)) * .14f),
                               .22f + .13f * draw(9)));
          }
  }
  return out;
}
} // namespace elements::rocks
