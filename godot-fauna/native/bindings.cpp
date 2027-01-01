#include "body.hpp"
#include "habitat.hpp"
#include "simulation.hpp"
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/classes/worker_thread_pool.hpp>
#include <godot_cpp/godot.hpp>
#include <godot_cpp/variant/callable_method_pointer.hpp>
#include <mutex>

using namespace godot;

namespace {
class FaunaKernel : public RefCounted {
  GDCLASS(FaunaKernel, RefCounted);
  fauna::Simulation world;
  std::mutex lock;
  int64_t task = -1;
  Dictionary request, result;
  void work() { result = dispatch(request); }

protected:
  static void _bind_methods() {
    ClassDB::bind_method(D_METHOD("dispatch", "request"),
                         &FaunaKernel::dispatch);
    ClassDB::bind_method(D_METHOD("begin_step", "frame"),
                         &FaunaKernel::begin_step);
    ClassDB::bind_method(D_METHOD("finish_step"), &FaunaKernel::finish_step);
    ClassDB::bind_method(D_METHOD("is_stepping"), &FaunaKernel::is_stepping);
  }

public:
  ~FaunaKernel() { finish_step(); }
  bool is_stepping() const { return task >= 0; }
  // Steps on a worker thread. The caller must not change the frame meanwhile.
  // Other requests are safe, but wait for the step to end.
  void begin_step(const Dictionary &frame) {
    ERR_FAIL_COND_MSG(task >= 0, "Fauna: the last step was not collected.");
    request = fauna::dict({{"op", "step"}, {"frame", frame}});
    task = WorkerThreadPool::get_singleton()->add_task(
        callable_mp(this, &FaunaKernel::work), true, "Fauna step");
  }
  // Returns the step begun earlier, or an empty dictionary when there is none.
  Dictionary finish_step() {
    if (task < 0)
      return {};
    WorkerThreadPool::get_singleton()->wait_for_task_completion(task);
    task = -1;
    std::lock_guard guard(lock);
    world.refresh(result);
    Dictionary out = result;
    result = Dictionary();
    request = Dictionary();
    return out;
  }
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
    GDREGISTER_CLASS(fauna::FaunaHabitat);
    fauna::register_bodies();
  });
  obj.register_terminator([](ModuleInitializationLevel) {});
  obj.set_minimum_library_initialization_level(
      MODULE_INITIALIZATION_LEVEL_SCENE);
  return obj.init();
}
