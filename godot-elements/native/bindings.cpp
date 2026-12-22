#include <algorithm>
#include <cmath>
#include <cstring>
#include <godot_cpp/classes/json.hpp>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/godot.hpp>
#include <mutex>
#include <numbers>
using namespace godot;
#include "environment.hpp"
#include <godot_cpp/classes/image.hpp>
namespace {
#include "data/compute.inc"
#include "moon_albedo.r8.inc"
#include "stars.png.inc"
constexpr float pi = std::numbers::pi_v<float>;
void copy_bytes(void *ctx, const uint8_t *bytes, size_t n) {
  auto &out = *static_cast<PackedByteArray *>(ctx);
  out.resize(n);
  std::memcpy(out.ptrw(), bytes, n);
}
// Tileable noise in metre space. The 3D cloud texture and the ground projection
// use identical low-frequency coordinates, including the advection offset.
float lattice(int x, int y, int z, int cells) {
  uint32_t mask = cells - 1;
  uint32_t h = (x & mask) * 0x9e3779b9u ^ (y & mask) * 0x85ebca6bu ^
               (z & mask) * 0xc2b2ae35u;
  h ^= h >> 16;
  h *= 0x7feb352du;
  h ^= h >> 15;
  h *= 0x846ca68bu;
  h ^= h >> 16;
  return float(h >> 8) / 16777216.f;
}
float fade(float t) { return t * t * (3 - 2 * t); }
float noise(Vector3 p, int cells) {
  p *= cells;
  int x = std::floor(p.x), y = std::floor(p.y), z = std::floor(p.z);
  float a = fade(p.x - x), b = fade(p.y - y), c = fade(p.z - z);
  auto line = [&](int j, int k) {
    return std::lerp(lattice(x, j, k, cells), lattice(x + 1, j, k, cells), a);
  };
  auto layer = [&](int k) { return std::lerp(line(y, k), line(y + 1, k), b); };
  return std::lerp(layer(z), layer(z + 1), c);
}
class ElementsKernel : public RefCounted {
  GDCLASS(ElementsKernel, RefCounted)
  elements::Environment climate;
  elements::Land land;
  std::mutex mutex;
  static void _bind_methods() {
    ClassDB::bind_method(
        D_METHOD("update_grid", "size", "cell", "origin", "layers", "cover"),
        &ElementsKernel::update_grid);
    ClassDB::bind_method(D_METHOD("path_mask", "size", "cell", "origin"),
                         &ElementsKernel::path_mask);
    ClassDB::bind_method(D_METHOD("compute", "entry"),
                         &ElementsKernel::compute);
    ClassDB::bind_method(D_METHOD("request", "parameters"),
                         &ElementsKernel::request);
    ClassDB::bind_method(D_METHOD("moon_map"), &ElementsKernel::moon_map);
    ClassDB::bind_method(D_METHOD("star_map"), &ElementsKernel::star_map);
    ClassDB::bind_method(D_METHOD("cloud_map"), &ElementsKernel::cloud_map);
    ClassDB::bind_method(D_METHOD("wind_at", "position", "height", "mean",
                                  "gustiness", "seconds"),
                         &ElementsKernel::wind_at);
  }

public:
  Array compute(const String &entry) const {
    Array result;
    for (const auto &kernel : kernels) {
      if (entry.is_empty()) {
        result.append(String(kernel.name));
      } else if (entry == kernel.name) {
        PackedByteArray bytes;
        copy_bytes(&bytes, reinterpret_cast<const uint8_t *>(kernel.code),
                   kernel.bytes);
        result.append(bytes);
        result.append(kernel.mask);
        result.append(Vector3i(kernel.x, kernel.y, kernel.z));
        break;
      }
    }
    return result;
  }
  bool update_grid(int size, float cell, Vector2 origin,
                   const PackedFloat32Array &layers,
                   const PackedFloat32Array &cover) {
    std::scoped_lock guard(mutex);
    return land.grid(size, cell, origin, layers, cover);
  }
  PackedByteArray path_mask(int size, float cell, Vector2 origin) {
    std::scoped_lock guard(mutex);
    return land.mask(size, cell, origin);
  }
  Dictionary request(const Dictionary &q) {
    std::scoped_lock guard(mutex);
    try {
      return String(q.get("domain", "")) == "land" ? land.run(q)
                                                   : climate.run(q);
    } catch (const std::exception &e) {
      Dictionary error;
      error["error"] = String::utf8(e.what());
      return error;
    }
  }
  PackedByteArray moon_map() const {
    PackedByteArray out;
    copy_bytes(&out, moon_albedo_r8, sizeof(moon_albedo_r8));
    return out;
  }
  PackedByteArray star_map() const {
    PackedByteArray png;
    copy_bytes(&png, stars_png, sizeof(stars_png));
    Ref<Image> image;
    image.instantiate();
    if (image->load_png_from_buffer(png) != OK)
      return {};
    image->convert(Image::FORMAT_RGB8);
    return image->get_data();
  }
  PackedByteArray cloud_map() const {
    constexpr int size = 64;
    PackedByteArray out;
    out.resize(size * size * size);
    auto *p = out.ptrw();
    for (int z = 0; z < size; z++)
      for (int y = 0; y < size; y++)
        for (int x = 0; x < size; x++) {
          Vector3 q(float(x) / size, float(y) / size, float(z) / size);
          *p++ = uint8_t(255 * (noise(q, 4) * .58f + noise(q, 8) * .25f +
                                noise(q, 16) * .12f + noise(q, 32) * .05f));
        }
    return out;
  }
  Vector3 wind_at(Vector3 p, double height, Vector2 mean, double gustiness,
                  double seconds) const {
    if (!p.is_finite() || !mean.is_finite() || !std::isfinite(seconds) ||
        !std::isfinite(height) || !std::isfinite(gustiness))
      return {};
    Vector3 q = (p - Vector3(mean.x, 0, mean.y) * float(seconds)) / 160.f;
    q = q.posmod(1.f);
    float gust = (noise(q, 4) - .5f) * 2 * gustiness;
    float turn = (noise(q, 8) - .5f) * gustiness;
    Vector2 flow =
        mean.rotated(turn) * (1 + gust) *
        float(std::log(std::max(.03, height) / .03) / std::log(10. / .03));
    return Vector3(flow.x, flow.length() * turn * .1f, flow.y);
  }
};
} // namespace
extern "C" GDExtensionBool GDE_EXPORT
elements_init(GDExtensionInterfaceGetProcAddress proc,
              GDExtensionClassLibraryPtr lib, GDExtensionInitialization *init) {
  GDExtensionBinding::InitObject obj(proc, lib, init);
  obj.register_initializer([](ModuleInitializationLevel lvl) {
    if (lvl != MODULE_INITIALIZATION_LEVEL_SCENE)
      return;
    GDREGISTER_CLASS(ElementsKernel);
  });
  obj.register_terminator([](ModuleInitializationLevel) {});
  obj.set_minimum_library_initialization_level(
      MODULE_INITIALIZATION_LEVEL_SCENE);
  return obj.init();
}
