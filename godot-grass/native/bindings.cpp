// Scatter only. No graphics API or SceneTree access from workers.
// PCG, swaths and clustered species adapted from bevy_grass
// (LICENSE.bevy_grass).
#include <algorithm>
#include <array>
#include <cmath>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/godot.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <vector>
#include <unordered_map>

namespace {
using namespace godot;
using U = uint32_t;
constexpr int TILE = 12, STRIDE = TILE + 3;
U pcg(U x) {
  U state = x * 747796405u + 2891336453u;
  U word = ((state >> ((state >> 28u) + 4u)) ^ state) * 277803737u;
  return (word >> 22u) ^ word;
}
U pair_hash(U a, U b) { return pcg(a ^ pcg(b)); }
float unit(U h) { return float(h >> 8u) / 16777216.f; }
float sat(float v) { return std::clamp(v, 0.f, 1.f); }
float smooth(float lo, float hi, float v) {
  float t = sat((v - lo) / (hi - lo));
  return t * t * (3 - 2 * t);
}
float noise(Vector2 pos, float size, U salt = 0x5bd1e995u) {
  auto p =
      Vector2(.83f * pos.x - .56f * pos.y, .56f * pos.x + .83f * pos.y) / size;
  int x = std::floor(p.x), z = std::floor(p.y);
  auto corner = [&](int a, int b) {
    return unit(pair_hash(pair_hash(a, b), salt));
  };
  float t = smooth(0, 1, p.x - x);
  return std::lerp(std::lerp(corner(x, z), corner(x + 1, z), t),
                   std::lerp(corner(x, z + 1), corner(x + 1, z + 1), t),
                   smooth(0, 1, p.y - z));
}
// A noise value is not a probability. Calibrate the bare area fraction
// against the distribution of our two rotated octaves, as in shader_model.
float bare_noise(Vector2 p, float size) {
  return .5f * (noise(p, size, 531) +
                noise(Vector2(.8f * p.x - .6f * p.y, .6f * p.x + .8f * p.y),
                      size / 1.37f, 317));
}
float threshold(float share) {
  if (share <= 0)
    return 0;
  if (share >= 1)
    return 1.1f;
  static const auto table = [] {
    std::array<float, 32768> values;
    for (U i = 0; i < values.size(); i++)
      values[i] = bare_noise(
          Vector2(unit(pcg(i ^ 0xba5e)), unit(pcg(i ^ 0xbead))) * 256, 1);
    std::sort(values.begin(), values.end());
    return values;
  }();
  return table[std::lround(share * (table.size() - 1))];
}

struct Plant {
  float lo, hi, bias, width, share, cluster;
  int row;
  bool flower;
};
struct Style {
  float density, tufts, spacing, bare, bare_size, patches, patch_size,
      color_size;
  std::vector<Plant> plants;
  const Plant &choose(U seed, U clump) const {
    for (U k = 1; k < plants.size(); k++) {
      auto &p = plants[k];
      U salt = k * 0x9e3779b9u;
      float draw = unit(pcg(seed ^ salt));
      if (unit(pcg(seed ^ salt ^ 0x1b873593u)) < p.cluster) {
        U mixer = pcg(salt ^ 0x5bd1e995u);
        U shuffled = (clump * ((mixer & 0x3eu) | 1u) + (mixer >> 8u)) & 63u;
        draw = (shuffled + unit(pcg(seed ^ salt ^ 0x68e31da4u))) / 64.f;
      }
      if (draw < p.share)
        return p;
    }
    return plants.front();
  }
};
struct Plot {
  Vector2 center, half, axis;
  int id;
  bool contains(Vector2 p) const {
    Vector2 d = p - center;
    return std::abs(d.dot(axis)) <= half.x && std::abs(d.cross(axis)) <= half.y;
  }
};
struct Site {
  float density;
  int id;
};
// Sparse 1 m cells authored in the scene override both plots and the base mask.
uint64_t cell_key(int x, int z) { return uint64_t(U(x)) << 32 | U(z); }
struct Layout {
  std::unordered_map<uint64_t, Site> paint;
  std::vector<Style> styles;
  std::vector<Plot> plots;
  PackedByteArray mask;
  int side = 0;
  float cell = 4;
  Site site(Vector2 p, const std::vector<Plot> &nearby) const {
    if (!paint.empty()) {
      auto it = paint.find(cell_key(std::floor(p.x), std::floor(p.y)));
      if (it != paint.end())
        return it->second;
    }
    int id = 0;
    float density = 1;
    if (side) {
      int x = std::floor(p.x / cell + side * .5f),
          z = std::floor(p.y / cell + side * .5f);
      if (x < 0 || z < 0 || x >= side || z >= side)
        return {0, 0};
      auto data = mask.ptr() + 2 * (z * side + x);
      if (data[1] >= styles.size())
        return {0, 0};
      id = data[1];
      density = data[0] / 255.f;
    }
    for (auto &plot : nearby)
      if (plot.contains(p))
        return {1, plot.id};
    return {density, id};
  }
};
struct Instance {
  std::array<float, 16> data;
};
// Counting sort by stable random rank, so visible_instance_count can drop
// an unbiased suffix with distance, without rebuilding or moving any root.
PackedFloat32Array pack(const std::vector<Instance> &instances,
                        PackedInt32Array &ends, int buckets) {
  std::array<int, 256> offset{};
  auto bucket = [](const Instance &i) { return int(i.data[15] * 256); };
  for (auto &i : instances)
    offset[bucket(i)]++;
  int end = 0;
  for (auto &n : offset) {
    int count = n;
    n = end;
    end += count;
  }
  PackedFloat32Array packed;
  packed.resize(end * 16);
  float *out = packed.ptrw();
  for (auto &i : instances) {
    int k = offset[bucket(i)]++;
    std::copy_n(i.data.data(), 16, out + 16 * k);
  }
  // After scattering, each offset points just past its bucket. Retain only
  // the occupied rank range so distant patches cost at most 128 extra bytes.
  if (end && buckets) {
    ends.resize(buckets);
    std::copy_n(offset.data(), buckets, ends.ptrw());
  }
  return packed;
}

class GrassScatter : public RefCounted {
  GDCLASS(GrassScatter, RefCounted)
  Layout layout;
  static float value(const Dictionary &d, const char *key, float lo, float hi) {
    float v = d.get(key, lo);
    return std::isfinite(v) ? std::clamp(v, lo, hi) : lo;
  }

protected:
  static void _bind_methods() {
    ClassDB::bind_method(
        D_METHOD("configure", "styles", "plots", "mask", "side", "cell", "paint"),
        &GrassScatter::configure, DEFVAL(Dictionary()));
    ClassDB::bind_method(
        D_METHOD("tile", "origin", "heights", "density", "seed", "rank_limit"),
        &GrassScatter::tile, DEFVAL(1.f));
    ClassDB::bind_method(
        D_METHOD("tile_patches", "origin", "heights", "density", "seed",
                 "rank_limit", "divisions"),
        &GrassScatter::tile_patches);
    ClassDB::bind_method(D_METHOD("sample", "position"), &GrassScatter::sample);
  }

public:
  // A configured layout is immutable. New settings get a new object.
  bool configure(Array styles, Array plots, PackedByteArray mask, int side,
                 float cell, Dictionary paint) {
    if (!layout.styles.empty() || side < 0 || side > 16384 ||
        mask.size() != 2 * side * side || !(cell >= .1f && cell <= 256) ||
        styles.is_empty() || styles.size() > 255)
      return false;
    Layout l;
    for (const Variant &key : paint.keys()) {
      if (key.get_type() != Variant::VECTOR2I || paint[key].get_type() != Variant::VECTOR2)
        return false;
      Vector2i at = key;
      Vector2 value = paint[key];
      if (!value.is_finite() || value.x < 0 || value.x > 1 || value.y < 0 ||
          value.y >= styles.size() || std::floor(value.y) != value.y)
        return false;
      l.paint.emplace(cell_key(at.x, at.y), Site{value.x, int(value.y)});
    }
    l.mask = mask;
    l.side = side;
    l.cell = cell;
    int row = 0;
    for (int i = 0; i < styles.size(); i++) {
      Dictionary d = styles[i];
      Style s;
      s.density = value(d, "density", 0, 512);
      s.tufts = value(d, "tufts", 0, 1);
      s.spacing = value(d, "tuft_spacing", .05, 3);
      s.bare = threshold(value(d, "bare_share", 0, 1));
      s.bare_size = value(d, "bare_patch_size", .1, 1000);
      s.patches = value(d, "height_patches", 0, 1);
      s.patch_size = value(d, "height_patch_size", .1, 1000);
      s.color_size = value(d, "patch_size", .1, 1000);
      Array plants = d.get("plants", Array());
      if (plants.is_empty() || plants.size() > 16)
        return false;
      float remaining = 1;
      for (int k = 0; k < plants.size(); k++) {
        Dictionary b = plants[k];
        Array range = b.get("height", Array());
        if (range.size() != 2 || row >= 1024)
          return false;
        float lo = range[0], hi = range[1];
        if (!(lo >= 0 && hi >= lo && hi <= 64))
          return false;
        float share = k ? value(b, "share", 0, 1) : 0;
        s.plants.push_back({lo, hi, value(b, "height_bias", -1, 1),
                            value(b, "width", .001, 4),
                            sat(share / std::max(.00001f, remaining)),
                            value(b, "clustering", 0, 1), row++,
                            value(b, "head_shape", 0, 1) > 0 &&
                                value(b, "head_length", 0, 8) > 0});
        remaining -= share;
      }
      l.styles.push_back(std::move(s));
    }
    for (int i = 0; i < plots.size(); i++) {
      Dictionary d = plots[i];
      Array c = d.get("center", Array()), s = d.get("size", Array());
      int id = d.get("style", -1);
      float yaw = d.get("yaw", 0);
      if (id < 0 || id >= styles.size() || c.size() != 2 || s.size() != 2 ||
          !std::isfinite(yaw))
        return false;
      Plot plot{{float(c[0]), float(c[1])},
                {float(s[0]) * .5f, float(s[1]) * .5f},
                {std::cos(yaw), -std::sin(yaw)},
                id};
      if (!plot.center.is_finite() || !plot.half.is_finite() ||
          plot.half.x <= 0 || plot.half.y <= 0)
        return false;
      l.plots.push_back(plot);
    }
    std::stable_sort(l.plots.begin(), l.plots.end(), [](auto &a, auto &b) {
      return a.half.x * a.half.y < b.half.x * b.half.y;
    });
    layout = std::move(l);
    return true;
  }
  Vector2 sample(Vector2 p) const {
    if (!p.is_finite() || p.length_squared() > 1e12f || layout.styles.empty())
      return {};
    auto s = layout.site(p, layout.plots);
    return {s.density, float(s.id)};
  }
  Array tile(Vector2i origin, PackedFloat32Array heights, float density, U seed,
             float rank_limit) const {
    Array patches = generate(origin, heights, density, seed, rank_limit, 1, false);
    return patches.is_empty() ? Array() : Array(patches[0]);
  }

  // Partition the existing roots, never the height samples. The RNG and local
  // transforms stay identical whether this tile is split for drawing or not.
  Array tile_patches(Vector2i origin, PackedFloat32Array heights, float density,
                     U seed, float rank_limit, int divisions) const {
    return generate(origin, heights, density, seed, rank_limit, divisions, true);
  }

private:
  Array generate(Vector2i origin, const PackedFloat32Array &heights, float density,
                 U seed, float rank_limit, int divisions, bool indexed) const {
    if (divisions != 1 && divisions != 2)
      return {};
    if (!(rank_limit > 0 && rank_limit <= 1) || layout.styles.empty() ||
        heights.size() != STRIDE * STRIDE || !(density >= 0 && density <= 4) ||
        Vector2(origin).length_squared() > 1e12f)
      return {};
    std::vector<Plot> plots;
    for (auto &p : layout.plots)
      if (p.center.distance_to(Vector2(origin) + Vector2(6, 6)) <=
          p.half.length() + 10 + layout.cell * 1.42f)
        plots.push_back(p);
    struct Patch {
      std::vector<Instance> batches[2];
      float bottom = 1e9f, top = -1e9f;
    };
    std::vector<Patch> patches(divisions * divisions);
    const int side = TILE / divisions;
    const float *h = heights.ptr() + STRIDE + 1;
    for (int z = 0; z < TILE; z++)
      for (int x = 0; x < TILE; x++) {
        Vector2 world(origin.x + x, origin.y + z);
        Vector2 mid = world + Vector2(.5f, .5f);
        auto site = layout.site(mid, plots);
        if (!site.density)
          continue;
        const auto &s = layout.styles[site.id];
        auto a = h + z * STRIDE + x;
        // Invalid samples mark holes or terrain removed by volumetric edits.
        float dx = (a[1] - a[-1]) * .5f, dz = (a[STRIDE] - a[-STRIDE]) * .5f;
        float y = (a[0] + a[1] + a[STRIDE] + a[STRIDE + 1]) * .25f;
        if (!std::isfinite(dx + dz + y))
          continue;
        float slope =
            1 -
            smooth(24, 38, std::atan(std::sqrt(dx * dx + dz * dz)) * 57.29578f);
        float alt = 1 - smooth(165, 195, y);
        float count =
            std::min(512.f, s.density * density * site.density * slope * alt);
        if (count <= 0)
          continue;
        float verge = 0;
        for (int i = -1; i <= 1; i++)
          for (int j = -1; j <= 1; j++)
            if (i || j)
              verge +=
                  (i && j ? .075f : .175f) *
                  layout.site(mid + Vector2(i, j) * layout.cell, plots).density;
        float scale = std::max(
            .28f, (.42f + .58f * verge) * (.48f + .52f * slope) *
                      (.44f + .56f * alt) * (.64f + .36f * site.density));
        auto &patch = patches[(z / side) * divisions + x / side];
        U cell = pair_hash(pair_hash(origin.x + x, origin.y + z), seed);
        const float ox = unit(cell), oz = unit(pcg(cell));
        int n = int(count + unit(pcg(cell ^ 123)));
        for (int i = 0; i < n; i++) {
          U key = pair_hash(cell, i);
          float rank = unit(pcg(key ^ 0x93));
          if (rank >= rank_limit)
            continue;
          // Nested R2 sequence. Rotated independently in each square metre.
          Vector2 q =
              Vector2(ox + .75487766f * i, oz + .56984029f * i).posmod(1.f);
          Vector2 p = world + q;
          Vector2 outward;
          if (s.tufts > 0) {
            auto grid = (p / s.spacing).floor();
            U t = pair_hash(int(grid.x), int(grid.y));
            outward = p - (grid + Vector2(.2f + .6f * unit(t),
                                          .2f + .6f * unit(pcg(t)))) *
                              s.spacing;
            auto moved =
                p -
                outward *
                    std::min(.95f, s.tufts * (.6f + .8f * unit(pcg(t ^ 7))));
            // Keep the root in its terrain cell and out of adjoining roads.
            if (moved.floor() == world)
              p = moved;
          }
          if (s.bare > 0 &&
              unit(pcg(key ^ 0x11)) >= smooth(s.bare - .05f, s.bare + .05f,
                                              bare_noise(p, s.bare_size)))
            continue;
          U clump = pair_hash(int(std::floor(p.x)), int(std::floor(p.y)));
          const auto &b = s.choose(key, clump);
          float pick = unit(pcg(key ^ 0x68));
          float f = pick - b.bias * pick * (1 - pick);
          if (s.patches)
            f = std::lerp(f, 1 - smooth(.35f, .65f, noise(p, s.patch_size)),
                          s.patches);
          float size = scale * std::lerp(b.lo, b.hi, f);
          if (size < .01f)
            continue;
          float width = b.width * (.75f + .5f * unit(pcg(key ^ 0x77)));
          q = p - world;
          float ground =
              std::lerp(std::lerp(a[0], a[1], q.x),
                        std::lerp(a[STRIDE], a[STRIDE + 1], q.x), q.y);
          patch.bottom = std::min(patch.bottom, ground);
          patch.top = std::max(patch.top, ground + size);
          float angle = unit(pcg(key ^ 0x66)) * 6.2831853f;
          Vector2 dir(std::cos(angle), std::sin(angle));
          if (outward.length_squared() > 1e-8f) {
            auto mixed = dir.lerp(outward.normalized(), sat(s.tufts * 1.5f));
            if (mixed.length_squared() > 1e-6f)
              dir = mixed.normalized();
          }
          float tone = .7f * noise(p, s.color_size, 91) +
                       .3f * noise(p, s.color_size * .45f, 317);
          // Godot MultiMesh row-major 3x4 plus INSTANCE_CUSTOM.
          patch.batches[b.flower].push_back(
              {{dir.x * width, 0, -dir.y, x + q.x, 0, size, 0, ground - .025f,
                dir.y * width, 0, dir.x, z + q.y, float(b.row), tone,
                unit(key), rank}});
        }
      }
    Array result;
    const int buckets = indexed ? int(std::ceil(rank_limit * 256)) : 0;
    for (auto &patch : patches) {
      PackedInt32Array blades, flowers;
      Array data = Array::make(pack(patch.batches[0], blades, buckets),
                               pack(patch.batches[1], flowers, buckets),
                               Vector2(patch.bottom, patch.top));
      if (indexed) {
        data.push_back(blades);
        data.push_back(flowers);
      }
      result.push_back(data);
    }
    return result;
  }
};
} // namespace
extern "C" GDExtensionBool GDE_EXPORT
grass_init(GDExtensionInterfaceGetProcAddress proc,
           GDExtensionClassLibraryPtr lib, GDExtensionInitialization *init) {
  GDExtensionBinding::InitObject obj(proc, lib, init);
  obj.register_initializer([](ModuleInitializationLevel level) {
    if (level == MODULE_INITIALIZATION_LEVEL_SCENE) {
      GDREGISTER_CLASS(GrassScatter);
    }
  });
  obj.register_terminator([](ModuleInitializationLevel) {});
  obj.set_minimum_library_initialization_level(
      MODULE_INITIALIZATION_LEVEL_SCENE);
  return obj.init();
}
