#include "generator.hpp"
#include "random.hpp"
#include <algorithm>
#include <cmath>
#include <memory>
#include <vector>
using namespace godot;
namespace flora {
namespace {
constexpr float tau = 6.28318530717958647692f;
struct Poisson {
  Vector2 lo, hi;
  float cell;
  int w, h;
  std::vector<int> grid;
  std::vector<Vector2> points;
  int x(Vector2 p) const {
    return std::clamp(int(floorf((p.x - lo.x) / cell)), 0, w - 1);
  }
  int y(Vector2 p) const {
    return std::clamp(int(floorf((p.y - lo.y) / cell)), 0, h - 1);
  }
  template <typename Fn> void around(Vector2 p, int r, Fn f) const {
    int cx = x(p), cy = y(p);
    for (int j = std::max(0, cy - r); j <= std::min(h - 1, cy + r); ++j)
      for (int i = std::max(0, cx - r); i <= std::min(w - 1, cx + r); ++i)
        if (int k = grid[j * w + i]; k >= 0)
          f(k);
  }
  Poisson(Vector2 a, Vector2 b, float spacing, Random rng)
      : lo(a), hi(b), cell(spacing / sqrtf(2)) {
    Vector2 extent = b - a;
    w = std::max(1, int(ceilf(extent.x / cell)));
    h = std::max(1, int(ceilf(extent.y / cell)));
    grid.assign(w * h, -1);
    std::vector<int> active;
    auto add = [&](Vector2 p) {
      grid[y(p) * w + x(p)] = points.size();
      active.push_back(points.size());
      points.push_back(p);
    };
    Vector2 first{rng.unit(), rng.unit()};
    add(lo + first * extent);
    while (!active.empty()) {
      int slot = int(rng.unit() * active.size()) % active.size();
      Vector2 centre = points[active[slot]];
      bool placed = false;
      for (int j = 0; j < 30; ++j) {
        float angle = rng.unit() * tau;
        float r = spacing * sqrtf(1.f + 3.f * rng.unit());
        Vector2 p = centre + Vector2(cosf(angle), sinf(angle)) * r;
        if (p.x < lo.x || p.x > hi.x || p.y < lo.y || p.y > hi.y)
          continue;
        bool crowded = false;
        around(p, 2, [&](int i) {
          if (points[i].distance_squared_to(p) < spacing * spacing)
            crowded = true;
        });
        if (crowded)
          continue;
        add(p);
        placed = true;
        break;
      }
      if (!placed) {
        active[slot] = active.back();
        active.pop_back();
      }
    }
  }
};
float noise(Vector2 p, uint32_t seed) {
  auto base = p.floor(), f = p - base, s = f * f * (Vector2(3, 3) - 2.f * f);
  auto at = [&](int dx, int dy) {
    uint32_t h = (uint32_t(int64_t(base.x) + dx) * 0x8DA6B343u) ^
                 (uint32_t(int64_t(base.y) + dy) * 0xD8163841u) ^
                 (seed * 0xCB1AB31Fu);
    h ^= h >> 15;
    h *= 0x2C1B3C6Du;
    h ^= h >> 12;
    h *= 0x297A2D39u;
    h ^= h >> 15;
    return float(h >> 8) / 8388608.f - 1.f;
  };
  float bottom = at(0, 0) + (at(1, 0) - at(0, 0)) * s.x;
  float top = at(0, 1) + (at(1, 1) - at(0, 1)) * s.x;
  return bottom + (top - bottom) * s.y;
}
Vector2 pair(Array a) {
  return a.size() == 2 ? Vector2(float(a[0]), float(a[1])) : Vector2();
}
} // namespace
Dictionary scatter(const Dictionary &q) {
  Dictionary result;
  Vector2 size = pair(q.get("size", Array())),
          center = pair(q.get("center", Array()));
  float spacing = q.get("spacing", 4.f), grove = q.get("grove", 0.f);
  auto valid = [&](float d) {
    return std::isfinite(d) && size.x <= d * 4096 && size.y <= d * 4096 &&
           size.x * size.y <= d * d * 300000;
  };
  if (!(spacing >= .1f && size.x > 0 && size.y > 0 && center.is_finite() &&
        center.length() < 1e10f && valid(spacing) &&
        (grove <= 0 || valid(grove)))) {
    result["error"] = "Invalid scatter extent";
    return result;
  }
  float small = std::max(.01f, float(q.get("small", .8f))),
        large = std::max(.01f, float(q.get("large", 1.2f)));
  uint32_t seed = int64_t(q.get("seed", 42));
  std::vector<float> weights;
  float total = 0;
  for (auto v : Array(q.get("weights", Array()))) {
    weights.push_back(std::max(0.f, float(v)));
    total += weights.back();
  }
  auto weighted = [&](float u) {
    float left = u * total;
    int last = 0;
    for (size_t i = 0; i < weights.size(); ++i) {
      if (weights[i] > 0) {
        last = i;
        if (left < weights[i])
          return last;
        left -= weights[i];
      }
    }
    return last;
  };
  Vector2 lo = center - size * .5f, hi = center + size * .5f;
  Poisson trunks(lo, hi, spacing, Random(seed, 0));
  std::unique_ptr<Poisson> groups;
  std::vector<int> species;
  if (grove > 0 && weights.size() >= 2) {
    Vector2 pad(grove, grove);
    groups =
        std::make_unique<Poisson>(lo - pad, hi + pad, grove, Random(seed, 1));
    Random rng(seed, 2);
    for (size_t i = 0; i < groups->points.size(); ++i)
      species.push_back(weighted(rng.unit()));
  }
  PackedFloat32Array points;
  PackedInt32Array ids, variants;
  int count = trunks.points.size();
  points.resize(6 * count);
  ids.resize(count);
  variants.resize(count);
  auto *dst = points.ptrw();
  for (int i = 0; i < count; ++i) {
    Vector2 p = trunks.points[i];
    Random rng(seed, 16 + i);
    rng.unit();
    float yaw = rng.unit() * tau, scale = small + rng.unit() * (large - small);
    uint32_t variant = rng.next() >> 32;
    int kind = weighted(rng.unit());
    if (groups) {
      Vector2 v = p / (.5f * grove);
      Vector2 warped = p + Vector2(noise(v, seed ^ 0x3A5C29E1u),
                                   noise(v, seed ^ 0x0F1E7B4Du)) *
                               (.35f * grove);
      float best = INFINITY;
      for (int r = 1; r <= std::max(groups->w, groups->h); ++r) {
        groups->around(warped, r, [&](int j) {
          float d = warped.distance_to(groups->points[j]);
          if (d < best) {
            kind = species[j];
            best = d;
          }
        });
        if (best <= r * groups->cell)
          break;
      }
    }
    *dst++ = p.x;
    *dst++ = p.y;
    *dst++ = yaw;
    *dst++ = scale;
    *dst++ = kind;
    *dst++ = variant % 65536;
    ids.set(i, i);
    variants.set(i, int32_t(variant));
  }
  result["points"] = points;
  result["ids"] = ids;
  result["variants"] = variants;
  result["count"] = count;
  return result;
}
} // namespace flora
