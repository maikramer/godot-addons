#include "drive.hpp"
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/godot.hpp>
#include <thread>

using namespace godot;
namespace {
using namespace puppet;
class PuppetKernel : public RefCounted {
  GDCLASS(PuppetKernel, RefCounted);
  const std::thread::id owner = std::this_thread::get_id();
  std::map<String, Actor> actors;

protected:
  static void _bind_methods() {
    ClassDB::bind_method(D_METHOD("dispatch", "request", "transforms", "data"),
                         &PuppetKernel::dispatch, DEFVAL(Array()), DEFVAL(PackedFloat32Array()));
  }

public:
  Dictionary dispatch(const Dictionary &request, const Array &transforms,
                      const PackedFloat32Array &data) {
    try {
      require(owner == std::this_thread::get_id(), "Puppet world used on wrong thread");
      String op = request["op"], id = request.get("id", "");
      if (op == "skeleton") {
        return dict({{"bones", reference_skeleton()}});
      }
      if (op == "remove") {
        actors.erase(id);
        return Dictionary();
      }
      if (op == "mount") {
        Actor actor;
        Dictionary result = actor.mount(request, transforms);
        actors.insert_or_assign(id, std::move(actor));
        return result;
      }
      if (op == "skin") {
        require(actors.contains(id), "Unknown puppet");
        return actors.at(id).skin(request, transforms, data);
      }
      require(op == "step", "Unknown operation");
      float dt = request["delta"];
      require(dt >= .0001f && dt <= .25f, "Invalid physics delta");
      Vector3 gravity = vec(request["gravity"]);
      Array batch = request["actors"];
      Dictionary frames;
      int offset = 0;
      for (int i = 0; i < batch.size(); i++) {
        Dictionary options = batch[i];
        id = options["id"];
        require(actors.contains(id), "Unknown puppet");
        auto &actor = actors.at(id);
        int start = offset;
        offset += actor.local.size() + 1;
        try {
          actor.dt = dt;
          actor.animate(transforms, start);
          frames[id] = actor.step(options, gravity, data);
        } catch (const std::exception &e) {
          frames[id] = dict({{"error", e.what()}});
          actors.erase(id);
        }
      }
      require(offset == transforms.size(), "Mismatched actor samples");
      return dict({{"actors", frames}});
    } catch (const std::exception &e) {
      return dict({{"error", e.what()}});
    }
  }
};
} // namespace
extern "C" GDExtensionBool GDE_EXPORT puppet_init(GDExtensionInterfaceGetProcAddress proc,
                                                  GDExtensionClassLibraryPtr lib,
                                                  GDExtensionInitialization *init) {
  GDExtensionBinding::InitObject obj(proc, lib, init);
  obj.register_initializer([](ModuleInitializationLevel lvl) {
    if (lvl == MODULE_INITIALIZATION_LEVEL_SCENE) {
      GDREGISTER_CLASS(PuppetKernel);
    }
  });
  obj.register_terminator([](ModuleInitializationLevel) {});
  obj.set_minimum_library_initialization_level(MODULE_INITIALIZATION_LEVEL_SCENE);
  return obj.init();
}
