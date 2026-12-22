#include "simulation.hpp"
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/godot.hpp>
#include <mutex>

using namespace godot;

namespace {
class FaunaKernel : public RefCounted {
  GDCLASS(FaunaKernel, RefCounted);
  fauna::Simulation world;
  std::mutex lock;

protected:
  static void _bind_methods() {
    ClassDB::bind_method(D_METHOD("dispatch", "request"),
                         &FaunaKernel::dispatch);
  }

public:
  Dictionary dispatch(const Dictionary &request) {
    std::lock_guard guard(lock);
    try {
      return world.dispatch(request);
    } catch (const std::exception &error) {
      return fauna::dict({{"error", String::utf8(error.what())}});
    }
  }
};
} // namespace
extern "C" GDExtensionBool GDE_EXPORT
fauna_init(GDExtensionInterfaceGetProcAddress proc,
           GDExtensionClassLibraryPtr lib, GDExtensionInitialization *init) {
  GDExtensionBinding::InitObject obj(proc, lib, init);
  obj.register_initializer([](ModuleInitializationLevel lvl) {
    if (lvl != MODULE_INITIALIZATION_LEVEL_SCENE)
      return;
    GDREGISTER_CLASS(FaunaKernel);
  });
  obj.register_terminator([](ModuleInitializationLevel) {});
  obj.set_minimum_library_initialization_level(
      MODULE_INITIALIZATION_LEVEL_SCENE);
  return obj.init();
}
