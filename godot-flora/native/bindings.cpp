#include <cmath>
#include <cstring>
#include <godot_cpp/classes/json.hpp>
#include <godot_cpp/classes/mesh.hpp>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/godot.hpp>
#include <unordered_map>
#include <vector>
using namespace godot;
#include "generator.hpp"
#include <algorithm>
Dictionary bake_views(const Array &, int, float);
namespace {
class FloraKernel : public RefCounted {
  GDCLASS(FloraKernel, RefCounted)
  Dictionary cache;
  static void _bind_methods() {
    ClassDB::bind_method(D_METHOD("generate", "options"),
                         &FloraKernel::generate);
    ClassDB::bind_method(D_METHOD("impostor", "surfaces", "size", "elevation"),
                         &FloraKernel::impostor);
  }

public:
  Dictionary generate(const Dictionary &options) {
    return flora::generate(options, cache);
  }
  Dictionary impostor(const Array &surfaces, int size, float elevation) const {
    return bake_views(surfaces, size, elevation);
  }
};
class FloraSpatialIndex : public RefCounted {
  GDCLASS(FloraSpatialIndex, RefCounted)
  struct Entry {
    Vector3 pos;
    int id;
  };
  std::unordered_map<uint64_t, std::vector<Entry>> grid;
  static int cell(float v) { return int(floor(v / 16)); }
  static uint64_t key(int x, int z) {
    return (uint64_t(uint32_t(x)) << 32) | uint32_t(z);
  }
  static void _bind_methods() {
    ClassDB::bind_method(D_METHOD("reset", "roots"), &FloraSpatialIndex::reset);
    ClassDB::bind_method(D_METHOD("nearby", "point", "radius"),
                         &FloraSpatialIndex::nearby);
  }

public:
  void reset(const PackedVector3Array &roots) {
    grid.clear();
    int i = 0;
    for (auto p : roots) {
      if (p.is_finite() && p.length() < 1e8f)
        grid[key(cell(p.x), cell(p.z))].push_back({p, i});
      i++;
    }
  }
  PackedInt32Array nearby(Vector3 p, float r) const {
    PackedInt32Array result;
    if (!p.is_finite() || p.length() > 1e8f || !(r >= 0 && r <= 8192))
      return result;
    for (int z = cell(p.z - r); z <= cell(p.z + r); ++z)
      for (int x = cell(p.x - r); x <= cell(p.x + r); ++x) {
        auto a = grid.find(key(x, z));
        if (a == grid.end())
          continue;
        for (auto &e : a->second) {
          auto d = p - e.pos;
          if (d.x * d.x + d.z * d.z <= r * r)
            result.push_back(e.id);
        }
      }
    return result;
  }
};
class FloraFireGrid : public RefCounted {
  GDCLASS(FloraFireGrid, RefCounted)
  static void _bind_methods() {
    ClassDB::bind_method(D_METHOD("configure", "center", "width", "side"),
                         &FloraFireGrid::configure);
    ClassDB::bind_method(D_METHOD("spread", "settings"),
                         &FloraFireGrid::spread);
    ClassDB::bind_method(D_METHOD("refuel", "points", "units"),
                         &FloraFireGrid::refuel);
    ClassDB::bind_method(D_METHOD("ignite", "point", "radius"),
                         &FloraFireGrid::ignite);
    ClassDB::bind_method(D_METHOD("extinguish", "point", "radius"),
                         &FloraFireGrid::extinguish);
    ClassDB::bind_method(D_METHOD("scorch", "point", "radius"),
                         &FloraFireGrid::scorch);
    ClassDB::bind_method(D_METHOD("sample", "point"), &FloraFireGrid::sample);
    ClassDB::bind_method(D_METHOD("step", "wind", "units"),
                         &FloraFireGrid::step);
    ClassDB::bind_method(D_METHOD("snapshot"), &FloraFireGrid::snapshot);
    ClassDB::bind_method(D_METHOD("restore", "cells"), &FloraFireGrid::restore);
  }

  // Fixed 100 ms steps. Arrivals are batched so propagation is independent of
  // traversal order.
  struct Cell {
    Vector2 values;
    float fuel = 0, lit = 0;
  };
  Vector2 corner;
  float cell = 1;
  int n = 0;
  uint32_t steps = 0;
  std::vector<Cell> grid;
  struct Spread {
    float speed = 1, burn = 12, cool = 20, reach = 3, ground = 0, wind = 1;
  } settings;
  static float jitter(uint64_t id) {
    uint64_t x = id * 0x9E3779B97F4A7C15ULL;
    x = (x ^ (x >> 30)) * 0xBF58476D1CE4E5B9ULL;
    x = (x ^ (x >> 27)) * 0x94D049BB133111EBULL;
    x ^= x >> 31;
    return .75f + .5f * float(x >> 40) / 16777216.f;
  }
  bool inside(int x, int z) const { return x >= 0 && x < n && z >= 0 && z < n; }
  template <typename Op> void within(Vector3 p, float radius, Op op) {
    if (!n || !p.is_finite() || !std::isfinite(radius))
      return;
    radius = std::max(radius, 0.f);
    Vector2 point(p.x, p.z), g = (point - corner) / cell;
    auto bound = [&](float v) {
      return int(std::clamp(floorf(v), 0.f, float(n - 1)));
    };
    for (int z = bound(g.y - radius / cell); z <= bound(g.y + radius / cell);
         ++z)
      for (int x = bound(g.x - radius / cell); x <= bound(g.x + radius / cell);
           ++x) {
        float d =
            (corner + Vector2(x + .5f, z + .5f) * cell).distance_to(point);
        if (d <= radius || (x == floorf(g.x) && z == floorf(g.y)))
          op(grid[z * n + x], d);
      }
  }

public:
  void configure(Vector2 centre, float width, int side) {
    if (!centre.is_finite() || !(width > .01 && width < 1e6) || side < 2 ||
        side > 1024)
      return;
    n = std::min(side, 512);
    cell = width / n;
    steps = 0;
    settings = {};
    corner = centre - Vector2(width, width) * .5f;
    grid.assign(n * n, {});
  }
  bool spread(const PackedFloat32Array &a) {
    if (!n || a.size() != 6 || a[1] <= 0 || a[2] <= 0)
      return false;
    for (float x : a)
      if (!(x >= 0 && x <= 10000))
        return false;
    settings = {a[0], a[1], a[2], a[3], a[4], a[5]};
    return true;
  }
  void refuel(const PackedVector3Array &roots, float units) {
    if (!n || !std::isfinite(units) || units <= 0 || roots.is_empty())
      return;
    for (auto &c : grid)
      c.fuel = std::min(settings.ground, 1.f);
    float reach = std::max(.001f, settings.reach * std::max(.001f, units));
    for (auto p : roots)
      within(p, reach, [&](Cell &c, float d) {
        c.fuel = std::min(
            1.f, c.fuel + 1.f - std::clamp((d / reach - .5f) * 2.f, 0.f, 1.f));
      });
  }
  void ignite(Vector3 p, float radius) {
    within(p, radius, [&](Cell &c, float) {
      if (c.values.y <= 0 && c.values.x < 1) {
        c.values.y = .05f;
        c.lit = steps * .1f;
      }
    });
  }
  void extinguish(Vector3 p, float radius) {
    within(p, radius, [](Cell &c, float) { c.values.y = 0; });
  }
  void scorch(Vector3 p, float radius) {
    within(p, radius, [](Cell &c, float) { c.values.x = 1; });
  }
  Vector2 sample(Vector3 p) const {
    Vector2 g = (Vector2(p.x, p.z) - corner) / cell - Vector2(.5f, .5f);
    if (!g.is_finite() || g.x < -1 || g.y < -1 || g.x >= n || g.y >= n)
      return {};
    int x = floorf(g.x), z = floorf(g.y);
    auto get = [&](int a, int b) {
      return inside(a, b) ? grid[b * n + a].values : Vector2();
    };
    return get(x, z)
        .lerp(get(x + 1, z), g.x - x)
        .lerp(get(x, z + 1).lerp(get(x + 1, z + 1), g.x - x), g.y - z);
  }
  bool step(Vector2 wind, float units) {
    if (!n || !wind.is_finite() || !std::isfinite(units))
      return false;
    std::vector<std::pair<int, float>> ignitions;
    float now = steps++ * .1f;
    bool active = false;
    for (int i = 0; i < n * n; ++i) {
      auto &c = grid[i];
      float &heat = c.values.y, &burnt = c.values.x;
      if (heat <= 0)
        continue;
      if (c.fuel <= 0 || burnt >= 1) {
        heat = std::max(
            0.f,
            heat - .1f / (c.fuel <= 0 ? 1.f : std::max(.1f, settings.cool)));
        active |= heat > 0;
        continue;
      }
      active = true;
      heat = std::min(1.f,
                      heat + .1f / std::clamp(.25f * settings.burn, .1f, 2.f));
      burnt = std::min(1.f, burnt + .1f / std::max(.1f, settings.burn) * heat);
      for (int dz = -1; dz <= 1; ++dz)
        for (int dx = -1; dx <= 1; ++dx) {
          if (!inside(i % n + dx, i / n + dz))
            continue;
          int j = i + dz * n + dx;
          auto &target = grid[j];
          if (target.fuel <= 0 || target.values.y > 0 || target.values.x >= 1)
            continue;
          Vector2 way(dx, dz);
          float pace = std::max(1e-6f, settings.speed) *
                       std::max(.001f, units) * target.fuel *
                       expf(2 * settings.wind * wind.dot(way.normalized()));
          float arrives = c.lit + way.length() * cell / pace * jitter(j);
          if (arrives < now + .1f)
            ignitions.emplace_back(j, arrives);
        }
    }
    for (auto [j, when] : ignitions) {
      auto &c = grid[j];
      c.lit = c.values.y > 0 ? std::min(c.lit, when) : when;
      c.values.y = .05f;
    }
    return active;
  }
  PackedFloat32Array snapshot() const {
    PackedFloat32Array result;
    result.resize(n * n * 2);
    float *out = result.ptrw();
    for (auto &c : grid) {
      *out++ = c.values.x;
      *out++ = c.values.y;
    }
    return result;
  }
  bool restore(const PackedFloat32Array &a) {
    if (!n || a.size() != 2 * n * n)
      return false;
    for (float x : a)
      if (!(x >= 0 && x <= 1))
        return false;
    for (int i = 0; i < n * n; ++i) {
      grid[i].values = {a[2 * i], a[2 * i + 1]};
      grid[i].lit = steps * .1f;
    }
    return true;
  }
};
} // namespace
extern "C" GDExtensionBool GDE_EXPORT
flora_init(GDExtensionInterfaceGetProcAddress proc,
           GDExtensionClassLibraryPtr lib, GDExtensionInitialization *init) {
  GDExtensionBinding::InitObject obj(proc, lib, init);
  obj.register_initializer([](ModuleInitializationLevel lvl) {
    if (lvl != MODULE_INITIALIZATION_LEVEL_SCENE)
      return;
    GDREGISTER_CLASS(FloraKernel);
    GDREGISTER_CLASS(FloraSpatialIndex);
    GDREGISTER_CLASS(FloraFireGrid);
  });
  obj.register_terminator([](ModuleInitializationLevel) {});
  obj.set_minimum_library_initialization_level(
      MODULE_INITIALIZATION_LEVEL_SCENE);
  return obj.init();
}
