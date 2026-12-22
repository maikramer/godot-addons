#include "layout.hpp"
#include <cmath>
#include <cstring>
#include <godot_cpp/classes/array_mesh.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/godot.hpp>
#include <type_traits>

using namespace godot;

namespace {
struct Output {
  Ref<ArrayMesh> parts[2];
  Array slots[2];
  Dictionary data;
};

// Kernel buffers are borrowed until the callback returns. Godot owns the copy.
template <class Packed, int Components>
Packed copy(const void *src, size_t count) {
  static_assert(
      sizeof(typename std::remove_pointer<decltype(Packed().ptrw())>::type) ==
      Components * sizeof(float));
  Packed dst;
  dst.resize(count);
  std::memcpy(static_cast<void *>(dst.ptrw()), src,
              count * Components * sizeof(float));
  return dst;
}

void surface(void *context, bool moving, uint32_t slot, size_t n,
             const float *pos, const float *normal, const float *uv,
             const float *bindings, const float *colors, const float *tangents,
             size_t m, const int32_t *indices) {
  auto &out = *static_cast<Output *>(context);
  Array arrays;
  arrays.resize(Mesh::ARRAY_MAX);
  arrays[Mesh::ARRAY_VERTEX] = copy<PackedVector3Array, 3>(pos, n);
  arrays[Mesh::ARRAY_NORMAL] = copy<PackedVector3Array, 3>(normal, n);
  arrays[Mesh::ARRAY_TEX_UV] = copy<PackedVector2Array, 2>(uv, n);
  if (bindings)
    arrays[Mesh::ARRAY_TEX_UV2] = copy<PackedVector2Array, 2>(bindings, n);
  arrays[Mesh::ARRAY_COLOR] = copy<PackedColorArray, 4>(colors, n);
  arrays[Mesh::ARRAY_TANGENT] = copy<PackedFloat32Array, 1>(tangents, 4 * n);
  arrays[Mesh::ARRAY_INDEX] = copy<PackedInt32Array, 1>(indices, m);
  auto &mesh = out.parts[moving];
  if (mesh.is_null())
    mesh.instantiate();
  mesh->add_surface_from_arrays(Mesh::PRIMITIVE_TRIANGLES, arrays);
  out.slots[moving].push_back(slot);
}

class FenceKernel : public RefCounted {
  GDCLASS(FenceKernel, RefCounted);

protected:
  static void _bind_methods() {
    ClassDB::bind_method(D_METHOD("build", "request", "ground"),
                         &FenceKernel::build);
    ClassDB::bind_method(D_METHOD("relax", "current", "previous", "lengths",
                                  "steps", "wind", "actor", "phase"),
                         &FenceKernel::relax);
  }

public:
  Dictionary build(const Dictionary &request, const Callable &ground) const {
    Output out;
    try {
      fence::Layout layout(request, ground);
      for (int moving = 0; moving < 2; ++moving)
        for (int slot = 0; slot < 3; ++slot) {
          auto &m = layout.mesh[moving][slot];
          if (m.pos.empty())
            continue;
          surface(&out, moving, slot, m.pos.size(), &m.pos.front().x,
                  &m.norm.front().x, &m.uv.front().x,
                  slot == 1 ? &m.bind.front().x : nullptr, &m.colors.front().r,
                  m.tangent.data(), m.indices.size(), m.indices.data());
        }
      out.data["boxes"] = layout.boxes;
      out.data["posts"] = layout.posts;
      out.data["pivot"] = layout.pivot;
      out.data["ropes"] = layout.ropes;
      out.data["materials"] =
          Array::make(layout.s.wood, layout.s.secondary, "iron");
    } catch (const std::exception &error) {
      out.data["error"] = String::utf8(error.what());
      return out.data;
    }
    out.data["fixed"] = out.parts[0];
    out.data["moving"] = out.parts[1];
    out.data["fixed_slots"] = out.slots[0];
    out.data["moving_slots"] = out.slots[1];
    return out.data;
  }

  // One 1/60 s step of every rope in the set. A rope has `steps` + 1 points
  // and fixed ends. Returns the new points and the ones to pass as previous.
  Array relax(PackedVector3Array current, PackedVector3Array previous,
              const PackedFloat32Array &lengths, int steps, Vector3 wind,
              Vector3 actor, float phase) const {
    const int64_t count = current.size();
    ERR_FAIL_COND_V(steps < 2 || count % (steps + 1) != 0 ||
                        previous.size() != count || lengths.size() != count,
                    Array());
    constexpr float DT = 1.0f / 60.0f;
    Vector3 *now = current.ptrw();
    Vector3 *old = previous.ptrw();
    const float *rest = lengths.ptr();
    for (int64_t start = 0; start < count; start += steps + 1) {
      const int64_t last = start + steps;
      for (int64_t i = start + 1; i < last; ++i) {
        const Vector3 p = now[i];
        const Vector3 force =
            Vector3(0, -9.8f, 0) +
            wind * (0.45f + 0.25f * std::sin(p.x + p.z + phase));
        now[i] += (p - old[i]) * 0.973f + force * (DT * DT);
        old[i] = p;
      }
      for (int pass = 0; pass < 5; ++pass) {
        for (int64_t i = start + 1; i <= last; ++i) {
          const Vector3 d = now[i] - now[i - 1];
          const Vector3 fix = d - d.normalized() * rest[i];
          if (i > start + 1)
            now[i - 1] += fix * (i == last ? 1.0f : 0.5f);
          if (i < last)
            now[i] -= fix * (i == start + 1 ? 1.0f : 0.5f);
        }
        for (int64_t i = start + 1; i < last; ++i) {
          Vector3 d = now[i] - actor;
          if (d.y <= 0.0f || d.y >= 1.75f)
            continue;
          d.y = 0;
          if (d.length_squared() < 0.16f)
            now[i] += d.normalized() * (0.4f - d.length());
        }
      }
    }
    return Array::make(current, previous);
  }
};
} // namespace
extern "C" GDExtensionBool GDE_EXPORT
fence_init(GDExtensionInterfaceGetProcAddress proc,
           GDExtensionClassLibraryPtr lib, GDExtensionInitialization *init) {
  GDExtensionBinding::InitObject obj(proc, lib, init);
  obj.register_initializer([](ModuleInitializationLevel lvl) {
    if (lvl != MODULE_INITIALIZATION_LEVEL_SCENE)
      return;
    GDREGISTER_CLASS(FenceKernel);
  });
  obj.register_terminator([](ModuleInitializationLevel) {});
  obj.set_minimum_library_initialization_level(
      MODULE_INITIALIZATION_LEVEL_SCENE);
  return obj.init();
}
